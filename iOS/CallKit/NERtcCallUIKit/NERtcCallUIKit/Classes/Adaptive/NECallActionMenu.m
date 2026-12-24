// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import "NECallActionMenu.h"
#import <objc/runtime.h>

@implementation NECallActionMenuItem
- (instancetype)initWithButton:(UIButton *)button title:(NSString *)title {
  if ((self = [super init])) { _button = button; _title = [title copy]; }
  return self;
}
@end

@interface NECallActionMenu ()
@property(nonatomic, weak) UIButton *anchorButton;
@property(nonatomic, strong) NSBundle *bundle;
@property(nonatomic, weak) UIViewController *floatingPresenter;
@property(nonatomic, strong) UIView *floatingPanel;
@property(nonatomic, strong) CAShapeLayer *floatingPointerLayer;
@property(nonatomic, strong) NSArray<UIButton *> *floatingButtons;
@property(nonatomic, strong) UIControl *floatingDismissControl;
@property(nonatomic, strong) NSMapTable<UIButton *, NECallActionMenuItem *> *floatingItems;
@end

@implementation NECallActionMenu
- (void)activateItem:(NECallActionMenuItem *)item fromPresenter:(UIViewController *)presenter {
  __weak UIButton *source = item.button;
  void (^activate)(void) = ^{
    UIButton *button = source;
    if (button.enabled) [button sendActionsForControlEvents:UIControlEventTouchUpInside];
  };
  if ([presenter.presentedViewController isKindOfClass:UIAlertController.class]) {
    [presenter dismissViewControllerAnimated:YES completion:activate];
  } else {
    id<UIViewControllerTransitionCoordinator> transition = presenter.transitionCoordinator;
    BOOL scheduled = [transition animateAlongsideTransition:nil completion:^(__unused id<UIViewControllerTransitionCoordinatorContext> context) { activate(); }];
    if (!scheduled) activate();
  }
}

- (void)setFloatingPresentation:(BOOL)floatingPresentation {
  _floatingPresentation = floatingPresentation;
  if (!floatingPresentation) [self dismissFloatingMenu];
}

- (void)dismissFloatingMenu {
  [self.floatingDismissControl removeFromSuperview];
  [self.floatingPanel removeFromSuperview];
  self.floatingDismissControl = nil;
  self.floatingPanel = nil;
  self.floatingPointerLayer = nil;
  self.floatingButtons = nil;
  self.floatingPresenter = nil;
  self.floatingItems = nil;
}

- (void)floatingItemPressed:(UIButton *)button {
  NECallActionMenuItem *item = [self.floatingItems objectForKey:button];
  UIViewController *presenter = self.floatingPresenter;
  [self dismissFloatingMenu];
  if (item && presenter) [self activateItem:item fromPresenter:presenter];
}

- (void)updateFloatingMenuLayout {
  if (!self.floatingPanel || !self.floatingPresenter) return;
  UIView *host = self.floatingPresenter.view;
  CGRect container = self.floatingContainerView
      ? [self.floatingContainerView convertRect:self.floatingContainerView.bounds toView:host]
      : [self.anchorButton convertRect:self.anchorButton.bounds toView:host];
  CGRect anchor = [self.anchorButton convertRect:self.anchorButton.bounds toView:host];
  UIEdgeInsets safe = host.safeAreaInsets;
  BOOL horizontalBar = container.size.width > container.size.height;
  CGFloat buttonSize = 64;
  NSUInteger itemCount = self.floatingButtons.count;
  CGFloat panelWidth = horizontalBar
      ? (itemCount > 0 ? itemCount * buttonSize + (itemCount - 1) * 8 + 16 : self.floatingPanel.bounds.size.width)
      : 76;
  CGFloat panelHeight = horizontalBar
      ? 76
      : (itemCount > 0 ? itemCount * buttonSize + (itemCount - 1) * 8 + 16 : self.floatingPanel.bounds.size.height);
  [self.floatingButtons enumerateObjectsUsingBlock:^(UIButton *button, NSUInteger index, __unused BOOL *stop) {
    button.frame = horizontalBar
        ? CGRectMake(8 + index * (buttonSize + 8), 6, buttonSize, buttonSize)
        : CGRectMake(6, 8 + index * (buttonSize + 8), buttonSize, buttonSize);
  }];
  CGFloat x = 0;
  CGFloat y = 0;
  UIBezierPath *path = [UIBezierPath bezierPath];
  if (horizontalBar) {
    // 底部横胶囊：浮层位于胶囊正上方，横向锚定“更多”按钮中心，箭头朝下指向按钮。
    x = CGRectGetMidX(anchor) - panelWidth / 2;
    x = MAX(8, MIN(x, host.bounds.size.width - panelWidth - 8));
    y = CGRectGetMinY(container) - panelHeight - 12;
    y = MAX(safe.top + 8, y);
    CGFloat arrowX = MAX(14, MIN(panelWidth - 14, CGRectGetMidX(anchor) - x));
    [path moveToPoint:CGPointMake(arrowX - 10, panelHeight - 1)];
    [path addLineToPoint:CGPointMake(arrowX, panelHeight + 8)];
    [path addLineToPoint:CGPointMake(arrowX + 10, panelHeight - 1)];
    [path closePath];
  } else {
    // 右侧竖胶囊：横向避开整条胶囊，纵向锚定真实“更多”按钮中心，箭头朝右指向按钮。
    x = CGRectGetMinX(container) - panelWidth - 12;
    y = CGRectGetMidY(anchor) - panelHeight / 2;
    x = MAX(8, x);
    y = MAX(safe.top + 8, MIN(y, host.bounds.size.height - safe.bottom - panelHeight - 8));
    CGFloat arrowY = MAX(14, MIN(panelHeight - 14, CGRectGetMidY(anchor) - y));
    [path moveToPoint:CGPointMake(panelWidth - 1, arrowY - 10)];
    [path addLineToPoint:CGPointMake(panelWidth + 8, arrowY)];
    [path addLineToPoint:CGPointMake(panelWidth - 1, arrowY + 10)];
    [path closePath];
  }
  self.floatingPanel.frame = CGRectMake(x, y, panelWidth, panelHeight);
  self.floatingPointerLayer.path = path.CGPath;
  self.floatingDismissControl.frame = host.bounds;
}

