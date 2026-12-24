// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import "NECallLayoutContext.h"
#import <objc/runtime.h>

@interface NECallLayoutContext ()
@property(nonatomic, weak) UIView *view;
@property(nonatomic, weak) UIWindowScene *scene;
@property(nonatomic, assign) BOOL hasHinge;
@property(nonatomic, assign) BOOL hasKnownHingeStatus;
@property(nonatomic, assign) BOOL isUnfolded;
#if DEBUG
@property(nonatomic, copy) NSString *lastDebugGeometry;
#endif
@end

static UIWindow *NECallOwningWindowForView(UIView *view) {
  return [view isKindOfClass:UIWindow.class] ? (UIWindow *)view : view.window;
}

@implementation NECallLayoutContext

+ (NECallLayoutEnvironment)environmentForView:(UIView *)view {
  if (!view) return (NECallLayoutEnvironment){CGRectZero, 0, 0, 0, 0, NO, 0};
  UIWindow *owningWindow = NECallOwningWindowForView(view);
  NECallLayoutContext *context = objc_getAssociatedObject(view, @selector(environmentForView:));
  if (!context) {
    context = [[self alloc] init];
    context.view = view;
    context.scene = owningWindow.windowScene;
    if (owningWindow.windowScene) {
      NSNumber *sceneHinge = objc_getAssociatedObject(owningWindow.windowScene, @selector(environmentForView:));
      context.hasHinge = sceneHinge.boolValue;
      NSNumber *sceneUnfolded = objc_getAssociatedObject(owningWindow.windowScene, @selector(isDuoUnfoldedForView:));
      if (sceneUnfolded != nil) {
        context.hasKnownHingeStatus = YES;
        context.isUnfolded = sceneUnfolded.boolValue;
      }
    }
    objc_setAssociatedObject(view, @selector(environmentForView:), context, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
#if __has_include(<UIKit/UIHingeInteraction.h>)
    if (@available(iOS 27.1, *)) {
      __weak NECallLayoutContext *weakContext = context;
      UIHingeInteraction *interaction = [[UIHingeInteraction alloc]
          initWithUpdateHandler:^(__unused UIHingeInteraction *interaction, UIHingeInteractionUpdate *update) {
            NECallLayoutContext *current = weakContext;
            if (!current) return;
            BOOL hasHinge = update.hinge != nil;
            BOOL knownStatus = hasHinge && update.hinge.status != UIHingeStatusUnknown;
            BOOL isUnfolded = knownStatus &&
                (update.hinge.status == UIHingeStatusPartiallyOpen ||
                 update.hinge.status == UIHingeStatusFullyOpen);
            UIWindowScene *scene = NECallOwningWindowForView(current.view).windowScene;
            current.scene = scene;
            current.hasHinge = hasHinge;
            current.hasKnownHingeStatus = knownStatus;
            current.isUnfolded = isUnfolded;
            if (scene) {
              objc_setAssociatedObject(scene, @selector(environmentForView:), @(hasHinge),
                                       OBJC_ASSOCIATION_RETAIN_NONATOMIC);
              objc_setAssociatedObject(scene, @selector(isDuoUnfoldedForView:),
                                       knownStatus ? @(isUnfolded) : nil,
                                       OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [current.view setNeedsLayout];
            [current.view.superview setNeedsLayout];
          }];
      [view addInteraction:interaction];
    }
#endif
  }
  if (context.scene != owningWindow.windowScene) {
    context.scene = owningWindow.windowScene;
    NSNumber *sceneHinge = owningWindow.windowScene
        ? objc_getAssociatedObject(owningWindow.windowScene, @selector(environmentForView:))
        : nil;
    context.hasHinge = sceneHinge.boolValue;
    NSNumber *sceneUnfolded = owningWindow.windowScene
        ? objc_getAssociatedObject(owningWindow.windowScene, @selector(isDuoUnfoldedForView:))
        : nil;
    context.hasKnownHingeStatus = sceneUnfolded != nil;
    context.isUnfolded = sceneUnfolded.boolValue;
  }
  BOOL hasDivision = NO;
#if __has_include(<UIKit/UIViewReservedRegion.h>)
  if (@available(iOS 27.1, *)) {
    hasDivision = [view reservedRegionsOfKind:[UIViewReservedRegionKind divisionRegionKind]
                                     options:UIViewReservedRegionQueryOptionsIncludeInactive].count > 0;
  }
#endif
  UIEdgeInsets safe = view.safeAreaInsets;
  BOOL usesSideControls = owningWindow != nil && (context.hasHinge || hasDivision);
  CGFloat systemCenter = usesSideControls ? [self systemControlCenterForView:view] : 0;
#if DEBUG
  if (usesSideControls) {
    NSMutableArray<NSString *> *occlusions = [NSMutableArray array];
#if __has_include(<UIKit/UIViewReservedRegion.h>)
    if (@available(iOS 27.1, *)) {
      for (UIViewReservedRegion *region in [view reservedRegionsOfKind:[UIViewReservedRegionKind occlusionRegionKind]
                                                             options:UIViewReservedRegionQueryOptionsNone]) {
        [occlusions addObject:[NSString stringWithFormat:@"{frame=%@ margins=%@ content=%@ active=%d}",
            NSStringFromCGRect(region.frame), NSStringFromUIEdgeInsets(region.margins),
            NSStringFromCGRect(UIEdgeInsetsInsetRect(region.frame, region.margins)), region.active]];
      }
    }
#endif
    NSString *geometry = [NSString stringWithFormat:@"bounds=%@ safe=%@ status=%@ systemCenterX=%.2f occlusions=%@",
        NSStringFromCGRect(view.bounds),NSStringFromUIEdgeInsets(safe),
        NSStringFromCGRect(owningWindow.windowScene.statusBarManager.statusBarFrame),systemCenter, occlusions];
    if (![context.lastDebugGeometry isEqualToString:geometry]) {
      context.lastDebugGeometry = geometry;
      NSLog(@"[NECallLayout] %@",geometry);
    }
  }
#endif
  return (NECallLayoutEnvironment){view.bounds, safe.top, safe.left, safe.bottom, safe.right,
                                   usesSideControls, systemCenter};
}

+ (BOOL)isDuoUnfoldedForView:(UIView *)view {
  if (!view) return NO;
  [self environmentForView:view];
  UIWindow *owningWindow = NECallOwningWindowForView(view);
  if (!owningWindow) return NO;
  NECallLayoutContext *context = objc_getAssociatedObject(view, @selector(environmentForView:));
  if (context.hasKnownHingeStatus) {
    return context.isUnfolded;
  }
  NSNumber *sceneUnfolded = owningWindow.windowScene
      ? objc_getAssociatedObject(owningWindow.windowScene, @selector(isDuoUnfoldedForView:))
      : nil;
  if (sceneUnfolded != nil) {
    return sceneUnfolded.boolValue;
  }
#if __has_include(<UIKit/UIViewReservedRegion.h>)
  if (@available(iOS 27.1, *)) {
    return [view reservedRegionsOfKind:[UIViewReservedRegionKind divisionRegionKind]
                               options:UIViewReservedRegionQueryOptionsIncludeInactive].count > 0;
  }
#endif
  return NO;
}

+ (CGFloat)systemControlCenterForView:(UIView *)view {
  UIWindow *window = NECallOwningWindowForView(view);
  if (!window) return 0;
  CGRect statusFrame = window.windowScene.statusBarManager.statusBarFrame;
  CGRect inWindow = window.windowScene ? [window convertRect:statusFrame fromCoordinateSpace:window.windowScene.coordinateSpace] : CGRectZero;
  CGRect status = (view == window) ? inWindow : [view convertRect:inWindow fromView:window];
  // Occlusion frames include system avoidance space, not the visible capsule's bounds.
  // Use only an actual vertical status-bar frame; otherwise the layout owns its column metrics.
  if (CGRectGetHeight(status) > CGRectGetWidth(status) && CGRectGetWidth(status) > 0 &&
      CGRectGetWidth(status) < view.bounds.size.width / 2 && CGRectGetMidX(status) > CGRectGetMidX(view.bounds)) return CGRectGetMidX(status);
  return 0;
}

+ (UIWindow *)hostWindowForView:(UIView *)view {
  UIWindow *sourceWindow = NECallOwningWindowForView(view) ?: UIApplication.sharedApplication.keyWindow;
  UIWindowScene *preferredScene = sourceWindow.windowScene;
  BOOL (^usable)(UIWindow *) = ^BOOL(UIWindow *window) {
    return window && !window.hidden && window.alpha > 0 && window.rootViewController &&
        window.windowLevel == UIWindowLevelNormal && [self isSceneSizedWindow:window];
  };
  if (usable(sourceWindow)) return sourceWindow;
  UIWindow *candidate = nil;
  NSArray<UIWindow *> *windows = preferredScene ? preferredScene.windows : UIApplication.sharedApplication.windows;
  for (UIWindow *window in windows) {
    if (!usable(window)) continue;
    if (window.isKeyWindow) return window;
    if (!candidate) candidate = window;
  }
  if (preferredScene || candidate) return candidate;
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
    if (![scene isKindOfClass:UIWindowScene.class] ||
        (scene.activationState != UISceneActivationStateForegroundActive && scene.activationState != UISceneActivationStateForegroundInactive)) continue;
    for (UIWindow *window in ((UIWindowScene *)scene).windows) {
      if (!usable(window)) continue;
      if (window.isKeyWindow) return window;
      if (!candidate) candidate = window;
    }
  }
  return candidate;
}

+ (nullable UIWindowScene *)preferredWindowSceneForWindow:(nullable UIWindow *)window
                                          allowBackground:(BOOL)allowBackground {
  if (window.windowScene) return window.windowScene;
  UIWindowScene *inactiveScene = nil;
  UIWindowScene *backgroundScene = nil;
  for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
    if (![scene isKindOfClass:UIWindowScene.class]) continue;
    UIWindowScene *windowScene = (UIWindowScene *)scene;
    if (windowScene.session &&
        ![windowScene.session.role isEqualToString:UIWindowSceneSessionRoleApplication]) continue;
    if (windowScene.activationState == UISceneActivationStateForegroundActive) return windowScene;
    if (windowScene.activationState == UISceneActivationStateForegroundInactive && !inactiveScene) {
      inactiveScene = windowScene;
    } else if (allowBackground &&
               windowScene.activationState == UISceneActivationStateBackground &&
               !backgroundScene) {
      backgroundScene = windowScene;
    }
  }
  return inactiveScene ?: backgroundScene;
}

+ (CGRect)sceneBoundsForWindow:(UIWindow *)window {
  return window.windowScene ? window.windowScene.coordinateSpace.bounds : window.screen.coordinateSpace.bounds;
}

+ (BOOL)isSceneSizedWindow:(UIWindow *)window {
  if (!window || CGRectIsEmpty(window.bounds)) return NO;
  CGRect scene = [self sceneBoundsForWindow:window];
  return CGRectGetWidth(window.bounds) >= CGRectGetWidth(scene) * 0.8 &&
         CGRectGetHeight(window.bounds) >= CGRectGetHeight(scene) * 0.8;
}

+ (CGRect)interactiveFrame:(CGRect)frame forView:(UIView *)view {
  return [self interactiveFrame:frame forView:view availableFrame:CGRectNull];
}

+ (CGRect)interactiveFrame:(CGRect)frame forView:(UIView *)view availableFrame:(CGRect)availableFrame {
#if __has_include(<UIKit/UIViewReservedRegion.h>)
  if (@available(iOS 27.1, *)) {
    NSMutableData *frames = [NSMutableData data];
    for (UIViewReservedRegionKind *kind in @[[UIViewReservedRegionKind occlusionRegionKind],
                                             [UIViewReservedRegionKind divisionRegionKind]]) {
      for (UIViewReservedRegion *region in [view reservedRegionsOfKind:kind options:UIViewReservedRegionQueryOptionsNone]) {
        if (!region.active) continue;
        CGRect reserved = region.frame;
        [frames appendBytes:&reserved length:sizeof(CGRect)];
      }
    }
    CGRect available = CGRectIsNull(availableFrame) ? NECallOverlayFrame([self environmentForView:view]) : availableFrame;
    if (frames.length > 0) return NECallFrameAvoidingRegions(frame, available,
                                                           frames.bytes, frames.length / sizeof(CGRect));
  }
#endif
  return CGRectIsNull(availableFrame) ? frame : NECallClampFloatingFrame(frame, availableFrame);
}

+ (CGRect)videoDivisionForView:(UIView *)view {
#if __has_include(<UIKit/UIViewReservedRegion.h>)
  if (@available(iOS 27.1, *)) {
    for (UIViewReservedRegion *region in [view reservedRegionsOfKind:[UIViewReservedRegionKind divisionRegionKind]
                                                           options:UIViewReservedRegionQueryOptionsNone]) {
      CGRect frame = CGRectIntersection(region.frame, view.bounds);
      if (region.active && !CGRectIsEmpty(frame) && frame.size.height > view.bounds.size.height / 2 &&
          frame.size.height > frame.size.width && CGRectGetMinX(frame) > CGRectGetMinX(view.bounds) &&
          CGRectGetMaxX(frame) < CGRectGetMaxX(view.bounds)) return frame;
    }
  }
#endif
  return CGRectNull;
}

+ (CGRect)groupVideoContentFrameForView:(UIView *)view {
  // 群呼网格在半折叠激活 division 时保持整屏布局，不把成员网格压进单侧半屏；
  // 真正合上切到外屏时由 view.bounds 变化自然切到窄屏模板。
  return view.bounds;
}

@end

@interface NECallGeometryObserver ()
@property(nonatomic, assign) BOOL pendingNotify;
@end

@implementation NECallGeometryObserver
- (instancetype)initWithHostView:(UIView *)hostView {
  if ((self = [super initWithFrame:hostView.bounds])) {
    self.userInteractionEnabled = NO;
    self.backgroundColor = UIColor.clearColor;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [hostView addSubview:self];
    [NECallLayoutContext environmentForView:self];
  }
  return self;
}
- (void)layoutSubviews {
  [super layoutSubviews];
  [self scheduleGeometryDidChange];
}
- (void)safeAreaInsetsDidChange {
  [super safeAreaInsetsDidChange];
  [self scheduleGeometryDidChange];
}
- (void)scheduleGeometryDidChange {
  if (!self.geometryDidChange || self.pendingNotify) return;
  self.pendingNotify = YES;
  __weak typeof(self) weakSelf = self;
  dispatch_async(dispatch_get_main_queue(), ^{
    NECallGeometryObserver *observer = weakSelf;
    if (!observer) return;
    observer.pendingNotify = NO;
    if (!observer.superview || !observer.geometryDidChange) return;
    observer.geometryDidChange();
  });
}
@end

@interface NECallViewPlacement ()
@property(nonatomic, weak) UIView *view;
@property(nonatomic, weak) UIView *originalSuperview;
@property(nonatomic, strong) NSArray<NSLayoutConstraint *> *originalConstraints;
@property(nonatomic, assign) BOOL originalTranslatesAutoresizingMask;
@property(nonatomic, assign) CGRect originalFrame;
@property(nonatomic, assign) BOOL applied;
@end

@implementation NECallViewPlacement
- (instancetype)initWithView:(UIView *)view {
  if ((self = [super init])) _view = view;
  return self;
}
- (void)applyFrame:(CGRect)frame {
  UIView *view = self.view;
  if (!view || CGRectIsEmpty(frame) || [view.superview isKindOfClass:UIStackView.class]) return;
  if (!self.applied) {
    NSMutableArray *constraints = [NSMutableArray array];
    for (NSLayoutConstraint *constraint in view.constraints) {
      if (constraint.active && constraint.firstItem == view && constraint.secondItem == nil) [constraints addObject:constraint];
    }
    for (NSLayoutConstraint *constraint in view.superview.constraints) {
      if (constraint.active && (constraint.firstItem == view || constraint.secondItem == view)) [constraints addObject:constraint];
    }
    self.originalSuperview = view.superview;
    self.originalConstraints = constraints;
    self.originalFrame = view.frame;
    self.originalTranslatesAutoresizingMask = view.translatesAutoresizingMaskIntoConstraints;
    [NSLayoutConstraint deactivateConstraints:constraints];
    view.translatesAutoresizingMaskIntoConstraints = YES;
    self.applied = YES;
  }
  if (!CGRectEqualToRect(view.frame, frame)) view.frame = frame;
}
- (void)restore {
  if (!self.applied || !self.view) return;
  self.view.translatesAutoresizingMaskIntoConstraints = self.originalTranslatesAutoresizingMask;
  self.view.frame = self.originalFrame;
  if (self.view.superview == self.originalSuperview) {
    [NSLayoutConstraint activateConstraints:self.originalConstraints];
  }
  self.originalSuperview = nil;
  self.originalConstraints = nil;
  self.applied = NO;
}
@end
