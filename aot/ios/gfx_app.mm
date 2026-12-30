// iPhone test app: runs a small Windows D3D11 program with no JIT, on signed
// Windows code, drawing to the screen through DXMT and Metal.
#import <UIKit/UIKit.h>
#import <sys/xattr.h>
#import <sys/stat.h>
#import <dirent.h>
#import <fcntl.h>
#import <Metal/Metal.h>
#import <QuartzCore/CAMetalLayer.h>
#import <ReplayKit/ReplayKit.h>
#import <AVFoundation/AVFoundation.h>
#include <pthread.h>
#include <setjmp.h>
#include <signal.h>
#include <sys/socket.h>
#include <dlfcn.h>
#include <mach/mach.h>
#include <atomic>
using std::atomic_exchange, std::atomic_compare_exchange_weak;
#include <sys/ucontext.h>
extern "C" {
#include "../wine/signed.h"
#include "PrefixExtractor.h"
#include "dlls.h"
// The game: its name, Steam id, paths, start options and settings. The build script writes this file from
// games/<id>/game.env (game_config_h in aot/game.sh.inc); nothing about one game is written in here.
#include "GameConfig.generated.h"
#define GAME_STR_(x) #x
#define GAME_STR(x) GAME_STR_(x)
int wineserver_main(int argc, char* argv[]);
void wineserver_set_nls_dir(const char* path);
void wineserver_inject_client_fd(int fd);
void wineserver_log_set_file(const char* path);
void __wine_main(int argc, char* argv[]);
void madeira_display_set_layer(CAMetalLayer* layer);
extern int foreground;
extern __thread jmp_buf wine_ios_exit_jmpbuf;
extern __thread pthread_t wine_ios_main_thread;
extern __thread volatile int wine_ios_exit_initialized, wine_ios_exit_code;
}

// Madeira's Winios.m (the game build links it).
extern "C" __attribute__((weak)) void winios_post_touch_down(int x, int y);
extern "C" __attribute__((weak)) void winios_post_touch_move(int x, int y);
extern "C" __attribute__((weak)) void winios_post_touch_up(int x, int y);
extern "C" __attribute__((weak)) void winios_post_key(int vk, int down);

#include "pad.h"

// Counts the pictures the game shows, for the start screen (gone at the first one) and the speed in the corner.
static std::atomic<unsigned> Pictures;
static std::atomic<uint64_t> LastPicture, LongestWait;      // ns
extern "C" unsigned pal_pictures() { return Pictures; }
extern "C" double pal_longest_wait() { return atomic_exchange(&LongestWait, 0) / 1e6; }
@interface GameLayer : CAMetalLayer
@end
@implementation GameLayer
- (id<CAMetalDrawable>)nextDrawable { id<CAMetalDrawable> D = [super nextDrawable]; if (!D) return D;
  Pictures++;
  const uint64_t Now = clock_gettime_nsec_np(CLOCK_UPTIME_RAW), Was = atomic_exchange(&LastPicture, Now), Gap = Now - Was; uint64_t Max = LongestWait;
  while (Was && Gap > Max && !atomic_compare_exchange_weak(&LongestWait, &Max, Gap)) {}
  return D; }
@end

@interface GameView : UIView
@end
@implementation GameView
+ (Class)layerClass { return GameLayer.class; }
// The size the game draws at; the picture is stretched to the screen. MADEIRA_SCREEN_W/H at launch change it.
static int ScreenW() { static int V = getenv("MADEIRA_SCREEN_W") ? atoi(getenv("MADEIRA_SCREEN_W")) : GAME_SCREEN_W; return V; }
static int ScreenH() { static int V = getenv("MADEIRA_SCREEN_H") ? atoi(getenv("MADEIRA_SCREEN_H")) : GAME_SCREEN_H; return V; }
// A finger on the picture is the game's left mouse button.
- (void)send:(NSSet<UITouch*>*)Touches to:(void (*)(int, int))Post {
  CGPoint P = [Touches.anyObject locationInView:self];
  Post((int)(P.x * ScreenW() / self.bounds.size.width), (int)(P.y * ScreenH() / self.bounds.size.height));
}
- (void)touchesBegan:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self send:T to:winios_post_touch_down]; }
- (void)touchesMoved:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self send:T to:winios_post_touch_move]; }
- (void)touchesEnded:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self send:T to:winios_post_touch_up]; }
- (void)touchesCancelled:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self send:T to:winios_post_touch_up]; }
@end

