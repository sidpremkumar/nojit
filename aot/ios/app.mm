// iPhone test app: runs ahead-of-time translated Palworld functions with no JIT, checks the results against
// the Mac's, then times them. Test harness only; this does not run the game.
#define AOT_IOS 1
#define AOT_ARENA 0x150000000ull
#define AOT_TEB 0x150080000ull
#include "../run.cpp"
#import <UIKit/UIKit.h>
#include <mach/mach.h>
#include <sys/sysctl.h>

extern "C" int csops(pid_t, unsigned int, void*, size_t);

static UITextView* View;
static FILE* LogFile;
static NSString* Claimed;

static void Say(NSString* Line) {
  printf("%s\n", Line.UTF8String);
  fflush(stdout);
  if (LogFile) fprintf(LogFile, "%s\n", Line.UTF8String), fflush(LogFile);
  dispatch_async(dispatch_get_main_queue(), ^{
    View.text = [View.text stringByAppendingFormat:@"%@\n", Line];
    [View scrollRangeToVisible:NSMakeRange(View.text.length - 1, 1)];
  });
}

static std::vector<uint8_t> ReadAll(NSString* Path) {
  NSData* D = [NSData dataWithContentsOfFile:Path];
  auto* P = (const uint8_t*)D.bytes;
  return std::vector<uint8_t>(P, P + D.length);
}

static const char* Thermal() {
  switch (NSProcessInfo.processInfo.thermalState) {
  case NSProcessInfoThermalStateNominal: return "cool";
  case NSProcessInfoThermalStateFair: return "warm";
  case NSProcessInfoThermalStateSerious: return "hot";
  default: return "very hot";
  }
}

static pthread_t Worker;
static std::atomic<bool> Finished;
// Interrupts a test that never ends. A thread aims the signal, because the app has other threads.
static void* Watchdog(void*) {
  while (!Finished) usleep(5000), pthread_kill(Worker, SIGALRM);
  return nullptr;
}

