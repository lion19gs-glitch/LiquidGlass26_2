// LiquidGlass26 - iOS 26 "Liquid Glass" tarzı Dock, Bugün widget'ları ve kilit ekranı saati
// iOS 12 / Rootful / Theos (Logos)
// Saat: Retica ile uyumlu. Retica'nın ayarladığı yazı tipini okur, üstüne cam yazı çizer.

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static NSString *const kLGPrefsPath  = @"/var/mobile/Library/Preferences/com.lion19gs.liquidglass26.plist";
static NSString *const kLGNotifyName = @"com.lion19gs.liquidglass26/ReloadPrefs";

static BOOL    lgEnabled        = YES;
static BOOL    lgDockEnabled    = YES;
static BOOL    lgWidgetsEnabled = YES;
static BOOL    lgClockEnabled   = YES;
static CGFloat lgGlassIntensity = 0.35;

// Cam uygulanan view'lar (ayar değişince yeniden çizmek için, zayıf referans)
static NSHashTable *lgViews;

static void LGLoadPrefs(void) {
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:kLGPrefsPath];
    id v;
    v = prefs[@"enabled"];        lgEnabled        = v ? [v boolValue] : YES;
    v = prefs[@"dockEnabled"];    lgDockEnabled    = v ? [v boolValue] : YES;
    v = prefs[@"widgetsEnabled"]; lgWidgetsEnabled = v ? [v boolValue] : YES;
    v = prefs[@"clockEnabled"];   lgClockEnabled   = v ? [v boolValue] : YES;
    v = prefs[@"glassIntensity"]; lgGlassIntensity = v ? [v floatValue] : 0.35;
}

static void LGPrefsChanged(CFNotificationCenterRef center, void *observer,
                           CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    LGLoadPrefs();
    dispatch_async(dispatch_get_main_queue(), ^{
        for (UIView *v in [lgViews allObjects]) {
            [v setNeedsLayout];
        }
    });
}

static void LGRegister(UIView *v) {
    if (v && lgViews) [lgViews addObject:v];
}

// ---------------------------------------------------------------
// Dock / widget camı
// ---------------------------------------------------------------
static void applyLiquidGlassToView(UIView *target, CGFloat radius, CGFloat intensity) {
    if (!target) return;

    target.layer.cornerRadius = radius;
    target.layer.masksToBounds = YES;

    CAGradientLayer *refraction = (CAGradientLayer *)[target.layer valueForKey:@"lgRefractionLayer"];
    if (!refraction) {
        refraction = [CAGradientLayer layer];
        refraction.startPoint = CGPointMake(0.05, 0.0);
        refraction.endPoint   = CGPointMake(0.95, 1.0);
        [target.layer insertSublayer:refraction atIndex:0];
        [target.layer setValue:refraction forKey:@"lgRefractionLayer"];
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    refraction.frame = target.bounds;
    refraction.cornerRadius = radius;
    refraction.colors = @[
        (id)[UIColor colorWithWhite:1.0  alpha:MIN(0.55, intensity * 1.15)].CGColor,
        (id)[UIColor colorWithWhite:1.0  alpha:MIN(0.18, intensity * 0.35)].CGColor,
        (id)[UIColor colorWithWhite:0.85 alpha:MIN(0.25, intensity * 0.45)].CGColor
    ];

    CAShapeLayer *rim = (CAShapeLayer *)[target.layer valueForKey:@"lgRimLayer"];
    if (!rim) {
        rim = [CAShapeLayer layer];
        rim.fillColor = [UIColor clearColor].CGColor;
        rim.lineWidth = 1.0;
        [target.layer addSublayer:rim];
        [target.layer setValue:rim forKey:@"lgRimLayer"];
    }
    rim.frame = target.bounds;
    rim.strokeColor = [UIColor colorWithWhite:1.0 alpha:MIN(0.85, intensity + 0.30)].CGColor;
    rim.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(target.bounds, 0.5, 0.5)
                                          cornerRadius:radius].CGPath;
    [CATransaction commit];
}

static void removeLiquidGlassFromView(UIView *target) {
    if (!target) return;
    CALayer *refraction = [target.layer valueForKey:@"lgRefractionLayer"];
    if (refraction) {
        [refraction removeFromSuperlayer];
        [target.layer setValue:nil forKey:@"lgRefractionLayer"];
    }
    CALayer *rim = [target.layer valueForKey:@"lgRimLayer"];
    if (rim) {
        [rim removeFromSuperlayer];
        [target.layer setValue:nil forKey:@"lgRimLayer"];
    }
}