// Swift (aot/steam/SteamGate.swift): Steam sign-in with Madeira's own sheet.
@interface SteamGate : NSObject
@property(class, readonly) BOOL signedIn;
+ (void)presentFrom:(UIViewController*)Host done:(void (^)(void))Done;
+ (void)clearTransfer;
+ (NSString*)transferWithAppID:(uint32_t)App;
@end
// Swift (aot/menu): the start screen, shown when the app is opened by its icon.
@interface PalMenu : NSObject
+ (void)showOn:(UIViewController*)Host play:(void (^)(void))Play;
+ (void)gameVisible;
+ (UIView*)overlay;      // Xbox controls and the performance overlay
+ (CGRect)pictureIn:(CGRect)Bounds safe:(UIEdgeInsets)Safe;
+ (void)failed:(NSString*)Why;
+ (void)ended;
+ (void)hold:(uint16_t)Buttons;
@end
static BOOL Menu;            // opened by its icon, not by a test
static dispatch_semaphore_t Chosen;
static UIViewController* Root;

static UITextView* View;
static GameView* Game;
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

// What to run: "clear" or "tri" (test pictures) or a program's Windows path, given when the app is launched.
static const char* Scene() {
  NSArray* A = NSProcessInfo.processInfo.arguments;
  if (A.count > 1) return [A[1] UTF8String];
  // Opened by its icon: the game, when it is on the phone.
  static const char Game[] = GAME_EXE_WIN;
  static const BOOL There = [NSFileManager.defaultManager fileExistsAtPath:[Docs stringByAppendingPathComponent:
      @"prefix/drive_c/" GAME_EXE_REL]];
  return There ? Game : "clear";
}

