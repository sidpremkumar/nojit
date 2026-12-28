// Touch controls under the picture: a stick to walk, an area to look around, and buttons that press the game's own keys.
#pragma once
extern "C" __attribute__((weak)) void winios_pointer(int x, int y, unsigned int flags, unsigned int data);
enum { PadMove = 1, PadLeftDown = 2, PadLeftUp = 4, PadRightDown = 8, PadRightUp = 16 };   // Windows' MOUSEEVENTF_ values

// Walks with W A S D; pushed all the way it also holds Shift to run.
@interface PadStick : UIView
@end
@implementation PadStick { UIView* Knob; int Held[5]; }
- (instancetype)initWithFrame:(CGRect)F {
  if ((self = [super initWithFrame:F])) {
    self.backgroundColor = [UIColor colorWithWhite:1 alpha:0.10]; self.layer.cornerRadius = F.size.width / 2;
    Knob = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 64, 64)]; Knob.userInteractionEnabled = NO; Knob.layer.cornerRadius = 32;
    Knob.backgroundColor = [UIColor colorWithWhite:1 alpha:0.45]; Knob.center = CGPointMake(F.size.width / 2, F.size.height / 2); [self addSubview:Knob];
    self.accessibilityLabel = @"Walk";
  }
  return self;
}
- (void)hold:(int)I key:(int)Key down:(BOOL)Down { if (Held[I] != Down) { Held[I] = Down; winios_post_key(Key, Down); } }
- (void)at:(CGPoint)P {
  CGFloat R = self.bounds.size.width / 2, X = (P.x - R) / R, Y = (P.y - R) / R, L = hypot(X, Y);
  if (L > 1) { X /= L; Y /= L; }
  Knob.center = CGPointMake(R + X * R * 0.7, R + Y * R * 0.7);
  const CGFloat T = L < 0.25 ? 9 : 0.38;      // 9: too close to the middle, nothing is held
  [self hold:0 key:'W' down:Y < -T]; [self hold:1 key:'S' down:Y > T]; [self hold:2 key:'A' down:X < -T]; [self hold:3 key:'D' down:X > T];
  [self hold:4 key:0x10 down:L > 1.05];
}
- (void)touchesBegan:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self at:[T.anyObject locationInView:self]]; }
- (void)touchesMoved:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self at:[T.anyObject locationInView:self]]; }
- (void)touchesEnded:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self at:CGPointMake(self.bounds.size.width / 2, self.bounds.size.height / 2)]; }
- (void)touchesCancelled:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self touchesEnded:T withEvent:E]; }
@end

// A finger moving here turns the camera.
@interface PadLook : UIView
@end
@implementation PadLook { CGFloat RestX, RestY; }
- (void)touchesMoved:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E {
  UITouch* F = T.anyObject; CGPoint A = [F previousLocationInView:self], B = [F locationInView:self];
  RestX += (B.x - A.x) * 2.5; RestY += (B.y - A.y) * 2.5;
  const int X = (int)RestX, Y = (int)RestY; RestX -= X; RestY -= Y;
  if (X || Y) winios_pointer(X, Y, PadMove, 0);
}
@end

// Holds a Windows key, or a mouse button (Key 1 = left, 2 = right), for as long as it is touched.
@interface PadButton : UIView
@property(nonatomic) int key;
@end
@implementation PadButton
+ (void)add:(NSString*)Name key:(int)Key x:(CGFloat)X y:(CGFloat)Y size:(CGFloat)S to:(UIView*)V {
  PadButton* B = [[PadButton alloc] initWithFrame:CGRectMake(X - S / 2, Y - S / 2, S, S)];
  B.key = Key; B.layer.cornerRadius = S / 2; B.backgroundColor = [UIColor colorWithWhite:1 alpha:0.18]; B.accessibilityLabel = Name;
  UILabel* L = [[UILabel alloc] initWithFrame:B.bounds]; L.text = Name; L.textAlignment = NSTextAlignmentCenter; L.textColor = UIColor.whiteColor;
  L.font = [UIFont systemFontOfSize:S > 66 ? 16 : 13 weight:UIFontWeightSemibold]; L.adjustsFontSizeToFitWidth = YES; [B addSubview:L]; [V addSubview:B];
}
- (void)press:(BOOL)Down {
  self.backgroundColor = [UIColor colorWithWhite:1 alpha:Down ? 0.5 : 0.18];
  if (self.key == 1) winios_pointer(0, 0, Down ? PadLeftDown : PadLeftUp, 0);
  else if (self.key == 2) winios_pointer(0, 0, Down ? PadRightDown : PadRightUp, 0);
  else winios_post_key(self.key, Down);
}
- (void)touchesBegan:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self press:YES]; }
- (void)touchesEnded:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self press:NO]; }
- (void)touchesCancelled:(NSSet<UITouch*>*)T withEvent:(UIEvent*)E { [self press:NO]; }
@end

static void AddPad(UIView* To, CGRect F) {
  if (!winios_pointer || !winios_post_key || F.size.height < 330) return;
  UIView* P = [[UIView alloc] initWithFrame:F]; P.multipleTouchEnabled = YES; [To addSubview:P];
  const CGFloat W = F.size.width, H = F.size.height;
  PadLook* Look = [[PadLook alloc] initWithFrame:CGRectMake(W * 0.44, 60, W * 0.56, H - 60)]; Look.backgroundColor = [UIColor colorWithWhite:1 alpha:0.04];
  Look.layer.cornerRadius = 24; Look.accessibilityLabel = @"Look around"; [P addSubview:Look];
  struct { NSString* N; int K; } Top[] = {{@"Menu", 0x1B}, {@"Bag", 0x09}, {@"Map", 'M'}, {@"Build", 'B'}, {@"Pal", 'E'}, {@"Ball", 'Q'}};
  for (int I = 0; I < 6; I++) [PadButton add:Top[I].N key:Top[I].K x:W * (I + 0.5) / 6 y:28 size:52 to:P];
  const CGFloat S = MIN(W * 0.40, 170);
  [P addSubview:[[PadStick alloc] initWithFrame:CGRectMake(W * 0.02 + 4, H - S - 60, S, S)]];
  [PadButton add:@"Crouch" key:'C' x:W * 0.10 y:H - S - 100 size:54 to:P]; [PadButton add:@"Weapon" key:'2' x:W * 0.27 y:H - S - 100 size:54 to:P];
  [PadButton add:@"Jump" key:0x20 x:W * 0.88 y:H - 90 size:76 to:P]; [PadButton add:@"Hit" key:1 x:W * 0.88 y:H - 180 size:76 to:P];
  [PadButton add:@"Use" key:'F' x:W * 0.67 y:H - 70 size:66 to:P]; [PadButton add:@"Aim" key:2 x:W * 0.67 y:H - 150 size:62 to:P];
}
