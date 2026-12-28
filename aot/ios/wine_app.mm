// iPhone test app: tries to start Wine with no JIT, on signed Windows code.
// It runs one tiny Windows program and records how far things get.
#import <UIKit/UIKit.h>
#include <pthread.h>
#include <setjmp.h>
#include <signal.h>
#include <sys/socket.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <sys/ucontext.h>
extern "C" {
#include "../wine/signed.h"
#include "PrefixExtractor.h"
#include "dlls.h"
int wineserver_main(int argc, char* argv[]);
void wineserver_set_nls_dir(const char* path);
void wineserver_inject_client_fd(int fd);
void wineserver_log_set_file(const char* path);
void __wine_main(int argc, char* argv[]);
extern int foreground;
extern __thread jmp_buf wine_ios_exit_jmpbuf;
extern __thread pthread_t wine_ios_main_thread;
extern __thread volatile int wine_ios_exit_initialized, wine_ios_exit_code;
}

static UITextView* View;
static NSString* Docs;
static int Mapped = 1;

static void Say(NSString* Line) {
  dprintf(2, "[app] %s\n", Line.UTF8String);
  dispatch_async(dispatch_get_main_queue(), ^{
    View.text = [View.text stringByAppendingFormat:@"%@\n", Line];
  });
}

static void* Server(void*) {
  foreground = 1;
  char a0[] = "wineserver", a1[] = "--foreground";
  char* argv[] = {a0, a1, nullptr};
  int r = wineserver_main(2, argv);
  dprintf(2, "[app] wineserver returned %d\n", r);
  return nullptr;
}

static void* Wine(void*) {
  wine_ios_main_thread = pthread_self();
  wine_ios_exit_initialized = 1;
  if (!setjmp(wine_ios_exit_jmpbuf)) {
    char a0[] = "wine", a1[] = "C:\\hello.exe";
    char* argv[] = {a0, a1, nullptr};
    __wine_main(2, argv);
    dprintf(2, "[app] __wine_main returned\n");
  } else {
    signed_finish();
    dprintf(2, "[app] Windows process exited with %d\n", wine_ios_exit_code);
  }
  return nullptr;
}

// Where is every thread? Names Windows addresses as image+offset.
static void Where(uint64_t pc, char* out, size_t n) {
  for (int i = 0; i < DLL_COUNT; i++) {
    uint64_t end = i + 1 < DLL_COUNT ? dll_mods[i + 1].va : DLL_ARENA + DLL_ARENA_SIZE;
    if (pc >= dll_mods[i].va && pc < end) {
      snprintf(out, n, "%s+0x%llx", dll_mods[i].name, pc - dll_mods[i].va);
      return;
    }
  }
  Dl_info d;
  if (dladdr((void*)pc, &d) && d.dli_sname) snprintf(out, n, "%s+0x%llx", d.dli_sname, pc - (uint64_t)d.dli_saddr);
  else snprintf(out, n, "0x%llx", pc);
}

static void Sample() {
  thread_act_array_t T;
  mach_msg_type_number_t N = 0;
  if (task_threads(mach_task_self(), &T, &N)) return;
  for (unsigned i = 0; i < N; i++) {
    if (T[i] == mach_thread_self()) continue;
    thread_suspend(T[i]);
    arm_thread_state64_t S;
    mach_msg_type_number_t C = ARM_THREAD_STATE64_COUNT;
    kern_return_t K = thread_get_state(T[i], ARM_THREAD_STATE64, (thread_state_t)&S, &C);
    thread_basic_info_data_t B = {};
    mach_msg_type_number_t BC = THREAD_BASIC_INFO_COUNT;
    thread_info(T[i], THREAD_BASIC_INFO, (thread_info_t)&B, &BC);
    thread_resume(T[i]);
    if (K) continue;
    char a[200], b[200];
    Where(arm_thread_state64_get_pc(S), a, sizeof a);
    Where(arm_thread_state64_get_lr(S), b, sizeof b);
    dprintf(2, "[sample] thread %u cpu %d%% at %s from %s x0=%llx\n", i, B.cpu_usage / 10, a, b, S.__x[0]);
  }
}