static void* Wine(void*) {
  wine_ios_main_thread = pthread_self();
  wine_ios_exit_initialized = 1;
  if (!setjmp(wine_ios_exit_jmpbuf)) {
    const int Own = !strncmp(Scene(), "C:\\", 3);  // a program on the phone, or the bundled test
    char a0[] = "wine", a1[] = "C:\\scene.exe", *a2 = strdup(Scene());
    char* argv[20] = {a0, Own ? a2 : a1, Own ? nullptr : a2, nullptr};
    int argc = Own ? 2 : 3;
    // The game's own start options, Windows libraries to leave out and Discord handling: GAME_ARGS,
    // DLL_OVERRIDES and REFUSE_DISCORD in games/<id>/game.env, which also says why each is there.
    // (Palworld: -nocef leaves out its built-in browser, which holds more code than the game and is not translated.)
    static char Options[] = GAME_ARGS;
    if (Own && strstr(a2, GAME_EXE_SUFFIX)) {
      for (char* p = strtok(Options, " "); p && argc < 19; p = strtok(nullptr, " ")) argv[argc++] = p;
      if (sizeof GAME_DLL_OVERRIDES > 1) setenv("WINEDLLOVERRIDES", GAME_DLL_OVERRIDES, 1);
      if (GAME_REFUSE_DISCORD) setenv("MADEIRA_DNS_REFUSE_DISCORD", "1", 1);
    }
    __wine_main(argc, argv);
    dprintf(2, "[app] __wine_main returned\n");
  } else {
    signed_finish();
    dprintf(2, "[app] Windows process exited with %d\n", wine_ios_exit_code);
    if (Menu) dispatch_async(dispatch_get_main_queue(), ^{ [PalMenu ended]; });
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

// Something went wrong before the game showed: say so on the start screen.
// MADEIRA_RECORD="wait:seconds": record the app's own screen to Documents/rec.mp4 (iOS asks on the phone first).
static void Record() {
  const char* e = getenv("MADEIRA_RECORD"); if (!e) return;
  double wait = 0, secs = 30; sscanf(e, "%lf:%lf", &wait, &secs);
  NSString* path = [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/rec.mp4"];
  dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(wait * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
    [NSFileManager.defaultManager removeItemAtPath:path error:nil];
    AVAssetWriter* writer = [AVAssetWriter assetWriterWithURL:[NSURL fileURLWithPath:path] fileType:AVFileTypeMPEG4 error:nil];
    __block AVAssetWriterInput* input = nil; __block BOOL over = NO;
    [RPScreenRecorder.sharedRecorder startCaptureWithHandler:^(CMSampleBufferRef sb, RPSampleBufferType type, NSError* err) {
      if (type != RPSampleBufferTypeVideo || !CMSampleBufferDataIsReady(sb)) return;
      @synchronized(writer) {
        if (over) return;
        if (!input) {
          CVPixelBufferRef pb = CMSampleBufferGetImageBuffer(sb); if (!pb) return;
          size_t pw = CVPixelBufferGetWidth(pb) / 2 & ~1ul, ph = CVPixelBufferGetHeight(pb) / 2 & ~1ul;
          input = [AVAssetWriterInput assetWriterInputWithMediaType:AVMediaTypeVideo outputSettings:@{ AVVideoCodecKey: AVVideoCodecTypeH264,
            AVVideoWidthKey: @(pw), AVVideoHeightKey: @(ph), AVVideoCompressionPropertiesKey: @{ AVVideoAverageBitRateKey: @8000000 } }];
          input.expectsMediaDataInRealTime = YES; [writer addInput:input]; [writer startWriting];
          [writer startSessionAtSourceTime:CMSampleBufferGetPresentationTimeStamp(sb)];
          fprintf(stderr, "[record] first picture, %zux%zu\n", pw, ph);
          dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(secs * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @synchronized(writer) { over = YES; [input markAsFinished]; }
            [RPScreenRecorder.sharedRecorder stopCaptureWithHandler:^(NSError*) {}];
            [writer finishWritingWithCompletionHandler:^{ fprintf(stderr, "[record] saved\n"); }];
          });
        }
        if (input.readyForMoreMediaData) [input appendSampleBuffer:sb];
      }
    } completionHandler:^(NSError* err) { fprintf(stderr, "[record] %s\n", err ? err.localizedDescription.UTF8String : "allowed"); }];
  });
}
static void Fail(NSString* Why) { if (Menu) dispatch_async(dispatch_get_main_queue(), ^{ [PalMenu failed:Why]; }); }

static void* Run(void*) {
  if (Menu) {      // wait for Play; the menu has then put the settings in place
    dispatch_semaphore_wait(Chosen, DISPATCH_TIME_FOREVER);
    dispatch_async(dispatch_get_main_queue(), ^{
      const unsigned Before = Pictures;
      [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer* T) { if (Pictures > Before + 5) { [T invalidate]; [PalMenu gameVisible]; } }];
    });
  }
  NSFileManager* Fm = NSFileManager.defaultManager;
  NSString* Bundle = NSBundle.mainBundle.bundlePath;
  NSString* Prefix = [Docs stringByAppendingPathComponent:@"prefix"];
  NSString* C = [Prefix stringByAppendingPathComponent:@"drive_c"];
  if (Mapped) { Say(@"FAIL: signed code could not be mapped"); Fail(@"iOS put something where the game's code belongs. This happens now and then."); return nullptr; }

  if (![Fm fileExistsAtPath:[Prefix stringByAppendingPathComponent:@"system.reg"]]) {
    [Fm createDirectoryAtPath:Prefix withIntermediateDirectories:YES attributes:nil error:nil];
    int r = madeira_extract_prefix_tgz([Bundle stringByAppendingPathComponent:@"prefix-template.tar.gz"].UTF8String, Prefix.UTF8String);
    Say([NSString stringWithFormat:@"Windows folder unpacked (%d)", r]);
  }
  NSString* Dos = [Prefix stringByAppendingPathComponent:@"dosdevices"];
  [Fm createDirectoryAtPath:Dos withIntermediateDirectories:YES attributes:nil error:nil];
  [Fm createSymbolicLinkAtPath:[Dos stringByAppendingPathComponent:@"c:"] withDestinationPath:@"../drive_c" error:nil];
  // The user's folders. Without them Windows cannot name its own data folders, and Valve's
  // client fails every certificate check.
  for (NSString* Sub in @[@"AppData/Local/Temp", @"AppData/Local/Microsoft/Windows/INetCache", @"AppData/LocalLow", @"AppData/Roaming", @"Documents"])
    [Fm createDirectoryAtPath:[C stringByAppendingPathComponent:[@"users/mobile/" stringByAppendingString:Sub]]
      withIntermediateDirectories:YES attributes:nil error:nil];
  // One-time cleanup: Documents/strays.txt names files that were copied in from the Mac by mistake.
  // Removes them from the game's program folder and (libraries only) the system folder.
  NSString* Strays = [Docs stringByAppendingPathComponent:@"strays.txt"];
  if (NSString* List = [NSString stringWithContentsOfFile:Strays encoding:NSUTF8StringEncoding error:nil]) {
    NSString* Game = [C stringByAppendingPathComponent:@"" GAME_BIN_REL];
    int Gone = 0;
    for (NSString* Line in [List componentsSeparatedByString:@"\n"]) {
      NSString* Name = Line.lastPathComponent;
      if (!Name.length || ![Name isEqual:Line] || [Name hasPrefix:@"."]) continue;
      Gone += [Fm removeItemAtPath:[Game stringByAppendingPathComponent:Name] error:nil];
      if ([Name.pathExtension isEqual:@"dll"])
        Gone += [Fm removeItemAtPath:[[C stringByAppendingPathComponent:@"windows/system32"] stringByAppendingPathComponent:Name] error:nil];
    }
    [Fm removeItemAtPath:Strays error:nil];
    Say([NSString stringWithFormat:@"Removed %d stray files", Gone]);
  }
  // The app moves on every install, so the DLL links are made afresh.
  NSString* Sys = [C stringByAppendingPathComponent:@"windows/system32"];
  [Fm createDirectoryAtPath:Sys withIntermediateDirectories:YES attributes:nil error:nil];
  NSString* Dlls = [Bundle stringByAppendingPathComponent:@"aarch64-windows"];
  for (NSString* Name in [Fm contentsOfDirectoryAtPath:Dlls error:nil]) {
    NSString* Link = [Sys stringByAppendingPathComponent:Name];
    [Fm removeItemAtPath:Link error:nil];
    [Fm createSymbolicLinkAtPath:Link withDestinationPath:[Dlls stringByAppendingPathComponent:Name] error:nil];
  }
  NSString* Exe = [C stringByAppendingPathComponent:@"scene.exe"];
  NSString* Out = [C stringByAppendingPathComponent:@"scene.txt"];
  [Fm removeItemAtPath:Exe error:nil];
  [Fm removeItemAtPath:Out error:nil];
  if (strncmp(Scene(), "C:\\", 3)) [Fm copyItemAtPath:[Bundle stringByAppendingPathComponent:@"scene.exe"] toPath:Exe error:nil];

  // How warm the phone is, at the start and whenever it changes: speed numbers mean little without it.
  static const char* const Warmth[] = {"cool", "warm", "hot", "very hot"};
  fprintf(stderr, "[heat] %s at the start\n", Warmth[NSProcessInfo.processInfo.thermalState & 3]);
  [NSNotificationCenter.defaultCenter addObserverForName:NSProcessInfoThermalStateDidChangeNotification object:nil queue:nil
    usingBlock:^(NSNotification*) { fprintf(stderr, "[heat] now %s\n", Warmth[NSProcessInfo.processInfo.thermalState & 3]); }];

  Record();
  setenv("WINEPREFIX", Prefix.UTF8String, 1);
  setenv("HOME", Prefix.UTF8String, 1);
  setenv("WINELOADERNOEXEC", "1", 1);
  setenv("WINEDLLPATH", Bundle.UTF8String, 1);
  setenv("WINEDEBUG", "err+all,err-virtual,fixme-d3dcompiler,trace+loaddll", 1);   // as Madeira; err+virtual is chatter
  setenv("MADEIRA_WIN32U", "1", 1);
  // MADEIRA_FS_BENCH=1: how long iOS itself takes for the file calls a save makes (open, stat, list, make, rename), in the app's own folder.
  if (getenv("MADEIRA_FS_BENCH")) {
    NSString* D = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES)[0] stringByAppendingPathComponent:@"fsbench"];
    const char* d = D.fileSystemRepresentation; char f[1024], g[1024]; struct stat st; mkdir(d, 0755);
    snprintf(f, sizeof f, "%s/a.bin", d); snprintf(g, sizeof g, "%s/b.bin", d); int fd = open(f, O_CREAT | O_WRONLY, 0644); write(fd, f, 512); close(fd);
    #define FSB(name, body) { uint64_t t = clock_gettime_nsec_np(CLOCK_UPTIME_RAW); for (int i = 0; i < 200; i++) { body; } dprintf(2, "[fsbench] %-28s %.3f ms each\n", name, (clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - t) / 200 / 1e6); }
    FSB("open + close, existing file", close(open(f, O_RDONLY)));
    FSB("open + close, folder", close(open(d, O_RDONLY)));
    FSB("stat", stat(f, &st));
    FSB("open that fails", open(g, O_RDONLY));
    FSB("list folder", { DIR* x = opendir(d); while (readdir(x)) {} closedir(x); });
    FSB("create + close + delete", { close(open(g, O_CREAT | O_WRONLY, 0644)); unlink(g); });
    FSB("rename there and back", { rename(f, g); rename(g, f); });
    FSB("make + remove folder", { mkdir(g, 0755); rmdir(g); });
    FSB("getxattr", getxattr(f, "user.DOSATTRIB", g, 64, 0, 0));
    unlink(f); rmdir(d);
  }
  // Sound: without this iOS gives the app the "ambient" kind of sound, which the silent switch mutes; a game should play like a video does.
  { NSError* E = nil; AVAudioSession* A = [AVAudioSession sharedInstance];
    BOOL Ok = [A setCategory:AVAudioSessionCategoryPlayback error:&E] && [A setActive:YES error:&E];
    dprintf(2, "[app] sound session %s, volume %.2f%s%s\n", Ok ? "on" : "FAILED", A.outputVolume, E ? ": " : "", E ? E.localizedDescription.UTF8String : ""); }
  // The game's own defaults (SCREEN_W, SCREEN_H, DEFAULT_CVARS, MESH_PIXELS in games/<id>/game.env); the launch environment still wins.
  // Palworld: what measured best on the iPhone 16 Pro Max (docs/bench.tsv). The screen is 960 x 540 with the 3D world drawn at 60 % of that
  // and scaled up by the game; the game only accepts its scale while running (madeira_cvars.h). Motion blur smeared everything that moved.
  setenv("MADEIRA_SCREEN_W", GAME_STR(GAME_SCREEN_W), 0);
  setenv("MADEIRA_SCREEN_H", GAME_STR(GAME_SCREEN_H), 0);
  if (sizeof GAME_DEFAULT_CVARS > 1) setenv("MADEIRA_CVARS", GAME_DEFAULT_CVARS, 0);
  if (sizeof GAME_MESH_PIXELS > 1) setenv("MADEIRA_MESH_PIXELS", GAME_MESH_PIXELS, 0);
  setenv("MADEIRA_FRAMEGEN", "1", 0);           // a made-up picture between every two real ones: 30 real a second look like 60 (0 = off)
  setenv("MADEIRA_FRAMEGEN_EVEN", "2", 0);
  // THREAD_QOS in game.env. Palworld: the main game thread is the limit in busy scenes and iOS kept it on the fast cores only three quarters
  // of the time; as a time-critical thread it stays there (recorded: 75 % -> 100 %). The helpers of long jobs stay on the slow cores.
  if (sizeof GAME_THREAD_QOS > 1) setenv("MADEIRA_THREAD_QOS", GAME_THREAD_QOS, 0);
  setenv("DXMT_LOG_LEVEL", "info", 1);
  setenv("DXMT_CENSUS_THROTTLE", "1", 0);     // memory counts once every 10 s, not several times a second (they were half the log)
  setenv("MADEIRA_NO_GL", "1", 1);
  setenv("MADEIRA_CA_BUNDLE", [Bundle stringByAppendingPathComponent:@"cacert.pem"].UTF8String, 1);
  // The emulator's cache resizing reads the clock through an x64 entry it cannot run without JIT.
  setenv("FEX_DYNAMICL1CACHE", "0", 1);
  // Every chip this runs on (A13 and later) has loads and stores that are ordered as on a PC and take an offset: one instruction
  // where the translation otherwise needs two. Translated code made without this still runs.
  setenv("FEX_MADEIRA_HOSTPROBE", "LRCPC2=1", 0);
  setenv("MADEIRA_FAST_IMPORTS", "0", 1);   // writes new x64 stubs while running: they cannot be signed
  // Madeira's own defaults, which its app sets and this one must too (WineProcessBridge.m):
  setenv("MADEIRA_FASTSYNC", "auto", 0);      // threads wait on each other without asking the server
  // A thread that only reads the clock in a loop (the game waiting for the graphics chip) naps 100 us at a time.
  // Otherwise it reads it about 5 million times a second, and iOS slows every core down for the power it uses.
  setenv("MADEIRA_QPC_SPIN_RELIEF", "100", 0);
  setenv("MADEIRA_QPC_SPIN_GAPS", "1", 0);
  setenv("DXMT_IOS_CACHE_DIR", "1", 0);       // keep converted shaders between runs
  // A large game passes the 6 GB iOS allows: back its data with a file, and halve large textures.
  NSString* Swap = [NSTemporaryDirectory() stringByAppendingPathComponent:@"madeira-swap.bin"];
  [Fm removeItemAtPath:Swap error:nil];
  if ([Fm createFileAtPath:Swap contents:nil attributes:@{NSFileProtectionKey: NSFileProtectionNone}]) {
    setenv("MADEIRA_SWAP_FILE", Swap.UTF8String, 1);
    setenv("MADEIRA_SWAP_MB", "4096", 1);
    setenv("MADEIRA_SWAP_COVERAGE", "broad", 1);
    setenv("MADEIRA_SWAP_MIN_KB", "1024", 1);
  }
  // Textures are made without their sharpest level to save memory (d3d11.mipClampBC=1). On a phone with more memory the game moves
  // textures between sizes far more often, and with the sharpest level gone some of those moves leave a level empty: black ground in a
  // ring around the player (seen on a 12 GB phone, about 330 empty levels in one minute against 3 on the 8 GB one). So 10 GB and up
  // keeps every level. MADEIRA_MIP_CLAMP=0 or 1 in the launch environment decides for a test.
  { const char* V = getenv("MADEIRA_MIP_CLAMP"); BOOL Clamp = V && *V ? *V != '0' : NSProcessInfo.processInfo.physicalMemory < 10ull << 30;
    dprintf(2, "[app] textures %s their sharpest level\n", Clamp ? "lose" : "keep");
    setenv("DXMT_CONFIG", Clamp ? "d3d11.mipClampBC=1" : "d3d11.mipClampBC=0", 1); }
  wineserver_set_nls_dir([Bundle stringByAppendingPathComponent:@"nls"].UTF8String);
  wineserver_log_set_file([Docs stringByAppendingPathComponent:@"wine-log.txt"].UTF8String);
  pthread_attr_t A;
  pthread_attr_init(&A);
  pthread_attr_setstacksize(&A, 8 << 20);
  pthread_t S, W;
  pthread_create(&S, &A, Server, nullptr);
  sleep(1);
  // "C:\\folder\\program.exe" as launch argument runs that program in its own folder.
  if (!strncmp(Scene(), "C:\\", 3)) {
    NSString* Win = @(Scene());
    NSRange Cut = [Win rangeOfString:@"\\" options:NSBackwardsSearch];
    NSString* Dir = [Win substringToIndex:Cut.location + 1];
    NSString* Unix = [C stringByAppendingPathComponent:[[Dir substringFromIndex:3] stringByReplacingOccurrencesOfString:@"\\" withString:@"/"]];
    int r = chdir(Unix.UTF8String);
    setenv("PWD", Unix.UTF8String, 1);
    setenv("MADEIRA_INITIAL_CWD", Dir.UTF8String, 1);
    Say([NSString stringWithFormat:@"Program: %@ (folder %d)", Win, r]);
  }
  // Steam games: Valve's client runs inside the game's process and signs in first (aot/steam/host.c).
  // Second launch argument "check": load the client and stop, without signing in.
  NSArray* Args = NSProcessInfo.processInfo.arguments;
  NSString* SteamDir = @"C:\\Program Files (x86)\\Steam";
  NSString* Common = [SteamDir stringByAppendingString:@"\\steamapps\\common\\"];
  if ([@(Scene()) hasPrefix:Common]) {
    const BOOL Check = Args.count > 2 && [Args[2] isEqual:@"check"];
    [SteamGate clearTransfer];
    if (!Check && !SteamGate.signedIn) {
      Say(@"Waiting for your Steam sign-in...");
      dispatch_semaphore_t Closed = dispatch_semaphore_create(0);
      dispatch_async(dispatch_get_main_queue(), ^{ [SteamGate presentFrom:Root done:^{ dispatch_semaphore_signal(Closed); }]; });
      dispatch_semaphore_wait(Closed, DISPATCH_TIME_FOREVER);
      if (!SteamGate.signedIn) { Say(@"Not signed in to Steam. Open the app again to sign in."); Fail(@"Not signed in to Steam."); return nullptr; }
    }
    NSString* Rest = [@(Scene()) substringFromIndex:Common.length];
    NSString* Install = [Common stringByAppendingString:[Rest componentsSeparatedByString:@"\\"][0]];
    setenv("MADEIRA_INPROC_STEAM", "1", 1);
    setenv("MADEIRA_STEAM_HOST_APPID", GAME_STR(GAME_STEAM_APP_ID), 1);
    // What Steam sets for a game it starts. It must be there from the start: the game's Steam
    // library reads its copy of the environment as it loads, before the host has run.
    setenv("SteamAppId", GAME_STR(GAME_STEAM_APP_ID), 1);
    setenv("SteamGameId", GAME_STR(GAME_STEAM_APP_ID), 1);
    setenv("MADEIRA_STEAM_HOST_CLIENT_DIR", SteamDir.UTF8String, 1);
    setenv("MADEIRA_STEAM_HOST_EXPECTED_INSTALL", Install.UTF8String, 1);
    if (!Check) {
      NSString* File = [SteamGate transferWithAppID:GAME_STEAM_APP_ID];
      if (!File) { Say(@"The Steam sign-in could not be read. Open the app again."); Fail(@"The Steam sign-in could not be read."); return nullptr; }
      setenv("MADEIRA_DOCK_AUTH_FILE", File.UTF8String, 1);
      setenv("MADEIRA_STEAM_HOST_LOGIN", "1", 1);
      setenv("MADEIRA_STEAM_HOST_LAUNCH", "1", 1);
    }
  }
  // As Madeira does: hand the first process its server connection directly.
  int Pair[2];
  if (socketpair(AF_UNIX, SOCK_STREAM, 0, Pair)) return nullptr;
  char Num[16];
  snprintf(Num, sizeof Num, "%d", Pair[1]);
  setenv("WINESERVERSOCKET", Num, 1);
  wineserver_inject_client_fd(Pair[0]);
  Say(@"Wine server started; starting Windows…");
  pthread_create(&W, &A, Wine, nullptr);
  NSString* Shown = @"";
  for (int i = 0; i < 1800; i++) {
    sleep(1);
    if (i % 10 == 5) Sample();
    NSString* Text = [NSString stringWithContentsOfFile:Out encoding:NSUTF8StringEncoding error:nil] ?: @"";
    if (Text.length > Shown.length) {
      Say([[Text substringFromIndex:Shown.length] stringByTrimmingCharactersInSet:NSCharacterSet.newlineCharacterSet]);
      Shown = Text;
    }
    if ([Text containsString:@"done"]) return nullptr;
  }
  Say(@"The Windows program did not finish in 30 minutes");
  return nullptr;
}