static void* Run(void*) {
  sigset_t Alarm;
  sigemptyset(&Alarm), sigaddset(&Alarm, SIGALRM);
  NSString* Docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES)[0];
  LogFile = fopen([Docs stringByAppendingPathComponent:@"log.txt"].UTF8String, "w");

  char Model[64] {};
  size_t Len = sizeof(Model);
  sysctlbyname("hw.machine", Model, &Len, nullptr, 0);
  Say([NSString stringWithFormat:@"Palworld ahead-of-time test on %s, iOS %@", Model, UIDevice.currentDevice.systemVersion]);

  uint32_t Flags = 0;
  csops(getpid(), 0, &Flags, sizeof(Flags));
  void* Jit = mmap(nullptr, 0x4000, PROT_READ | PROT_WRITE | PROT_EXEC, MAP_PRIVATE | MAP_ANONYMOUS | MAP_JIT, -1, 0);
  Say([NSString stringWithFormat:@"Debugger/JIT enabled: %s. Request for JIT memory: %s.", Flags & 0x10000000 ? "YES" : "no",
       Jit == MAP_FAILED ? "refused" : "granted"]);
  if (Jit != MAP_FAILED) munmap(Jit, 0x4000);
  Say([NSString stringWithFormat:@"Game code built into the app: %.0f MB", (aot_code_end - aot_code) / 1e6]);

  if (!Img.Reserved) { Say([@"FAILED: " stringByAppendingString:Claimed]); return nullptr; }
  Say([NSString stringWithFormat:@"App code loaded at %p", (void*)aot_code]);
  std::string Exe = [Docs stringByAppendingPathComponent:@"game.exe"].UTF8String;
  uint64_t T0 = NowNs();
  if (!Img.Load(Exe.c_str())) { Say(@"FAILED: could not load game.exe at its address"); return nullptr; }
  Setup();
  MaxTicks = 40;
  pthread_sigmask(SIG_UNBLOCK, &Alarm, nullptr);
  pthread_t W;
  pthread_create(&W, nullptr, Watchdog, nullptr);
  Say([NSString stringWithFormat:@"Game data loaded in %.2f s", (NowNs() - T0) / 1e9]);

  NSString* Res = NSBundle.mainBundle.resourcePath;
  auto SB = ReadAll([Res stringByAppendingPathComponent:@"sample.bin"]);
  auto MB = ReadAll([Res stringByAppendingPathComponent:@"twin.res"]);
  auto BB = ReadAll([Res stringByAppendingPathComponent:@"bench.bin"]);
  auto* Starts = (const uint32_t*)SB.data();
  size_t N = SB.size() / 4 * 4;
  auto* Mac = (const Result*)MB.data();
  if (MB.size() != N * sizeof(Result)) { Say(@"FAILED: Mac results do not match the test list"); return nullptr; }

  Say([NSString stringWithFormat:@"\n1. Same answers as the Mac? Running %zu tests…", N]);
  std::vector<Result> Out(N);
  size_t Same = 0, Done = 0, Printed = 0;
  T0 = NowNs();
  for (size_t K = 0; K < N; K++) {
    OneCase(Starts[K / 4], K % 4, Out[K], false);
    auto &X = Out[K];
    auto &Y = Mac[K];
    bool Eq = X.Status == Y.Status && X.Gpr == Y.Gpr && X.Xmm == Y.Xmm && X.Mem == Y.Mem;
    Same += Eq, Done += X.Status == R_DONE;
    if (!Eq && Printed++ < 8)
      Say([NSString stringWithFormat:@"   differs: %#x/%zu phone %s, Mac %s", Starts[K / 4], K % 4, StatusName[X.Status], StatusName[Y.Status]]);
    if ((K + 1) % 20000 == 0) Say([NSString stringWithFormat:@"   %zu done, %zu identical", K + 1, Same]);
  }
  double Secs = (NowNs() - T0) / 1e9;
  Say([NSString stringWithFormat:@"   %zu of %zu identical to the Mac (%.3f%%), %zu ran to the end, %.1f s", Same, N, 100.0 * Same / N, Done, Secs]);
  if (FILE* F = fopen([Docs stringByAppendingPathComponent:@"phone.res"].UTF8String, "wb")) fwrite(Out.data(), sizeof(Result), N, F), fclose(F);

  std::vector<BenchItem> L((const BenchItem*)BB.data(), (const BenchItem*)BB.data() + BB.size() / sizeof(BenchItem));
  Say([NSString stringWithFormat:@"\n2. Speed: %zu of the game's busiest test functions, one core, 30 s, translated code only", L.size()]);
  Bench(L, 30, [](int S, double R, size_t T, uint64_t C, double Pct) {
    Say([NSString stringWithFormat:@"   second %2d: %.2f rounds/s, %zu functions, work %016llx, %.0f%% in code, %s", S + 1, R, T, (unsigned long long)C, Pct, Thermal()]);
  });
  Finished = true;
  Say(@"\nDONE");
  return nullptr;
}

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property(strong) UIWindow* window;
@end
@implementation SceneDelegate
- (void)scene:(UIScene*)Scene willConnectToSession:(UISceneSession*)Session options:(UISceneConnectionOptions*)Options {
  self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene*)Scene];
  UIViewController* C = [UIViewController new];
  C.view.backgroundColor = UIColor.blackColor;
  View = [[UITextView alloc] initWithFrame:C.view.bounds];
  View.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  View.backgroundColor = UIColor.blackColor;
  View.textColor = UIColor.whiteColor;
  View.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
  View.editable = NO;
  View.text = @"";
  View.textContainerInset = UIEdgeInsetsMake(60, 10, 30, 10);
  [C.view addSubview:View];
  self.window.rootViewController = C;
  [self.window makeKeyAndVisible];
  static dispatch_once_t Once;
  dispatch_once(&Once, ^{
    pthread_attr_t A;
    pthread_attr_init(&A);
    pthread_attr_setstacksize(&A, 8 << 20);
    pthread_create(&Worker, &A, Run, nullptr);
  });
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@end
@implementation AppDelegate
- (BOOL)application:(UIApplication*)App didFinishLaunchingWithOptions:(NSDictionary*)Options {
  App.idleTimerDisabled = YES;
  return YES;
}
- (UISceneConfiguration*)application:(UIApplication*)App configurationForConnectingSceneSession:(UISceneSession*)Session options:(UISceneConnectionOptions*)Options {
  UISceneConfiguration* C = [UISceneConfiguration configurationWithName:@"Main" sessionRole:Session.role];
  C.delegateClass = SceneDelegate.class;
  return C;
}
@end

// Claim the two address ranges the test needs before anything else can land in them.
static bool Claim(uint64_t At, uint64_t Size) {
  vm_address_t A = At;
  if (vm_allocate(mach_task_self(), &A, Size, VM_FLAGS_FIXED) == KERN_SUCCESS) return true;
  vm_address_t R = At;
  vm_size_t RSize = 0;
  vm_region_basic_info_data_64_t Info;
  mach_msg_type_number_t Count = VM_REGION_BASIC_INFO_COUNT_64;
  mach_port_t Object;
  vm_region_64(mach_task_self(), &R, &RSize, VM_REGION_BASIC_INFO_64, (vm_region_info_t)&Info, &Count, &Object);
  Claimed = [NSString stringWithFormat:@"address %#llx is already in use by %#lx-%#lx", At, (long)R, (long)(R + RSize)];
  return false;
}

int main(int argc, char** argv) {
  @autoreleasepool { Img.Reserved = Claim(GUEST_BASE, GUEST_SIZE) && Claim(ARENA, DATA + STACK) && Claim(TEB, TEBSIZE); }  // exactly these: any extra would be writable memory the Mac does not have
  sigset_t Alarm;
  sigemptyset(&Alarm), sigaddset(&Alarm, SIGALRM);
  pthread_sigmask(SIG_BLOCK, &Alarm, nullptr); // only the test thread takes it
  @autoreleasepool {
    return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
  }
}
