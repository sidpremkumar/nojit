// Classes the simulator lacks. Upscaling reports itself unsupported; nothing shares textures.
#import <Foundation/Foundation.h>
@interface MTLFXSpatialScalerDescriptor : NSObject @end
@implementation MTLFXSpatialScalerDescriptor
+ (BOOL)supportsDevice:(id)d { return NO; }
@end
@interface MTLFXTemporalScalerDescriptor : NSObject @end
@implementation MTLFXTemporalScalerDescriptor
+ (BOOL)supportsDevice:(id)d { return NO; }
@end
@interface MTLSharedTextureHandle : NSObject @end
@implementation MTLSharedTextureHandle @end

// The simulator stops the program over a pipeline that draws into nothing (no colour, depth or
// stencil). Real devices allow it. Here such a pipeline is made with rasterisation switched off.
#import <Metal/Metal.h>
#import <objc/runtime.h>
static id Drawable(id D) {
  static int Seen;
  if (Seen < 40) { MTLRenderPipelineDescriptor* P = D; fprintf(stderr, "[sim] pipeline %d: %s raster %d colour0 %lu depth %lu\n", Seen++, object_getClassName(D), (int)[D isRasterizationEnabled], (unsigned long)P.colorAttachments[0].pixelFormat, (unsigned long)[D depthAttachmentPixelFormat]); }
  for (int i = 0; i < 8; i++)
    if (((MTLRenderPipelineDescriptor*)D).colorAttachments[i].pixelFormat != MTLPixelFormatInvalid) return D;
  if ([D depthAttachmentPixelFormat] != MTLPixelFormatInvalid || [D stencilAttachmentPixelFormat] != MTLPixelFormatInvalid) return D;
  // Even with rasterisation off the simulator wants one format: name one that is never written.
  id C = [D copy];
  [C setRasterizationEnabled:NO];
  [C setFragmentFunction:nil];
  ((MTLRenderPipelineDescriptor*)C).colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
  ((MTLRenderPipelineDescriptor*)C).colorAttachments[0].writeMask = MTLColorWriteMaskNone;
  return C;
}
static int DrawMode(void);
static void SimPipelines(void) {
  Class K = [MTLCreateSystemDefaultDevice() class];
  for (NSString* Name in @[@"newRenderPipelineStateWithDescriptor:error:", @"newRenderPipelineStateWithDescriptor:options:reflection:error:", @"newRenderPipelineStateWithMeshDescriptor:options:reflection:error:"])
    fprintf(stderr, "[sim] %s has %s: %d\n", class_getName(K), Name.UTF8String, class_getInstanceMethod(K, NSSelectorFromString(Name)) != NULL);
  SEL Plain = @selector(newRenderPipelineStateWithDescriptor:error:);
  fprintf(stderr, "[sim] pipeline hooks on %s\n", class_getName(K));
  Method M = class_getInstanceMethod(K, Plain);
  if (M) {
    id (*Old)(id, SEL, id, NSError**) = (void*)method_getImplementation(M);
    method_setImplementation(M, imp_implementationWithBlock(^id(id S, id D, NSError** E) { return Old(S, Plain, Drawable(D), E); }));
  }
  for (NSString* Name in @[@"newRenderPipelineStateWithDescriptor:options:reflection:error:",
                           @"newRenderPipelineStateWithMeshDescriptor:options:reflection:error:"]) {
    SEL Sel = NSSelectorFromString(Name);
    Method N = class_getInstanceMethod(K, Sel);
    if (!N) continue;
    id (*Old)(id, SEL, id, NSUInteger, void*, NSError**) = (void*)method_getImplementation(N);
    method_setImplementation(N, imp_implementationWithBlock(^id(id S, id D, NSUInteger O, void* R, NSError** E) { return Old(S, Sel, Drawable(D), O, R, E); }));
  }
}
// The simulator's command buffer lacks the frame-pacing present; show the frame at once instead.
static void SimPresent(void) {
  id<MTLCommandBuffer> B = [[MTLCreateSystemDefaultDevice() newCommandQueue] commandBuffer];
  class_addMethod([B class], NSSelectorFromString(@"presentDrawable:afterMinimumDuration:"),
    imp_implementationWithBlock(^(id<MTLCommandBuffer> S, id<MTLDrawable> D, double Min) { [S presentDrawable:D]; }), "v@:@d");
}
// The simulator's graphics service crashes on the game's drawing, taking the game with it. Preparing
// code needs no picture, so draws and compute dispatches are left out (SIM_DRAW=1 keeps them).
static void Nothing(id S, SEL C) {}
static void Quiet(Class K) {
  unsigned gone = 0;
  for (Class C = K; C && C != NSObject.class; C = class_getSuperclass(C)) {   // inherited ones too
    unsigned n = 0;
    Method* M = class_copyMethodList(C, &n);
    for (unsigned i = 0; i < n; i++) {
      NSString* Name = NSStringFromSelector(method_getName(M[i]));
      if ([Name hasPrefix:@"draw"] || [Name hasPrefix:@"dispatch"] || [Name hasPrefix:@"executeCommandsInBuffer"])
        method_setImplementation(M[i], (IMP)Nothing), gone++;
    }
    free(M);
  }
  fprintf(stderr, "[sim] %s: %u drawing calls left out\n", class_getName(K), gone);
}
// SIM_DRAW=2 keeps drawing but still leaves out compute work, to try to see the picture.
static int DrawMode(void) { const char* E = getenv("SIM_DRAW"); return E ? atoi(E) : 0; }
static void SimNoDraw(void) {
  if (DrawMode() == 1) return;
  id<MTLDevice> D = MTLCreateSystemDefaultDevice();
  id<MTLCommandQueue> Q = [D newCommandQueue];
  id<MTLCommandBuffer> B = [Q commandBuffer];
  MTLTextureDescriptor* T = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:4 height:4 mipmapped:NO];
  T.usage = MTLTextureUsageRenderTarget;
  T.storageMode = MTLStorageModePrivate;
  MTLRenderPassDescriptor* P = [MTLRenderPassDescriptor renderPassDescriptor];
  P.colorAttachments[0].texture = [D newTextureWithDescriptor:T];
  id<MTLRenderCommandEncoder> R = [B renderCommandEncoderWithDescriptor:P];
  if (!DrawMode()) Quiet([R class]);
  [R endEncoding];
  id<MTLComputeCommandEncoder> C = [B computeCommandEncoder];
  Quiet([C class]);
  [C endEncoding];
  [B commit];
}
// Building the game's shaders also brings that service down. With drawing left out their content does
// not matter, so every pipeline is the same tiny one.
static void SimPlainPipelines(void) {
  if (DrawMode() == 1) return;
  id<MTLDevice> D = MTLCreateSystemDefaultDevice();
  NSError* E = nil;
  id<MTLLibrary> L = [D newLibraryWithSource:@"vertex float4 v() { return float4(0); }\nkernel void k() {}" options:nil error:&E];
  MTLRenderPipelineDescriptor* R = [MTLRenderPipelineDescriptor new];
  R.vertexFunction = [L newFunctionWithName:@"v"];
  R.rasterizationEnabled = NO;
  R.colorAttachments[0].pixelFormat = MTLPixelFormatBGRA8Unorm;
  id Draw = [D newRenderPipelineStateWithDescriptor:R error:&E];
  id Compute = [D newComputePipelineStateWithFunction:[L newFunctionWithName:@"k"] error:&E];
  if (!Draw || !Compute) { fprintf(stderr, "[sim] no tiny pipeline: %s\n", E.localizedDescription.UTF8String); return; }
  Class K = [D class];
  struct { const char* name; id state; int args; } Swap[] = {
    {"newRenderPipelineStateWithDescriptor:error:", Draw, 2}, {"newRenderPipelineStateWithDescriptor:options:reflection:error:", Draw, 4},
    {"newRenderPipelineStateWithMeshDescriptor:options:reflection:error:", Draw, 4}, {"newComputePipelineStateWithDescriptor:options:reflection:error:", Compute, 4}};
  for (int i = 0; i < 4; i++) {
    if (DrawMode() == 2 && Swap[i].state == Draw) {       // real ones; the tiny one only if that fails
      SEL Sel = sel_registerName(Swap[i].name);
      Method M = class_getInstanceMethod(K, Sel);
      if (M && Swap[i].args == 2) {
        id (*Old)(id, SEL, id, NSError**) = (void*)method_getImplementation(M);
        method_setImplementation(M, imp_implementationWithBlock(^id(id S, id A, NSError** Err) { return Old(S, Sel, A, Err) ?: Draw; }));
      }
      continue;
    }
    Method M = class_getInstanceMethod(K, sel_registerName(Swap[i].name));
    if (!M) continue;
    id State = Swap[i].state;
    method_setImplementation(M, Swap[i].args == 2 ? imp_implementationWithBlock(^id(id S, id A, NSError** Err) { return State; })
                                                  : imp_implementationWithBlock(^id(id S, id A, NSUInteger O, void* Refl, NSError** Err) { return State; }));
  }
  fprintf(stderr, "[sim] every pipeline is the tiny one\n");
}
// Installed once the app is running, when its log is open.
__attribute__((constructor)) static void SimHooks(void) { dispatch_async(dispatch_get_main_queue(), ^{ SimPipelines(); SimPresent(); SimNoDraw(); SimPlainPipelines(); }); }

// The simulator has no frame generation: say so.
@interface MTLFXFrameInterpolatorDescriptor : NSObject
@end
@implementation MTLFXFrameInterpolatorDescriptor
+ (BOOL)supportsDevice:(id)Device { return NO; }
@end