// The game's screen. Opened by its icon it turns with the phone, the picture as large as fits with the controls over it;
// tests keep the upright layout their pictures are checked against.
@interface GameScreen : UIViewController
@property(nonatomic, strong) UIView* over;
@end
@implementation GameScreen
- (UIInterfaceOrientationMask)supportedInterfaceOrientations { return Menu ? UIInterfaceOrientationMaskAllButUpsideDown : UIInterfaceOrientationMaskPortrait; }
- (BOOL)prefersStatusBarHidden { return self.over != nil; }
- (BOOL)prefersHomeIndicatorAutoHidden { return self.over != nil; }
- (UIRectEdge)preferredScreenEdgesDeferringSystemGestures { return self.over ? UIRectEdgeAll : UIRectEdgeNone; }
- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  if (!Menu) return;
  Game.frame = [PalMenu pictureIn:self.view.bounds safe:self.view.safeAreaInsets];
  self.over.frame = self.view.bounds;
}
- (void)play {
  self.over = [PalMenu overlay];
  [self.view insertSubview:self.over aboveSubview:Game];
  [self setNeedsStatusBarAppearanceUpdate]; [self setNeedsUpdateOfHomeIndicatorAutoHidden]; [self setNeedsUpdateOfScreenEdgesDeferringSystemGestures];
  // Sideways on a phone; it can still be turned back.
  if (self.view.bounds.size.height > self.view.bounds.size.width * 1.5)
    [self.view.window.windowScene requestGeometryUpdateWithPreferences:[[UIWindowSceneGeometryPreferencesIOS alloc] initWithInterfaceOrientations:UIInterfaceOrientationMaskLandscapeRight] errorHandler:^(NSError*) {}];
}
@end

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow* window;
@end
@implementation SceneDelegate
- (void)scene:(UIScene*)Scene willConnectToSession:(UISceneSession*)Session options:(UISceneConnectionOptions*)Options {
  self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene*)Scene];
  Menu = NSProcessInfo.processInfo.arguments.count < 2;
  GameScreen* C = [GameScreen new];
  C.view.backgroundColor = UIColor.blackColor;
  // 16:9 picture on top, progress text below.
  // The scene can come back sideways (it was last used that way from its icon) before it turns upright for a test:
  // lay the test screen out for the upright size either way.
  CGSize Full = Scene ? ((UIWindowScene*)Scene).coordinateSpace.bounds.size : CGSizeMake(390, 844);
  CGFloat W = MIN(Full.width, Full.height), H = MAX(Full.width, Full.height);
  CGFloat Top = W * 1.6 > H ? 160 : 60;      // a nearly square (unfolded) screen shows its clock at the side, lower down: stay under it
  Game = [[GameView alloc] initWithFrame:CGRectMake(0, Top, W, W * 9 / 16)];
  Game.backgroundColor = UIColor.darkGrayColor;
  CAMetalLayer* Layer = (CAMetalLayer*)Game.layer;
  Layer.device = MTLCreateSystemDefaultDevice();
  Layer.pixelFormat = MTLPixelFormatBGRA8Unorm;
  Layer.opaque = YES;
  Layer.drawableSize = CGSizeMake(ScreenW(), ScreenH());
  madeira_display_set_layer(Layer);
  Game.userInteractionEnabled = winios_post_touch_down != nullptr;
  [C.view addSubview:Game];
  CGRect Below = CGRectMake(0, 0, W, 0);
  Below.origin.y = Top + W * 9 / 16;
  Below.size.height = 70;      // progress text; the touch controls are under it
  View = [[UITextView alloc] initWithFrame:Below];
  View.backgroundColor = UIColor.blackColor;
  View.textColor = UIColor.whiteColor;
  View.font = [UIFont monospacedSystemFontOfSize:12 weight:UIFontWeightRegular];
  View.editable = NO;
  View.text = @"";
  View.textContainerInset = UIEdgeInsetsMake(4, 10, 4, 10);
  [C.view addSubview:View];
  Chosen = dispatch_semaphore_create(0);
  if (!Menu) AddPad(C.view, CGRectMake(0, CGRectGetMaxY(Below) + 4, W, H - CGRectGetMaxY(Below) - 30));
  self.window.rootViewController = Root = C;
  if (Menu) {
    View.hidden = YES;      // the test's progress text
    [PalMenu showOn:C play:^{
      [C play];
      dispatch_semaphore_signal(Chosen);
    }];
  }
  [self.window makeKeyAndVisible];
  UIApplication.sharedApplication.idleTimerDisabled = YES;  // stay unlocked between runs
  static dispatch_once_t Once;
  dispatch_once(&Once, ^{
    pthread_t T;
    pthread_create(&T, nullptr, Run, nullptr);
    // A tap from the Mac, for tests with nobody at the phone (aot/ios/tap.sh): Documents/tap.txt holds
    // "x y" in the game's 1280x720 picture. It is pressed once and the file removed.
    if (winios_post_touch_down) dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
      NSString* Tap = [Docs stringByAppendingPathComponent:@"tap.txt"];
      [NSFileManager.defaultManager removeItemAtPath:Tap error:nil];   // never one left from an earlier run
      for (;; usleep(300000)) @autoreleasepool {
        NSString* T = [NSString stringWithContentsOfFile:Tap encoding:NSUTF8StringEncoding error:nil];
        // "key V M" holds the Windows key with code V (87 = W) for M milliseconds instead.
        __block int V = 0, Ms = 0;
        if (T && winios_post_key && sscanf(T.UTF8String, "key %d %d", &V, &Ms) == 2) {
          [NSFileManager.defaultManager removeItemAtPath:Tap error:nil];
          if (V < 1 || V > 254 || Ms < 1 || Ms > 60000) continue;
          dprintf(2, "[app] key from the Mac: %d for %d ms\n", V, Ms);
          dispatch_sync(dispatch_get_main_queue(), ^{ winios_post_key(V, 1); });
          usleep(Ms * 1000);
          dispatch_sync(dispatch_get_main_queue(), ^{ winios_post_key(V, 0); });
          continue;
        }
        // "pad B M" holds controller buttons (their XInput bits, in hex) for M milliseconds.
        if (T && Menu && sscanf(T.UTF8String, "pad %x %d", &V, &Ms) == 2) {
          [NSFileManager.defaultManager removeItemAtPath:Tap error:nil];
          dprintf(2, "[app] controller buttons from the Mac: %04x for %d ms\n", V, Ms);
          dispatch_sync(dispatch_get_main_queue(), ^{ [PalMenu hold:V]; }); usleep(MIN(Ms, 60000) * 1000); dispatch_sync(dispatch_get_main_queue(), ^{ [PalMenu hold:0]; });
          continue;
        }
        // "move X Y" turns the camera as a finger on the look area does.
        if (T && winios_pointer && sscanf(T.UTF8String, "move %d %d", &V, &Ms) == 2) {
          [NSFileManager.defaultManager removeItemAtPath:Tap error:nil];
          for (int I = 0; I < 20; I++, usleep(16000)) dispatch_sync(dispatch_get_main_queue(), ^{ winios_pointer(V / 20, Ms / 20, PadMove, 0); });
          continue;
        }
        // "hit N": N presses of the left mouse button, as tapping Hit does.
        if (T && winios_pointer && sscanf(T.UTF8String, "hit %d", &V) == 1) {
          [NSFileManager.defaultManager removeItemAtPath:Tap error:nil];
          dprintf(2, "[app] %d hits from the Mac\n", V);
          for (int I = 0; I < V && I < 200; I++) {
            dispatch_sync(dispatch_get_main_queue(), ^{ winios_pointer(0, 0, PadLeftDown, 0); }); usleep(90000);
            dispatch_sync(dispatch_get_main_queue(), ^{ winios_pointer(0, 0, PadLeftUp, 0); }); usleep(160000);
          }
          continue;
        }
        int X = -1, Y = -1;
        if (!T || sscanf(T.UTF8String, "%d %d", &X, &Y) != 2) continue;
        [NSFileManager.defaultManager removeItemAtPath:Tap error:nil];
        if (X < 0 || X >= 1280 || Y < 0 || Y >= 720) continue;
        dprintf(2, "[app] tap from the Mac at %d %d\n", X, Y);
        X = X * ScreenW() / 1280; Y = Y * ScreenH() / 720;   // taps are always given for a 1280x720 picture
        dispatch_sync(dispatch_get_main_queue(), ^{ winios_post_touch_move(X, Y); });
        usleep(150000);
        dispatch_sync(dispatch_get_main_queue(), ^{ winios_post_touch_down(X, Y); });
        usleep(150000);
        dispatch_sync(dispatch_get_main_queue(), ^{ winios_post_touch_up(X, Y); });
      }
    });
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