// ---------------------------------------------------------------
// Cam saat (kilit ekranı)
// ---------------------------------------------------------------
@interface LGGlassClockView : UIView
@property (nonatomic, strong) UILabel *fillLabel;   // gradyan dolgulu yazı
@property (nonatomic, strong) UILabel *rimLabel;    // parlak kenar çizgisi
@property (nonatomic, strong) UIImage *cachedPattern;
@property (nonatomic, assign) CGSize   cachedSize;
@property (nonatomic, assign) CGFloat  cachedIntensity;
- (void)syncWithLabel:(UILabel *)label dateView:(UIView *)dateView intensity:(CGFloat)intensity;
@end

@implementation LGGlassClockView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = NO;
        self.backgroundColor = [UIColor clearColor];

        _fillLabel = [[UILabel alloc] init];
        _fillLabel.backgroundColor = [UIColor clearColor];
        _fillLabel.adjustsFontSizeToFitWidth = NO;

        _rimLabel = [[UILabel alloc] init];
        _rimLabel.backgroundColor = [UIColor clearColor];
        _rimLabel.adjustsFontSizeToFitWidth = NO;

        [self addSubview:_fillLabel];
        [self addSubview:_rimLabel];

        // Cam yazının altına yumuşak gölge
        self.layer.shadowColor = [UIColor blackColor].CGColor;
        self.layer.shadowOpacity = 0.28;
        self.layer.shadowRadius = 10.0;
        self.layer.shadowOffset = CGSizeMake(0, 4);
    }
    return self;
}

// Dikey cam gradyanı: üstte parlak, ortada saydam, altta hafif yansıma
- (UIImage *)patternForSize:(CGSize)size intensity:(CGFloat)i {
    if (self.cachedPattern &&
        CGSizeEqualToSize(self.cachedSize, size) &&
        fabs(self.cachedIntensity - i) < 0.001) {
        return self.cachedPattern;
    }
    if (size.width < 1 || size.height < 1) return nil;

    UIGraphicsBeginImageContextWithOptions(size, NO, 0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();

    CGFloat top = MIN(0.95, 0.55 + i);
    CGFloat mid = MIN(0.55, 0.15 + i * 0.6);
    CGFloat bot = MIN(0.75, 0.30 + i);
    CGFloat comps[] = {
        1.00, 1.00, 1.00, top,
        0.92, 0.96, 1.00, mid,
        1.00, 1.00, 1.00, bot
    };
    CGFloat locs[] = {0.0, 0.5, 1.0};

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 3);
    CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0), CGPointMake(0, size.height), 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();

    self.cachedPattern = img;
    self.cachedSize = size;
    self.cachedIntensity = i;
    return img;
}

- (void)syncWithLabel:(UILabel *)label dateView:(UIView *)dateView intensity:(CGFloat)i {
    NSString *text = label.text.length ? label.text : label.attributedText.string;
    UIFont *font = label.font;
    if (!text.length || !font || !label.superview) return;

    CGRect r = [label.superview convertRect:label.frame toView:dateView];
    if (!CGRectEqualToRect(self.frame, r)) self.frame = r;

    CGRect b = self.bounds;
    self.fillLabel.frame = b;
    self.rimLabel.frame = b;

    self.fillLabel.font = font;
    self.fillLabel.textAlignment = label.textAlignment;
    self.fillLabel.text = text;
    UIImage *pattern = [self patternForSize:b.size intensity:i];
    if (pattern) self.fillLabel.textColor = [UIColor colorWithPatternImage:pattern];

    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.alignment = label.textAlignment;
    NSDictionary *attrs = @{
        NSFontAttributeName: font,
        NSParagraphStyleAttributeName: ps,
        NSForegroundColorAttributeName: [UIColor clearColor],
        NSStrokeColorAttributeName: [UIColor colorWithWhite:1.0 alpha:MIN(0.9, i + 0.40)],
        NSStrokeWidthAttributeName: @(1.1) // pozitif değer: sadece kenar çizgisi
    };
    self.rimLabel.attributedText = [[NSAttributedString alloc] initWithString:text attributes:attrs];
}

@end

static const void *kLGOverlayKey = &kLGOverlayKey;
static const void *kLGTimerKey   = &kLGTimerKey;