static void* Run(void*) {
  NSFileManager* Fm = NSFileManager.defaultManager;
  NSString* Bundle = NSBundle.mainBundle.bundlePath;
  NSString* Prefix = [Docs stringByAppendingPathComponent:@"prefix"];
  NSString* C = [Prefix stringByAppendingPathComponent:@"drive_c"];
  if (Mapped) { Say(@"FAIL: signed code could not be mapped"); return nullptr; }

  if (![Fm fileExistsAtPath:[Prefix stringByAppendingPathComponent:@"system.reg"]]) {
    [Fm createDirectoryAtPath:Prefix withIntermediateDirectories:YES attributes:nil error:nil];
    int r = madeira_extract_prefix_tgz([Bundle stringByAppendingPathComponent:@"prefix-template.tar.gz"].UTF8String, Prefix.UTF8String);
    Say([NSString stringWithFormat:@"Windows folder unpacked (%d)", r]);
  }
  NSString* Dos = [Prefix stringByAppendingPathComponent:@"dosdevices"];
  [Fm createDirectoryAtPath:Dos withIntermediateDirectories:YES attributes:nil error:nil];
  [Fm createSymbolicLinkAtPath:[Dos stringByAppendingPathComponent:@"c:"] withDestinationPath:@"../drive_c" error:nil];
  // The app moves on every install, so the DLL links are made afresh.
  NSString* Sys = [C stringByAppendingPathComponent:@"windows/system32"];
  [Fm createDirectoryAtPath:Sys withIntermediateDirectories:YES attributes:nil error:nil];
  NSString* Dlls = [Bundle stringByAppendingPathComponent:@"aarch64-windows"];
  for (NSString* Name in [Fm contentsOfDirectoryAtPath:Dlls error:nil]) {
    NSString* Link = [Sys stringByAppendingPathComponent:Name];
    [Fm removeItemAtPath:Link error:nil];
    [Fm createSymbolicLinkAtPath:Link withDestinationPath:[Dlls stringByAppendingPathComponent:Name] error:nil];
  }
  NSString* Exe = [C stringByAppendingPathComponent:@"hello.exe"];
  NSString* Out = [C stringByAppendingPathComponent:@"hello.txt"];
  [Fm removeItemAtPath:Exe error:nil];
  [Fm removeItemAtPath:Out error:nil];
  [Fm copyItemAtPath:[Bundle stringByAppendingPathComponent:@"hello.exe"] toPath:Exe error:nil];

  setenv("WINEPREFIX", Prefix.UTF8String, 1);
  setenv("HOME", Prefix.UTF8String, 1);
  setenv("WINELOADERNOEXEC", "1", 1);
  setenv("WINEDLLPATH", Bundle.UTF8String, 1);
  setenv("WINEDEBUG", "err+all,warn+module,trace+loaddll", 1);
  wineserver_set_nls_dir([Bundle stringByAppendingPathComponent:@"nls"].UTF8String);
  wineserver_log_set_file([Docs stringByAppendingPathComponent:@"wine-log.txt"].UTF8String);
  pthread_attr_t A;
  pthread_attr_init(&A);
  pthread_attr_setstacksize(&A, 8 << 20);
  pthread_t S, W;
  pthread_create(&S, &A, Server, nullptr);
  sleep(1);
  // As Madeira does: hand the first process its server connection directly.
  int Pair[2];
  if (socketpair(AF_UNIX, SOCK_STREAM, 0, Pair)) return nullptr;
  char Num[16];
  snprintf(Num, sizeof Num, "%d", Pair[1]);
  setenv("WINESERVERSOCKET", Num, 1);
  wineserver_inject_client_fd(Pair[0]);
  Say(@"Wine server started; starting Windows…");
  pthread_create(&W, &A, Wine, nullptr);
  for (int i = 0; i < 20; i++) {
    sleep(1);
    if (i == 3 || i == 6) Sample();
    NSString* Text = [NSString stringWithContentsOfFile:Out encoding:NSUTF8StringEncoding error:nil];
    if (Text.length) { Say([@"The Windows program wrote: " stringByAppendingString:Text]); return nullptr; }
  }
  Say(@"No output from the Windows program after 20 s");
  return nullptr;
}

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow* window;
@end
@implementation SceneDelegate
- (void)scene:(UIScene*)Scene willConnectToSession:(UISceneSession*)Session options:(UISceneConnectionOptions*)Options {
  UIApplication.sharedApplication.idleTimerDisabled = YES;   // long runs: keep the screen on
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
    pthread_t T;
    pthread_create(&T, nullptr, Run, nullptr);
  });
}
@end

@interface AppDelegate : UIResponder <UIApplicationDelegate>
@end
@implementation AppDelegate
- (UISceneConfiguration*)application:(UIApplication*)App configurationForConnectingSceneSession:(UISceneSession*)Session options:(UISceneConnectionOptions*)Options {
  UISceneConfiguration* C = [UISceneConfiguration configurationWithName:@"Main" sessionRole:Session.role];
  C.delegateClass = SceneDelegate.class;
  return C;
}
@end

int main(int argc, char* argv[]) {
  @autoreleasepool {
    if (argc > 1 && (!strcmp(argv[1], "trim") || !strcmp(argv[1], "heat"))) {      // how hot iOS says the phone is, for bench.sh: no test on a hot phone
      static const char* const Warmth[] = {"cool", "warm", "hot", "very hot"}; NSProcessInfo* Info = NSProcessInfo.processInfo;
      [[NSString stringWithFormat:@"%s, low power mode %s\n", Warmth[Info.thermalState & 3], Info.lowPowerModeEnabled ? "on" : "off"]
          writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/heat.txt"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
      return argv[1][0] == 'h' ? 0 : signed_trim();
    }
    Docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES)[0];
    int Log = open([Docs stringByAppendingPathComponent:@"wine-log.txt"].UTF8String, O_WRONLY | O_CREAT | O_TRUNC | O_APPEND, 0644);
    dup2(Log, 1);
    dup2(Log, 2);
    Mapped = signed_init();  // first, before anything else can take the addresses
    return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
  }
}
