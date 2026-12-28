// The simulator's headers leave out two phone-only calls. Neither is reached there (no OpenGL).
#ifdef __OBJC__   // also handed to the plain C files
#import <Foundation/Foundation.h>
#import <IOSurface/IOSurfaceRef.h>
#import <OpenGLES/EAGL.h>
@interface EAGLContext (Sim)
- (BOOL)texImageIOSurface:(IOSurfaceRef)s target:(NSUInteger)t internalFormat:(NSUInteger)i width:(uint32_t)w height:(uint32_t)h format:(NSUInteger)f type:(NSUInteger)y plane:(uint32_t)p;
@end
@interface NSObject (SimPresent)
- (void)presentDrawable:(id)d afterMinimumDuration:(double)m;
@end
#endif