- (void)showFloatingActionsFromPresenter:(UIViewController *)presenter {
  if (self.floatingPanel) {
    [self dismissFloatingMenu];
    return;
  }
  NSArray<NECallActionMenuItem *> *visibleItems = [self.items filteredArrayUsingPredicate:
      [NSPredicate predicateWithBlock:^BOOL(NECallActionMenuItem *item, __unused NSDictionary *bindings) {
        return item.button != nil && item.button.enabled;
      }]];
  if (visibleItems.count == 0) return;

  UIView *host = presenter.view;
  CGRect container = self.floatingContainerView
      ? [self.floatingContainerView convertRect:self.floatingContainerView.bounds toView:host]
      : [self.anchorButton convertRect:self.anchorButton.bounds toView:host];
  BOOL horizontalBar = container.size.width > container.size.height;
  CGFloat buttonSize = 64;
  CGFloat panelWidth = horizontalBar
      ? (visibleItems.count * buttonSize + (visibleItems.count - 1) * 8 + 16)
      : 76;
  CGFloat panelHeight = horizontalBar
      ? 76
      : (visibleItems.count * buttonSize + (visibleItems.count - 1) * 8 + 16);
  self.floatingPresenter = presenter;
  self.floatingItems = [NSMapTable weakToStrongObjectsMapTable];
  self.floatingDismissControl = [UIControl new];
  self.floatingDismissControl.frame = host.bounds;
  self.floatingDismissControl.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
  [self.floatingDismissControl addTarget:self action:@selector(dismissFloatingMenu)
                        forControlEvents:UIControlEventTouchUpInside];
  [host addSubview:self.floatingDismissControl];

  self.floatingPanel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, panelWidth, panelHeight)];
  self.floatingPanel.backgroundColor = [UIColor colorWithRed:0.08 green:0.09 blue:0.12 alpha:0.98];
  self.floatingPanel.layer.cornerRadius = 8;
  self.floatingPanel.layer.masksToBounds = NO;
  [host addSubview:self.floatingPanel];
  CAShapeLayer *pointer = [CAShapeLayer layer];
  pointer.fillColor = self.floatingPanel.backgroundColor.CGColor;
  [self.floatingPanel.layer addSublayer:pointer];
  self.floatingPointerLayer = pointer;

  NSMutableArray<UIButton *> *buttons = [NSMutableArray arrayWithCapacity:visibleItems.count];
  [visibleItems enumerateObjectsUsingBlock:^(NECallActionMenuItem *item, NSUInteger index, __unused BOOL *stop) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = horizontalBar
        ? CGRectMake(8 + index * (buttonSize + 8), 6, buttonSize, buttonSize)
        : CGRectMake(6, 8 + index * (buttonSize + 8), buttonSize, buttonSize);
    UIControlState state = item.button.selected ? UIControlStateSelected : UIControlStateNormal;
    UIImage *image = [item.button imageForState:state] ?: [item.button imageForState:UIControlStateNormal];
    if (image) [button setImage:image forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.accessibilityLabel = item.title;
    [button addTarget:self action:@selector(floatingItemPressed:) forControlEvents:UIControlEventTouchUpInside];
    [self.floatingItems setObject:item forKey:button];
    [self.floatingPanel addSubview:button];
    [buttons addObject:button];
  }];
  self.floatingButtons = buttons;
  [self updateFloatingMenuLayout];
}

- (instancetype)initWithButton:(UIButton *)button bundle:(NSBundle *)bundle {
  if ((self = [super init])) {
    _anchorButton = button;
    _bundle = bundle;
    _items = @[];
    [button addTarget:self action:@selector(showActions) forControlEvents:UIControlEventTouchUpInside];
  }
  return self;
}

- (void)showActions {
  UIResponder *responder = self.anchorButton;
  while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
  UIViewController *presenter = (UIViewController *)responder;
  if (!presenter || presenter.presentedViewController || !presenter.view.window) return;
  if (self.floatingPresentation) {
    [self showFloatingActionsFromPresenter:presenter];
    return;
  }
  NSString *title = [self.bundle localizedStringForKey:@"call_more_actions" value:@"More" table:nil];
  UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:self.durationLabel.text
                                                        preferredStyle:UIAlertControllerStyleActionSheet];
  __weak typeof(self) weakSelf = self;
  __weak UIViewController *weakPresenter = presenter;
  for (NECallActionMenuItem *item in self.items) {
    if (!item.button) continue;
    UIAlertAction *action = [UIAlertAction actionWithTitle:item.title style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *action) {
          [weakSelf activateItem:item fromPresenter:weakPresenter];
        }];
    action.enabled = item.button.enabled;
    [sheet addAction:action];
  }
  [sheet addAction:[UIAlertAction actionWithTitle:[self.bundle localizedStringForKey:@"call_cancel" value:@"Cancel" table:nil]
                                          style:UIAlertActionStyleCancel handler:nil]];
  sheet.popoverPresentationController.sourceView = self.anchorButton;
  sheet.popoverPresentationController.sourceRect = self.anchorButton.bounds;
  [presenter presentViewController:sheet animated:YES completion:nil];
}
@end