static BOOL LGTextLooksLikeClock(NSString *t) {
    static NSRegularExpression *re;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        re = [NSRegularExpression regularExpressionWithPattern:
              @"^\\s*\\d{1,2}\\s*[:.\\u2236]\\s*\\d{2}(\\s*[AaPp][Mm])?\\s*$"
                                                       options:0 error:nil];
    });
    if (!t.length) return NO;
    return [re numberOfMatchesInString:t options:0 range:NSMakeRange(0, t.length)] > 0;
}

// Tarih görünümü içinde saat yazan büyük UILabel'ı bul (Retica'nın stilledi label)
static UILabel *LGFindClockLabel(UIView *v, UIView *skip) {
    if (!v || v == skip) return nil;
    if ([v isKindOfClass:[UILabel class]]) {
        UILabel *l = (UILabel *)v;
        NSString *t = l.text.length ? l.text : l.attributedText.string;
        if (LGTextLooksLikeClock(t) && l.font.pointSize >= 30.0) return l;
    }
    for (UIView *s in [v.subviews copy]) {
        UILabel *r = LGFindClockLabel(s, skip);
        if (r) return r;
    }
    return nil;
}

static void LGUpdateClock(UIView *dv) {
    if (!dv) return;
    LGGlassClockView *ov = objc_getAssociatedObject(dv, kLGOverlayKey);
    UILabel *label = LGFindClockLabel(dv, ov);

    if (!(lgEnabled && lgClockEnabled)) {
        if (ov) {
            [ov removeFromSuperview];
            objc_setAssociatedObject(dv, kLGOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (label) label.alpha = 1.0;
        return;
    }
    if (!label) return;

    if (!ov) {
        ov = [[LGGlassClockView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(dv, kLGOverlayKey, ov, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (ov.superview != dv) [dv addSubview:ov];

    [ov syncWithLabel:label dateView:dv intensity:lgGlassIntensity * 0.65 + 0.10];
    [dv bringSubviewToFront:ov];

    // Orijinal saati gizle (Retica'nın düzenini bozmadan sadece şeffaf yap)
    label.alpha = 0.0;
}

// Saat dakikada bir değişir; Retica yazı tipini sonradan da değiştirebilir.
static void LGManageTimer(UIView *dv) {
    NSTimer *t = objc_getAssociatedObject(dv, kLGTimerKey);
    if (dv.window) {
        if (!t) {
            __weak UIView *wdv = dv;
            t = [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer *tm) {
                UIView *s = wdv;
                if (!s || !s.window) { [tm invalidate]; return; }
                LGUpdateClock(s);
            }];
            objc_setAssociatedObject(dv, kLGTimerKey, t, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else if (t) {
        [t invalidate];
        objc_setAssociatedObject(dv, kLGTimerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// ---------------------------------------------------------------
// Hook'lar
// ---------------------------------------------------------------
@interface SBDockView : UIView
@property (nonatomic, strong, readonly) UIView *backgroundView;
@end

@interface WGWidgetPlatterView : UIView
@end

@interface SBFLockScreenDateView : UIView
@end

%hook SBDockView
- (void)layoutSubviews {
    %orig;
    UIView *bg = [self respondsToSelector:@selector(backgroundView)] ? [self backgroundView] : self;
    LGRegister(self);
    if (lgEnabled && lgDockEnabled) {
        applyLiquidGlassToView(bg, 24.0, lgGlassIntensity);
    } else {
        removeLiquidGlassFromView(bg);
    }
}
%end

%hook WGWidgetPlatterView
- (void)layoutSubviews {
    %orig;
    LGRegister(self);
    if (lgEnabled && lgWidgetsEnabled) {
        applyLiquidGlassToView(self, 18.0, lgGlassIntensity);
    } else {
        removeLiquidGlassFromView(self);
    }
}
%end

%hook SBFLockScreenDateView
- (void)layoutSubviews {
    %orig;
    LGRegister(self);
    LGUpdateClock(self);
}
- (void)didMoveToWindow {
    %orig;
    LGManageTimer(self);
}
%end

%ctor {
    lgViews = [NSHashTable weakObjectsHashTable];
    LGLoadPrefs();
    CFNotificationCenterAddObserver(
        CFNotificationCenterGetDarwinNotifyCenter(),
        NULL,
        LGPrefsChanged,
        (__bridge CFStringRef)kLGNotifyName,
        NULL,
        CFNotificationSuspensionBehaviorCoalesce
    );
}
