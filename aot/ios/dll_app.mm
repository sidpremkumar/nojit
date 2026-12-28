// iPhone test app: runs Windows DLL code that was signed into the app, with no JIT.
#import <UIKit/UIKit.h>
#include <sys/sysctl.h>
#include <pthread.h>
extern "C" {
#include "../dll_load.h"
int csops(pid_t, unsigned int, void*, size_t);
}

static UITextView* View;
static FILE* LogFile;
static int Loaded = 1;

static void Say(const char* Line) {
  printf("%s\n", Line);
  fflush(stdout);
  if (LogFile) fprintf(LogFile, "%s\n", Line), fflush(LogFile);
  NSString* S = [NSString stringWithUTF8String:Line];
  dispatch_async(dispatch_get_main_queue(), ^{
    View.text = [View.text stringByAppendingFormat:@"%@\n", S];
  });
}

static void* Run(void*) {
  uint32_t Flags = 0;
  csops(getpid(), 0, &Flags, sizeof Flags);
  Say([NSString stringWithFormat:@"Debugger/JIT: %s", (Flags & 0x10000000) ? "attached" : "none"].UTF8String);
  Say("Windows DLLs signed into this app, run directly:");
  if (!Loaded) dll_test(Say);
  else Say("  FAIL the DLLs could not be mapped");
  Say("DONE");
  return nullptr;
}

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property(nonatomic, strong) UIWindow* window;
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
    NSString* Docs = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES)[0];
    LogFile = fopen([Docs stringByAppendingPathComponent:@"dll-log.txt"].UTF8String, "w");
    Loaded = dll_load();  // first, before anything else can take the addresses
    return UIApplicationMain(argc, argv, nil, NSStringFromClass(AppDelegate.class));
  }
}
