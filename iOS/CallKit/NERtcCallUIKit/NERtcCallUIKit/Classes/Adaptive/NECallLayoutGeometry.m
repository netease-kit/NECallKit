// Copyright (c) 2026 NetEase, Inc. All rights reserved.

#import "NECallLayoutGeometry.h"
#include <math.h>

static const CGFloat NECallSideControlWidth = 56;
static const CGFloat NECallSideControlTrailingMargin = 20;

CGRect NECallFloatingAvailableFrame(NECallLayoutEnvironment environment, CGFloat margin) {
  CGRect safe = NECallSafeContentFrame(environment);
  if (CGRectIsEmpty(safe) || !isfinite(margin) || margin < 0) return CGRectZero;
  if (environment.usesSideControls) return CGRectInset(safe, margin, margin);
  CGRect bounds = environment.bounds;
  return CGRectMake(CGRectGetMinX(bounds) + margin, CGRectGetMinY(bounds) + MAX(54, margin),
                    MAX(0, bounds.size.width - margin * 2), MAX(0, bounds.size.height - MAX(54, margin) - margin));
}

CGRect NECallFrameAvoidingRegions(CGRect frame, CGRect available, const CGRect *regions, NSUInteger count) {
  frame = NECallClampFloatingFrame(frame, available);
  if (CGRectIsEmpty(frame) || count == 0) return frame;
  BOOL intersects = NO;
  for (NSUInteger index = 0; index < count; index++) {
    if (CGRectIntersectsRect(frame, regions[index])) { intersects = YES; break; }
  }
  if (!intersects) return frame;
  NSMutableData *pieces = [NSMutableData dataWithBytes:&available length:sizeof(CGRect)];
  for (NSUInteger index = 0; index < count; index++) {
    NSMutableData *remaining = [NSMutableData data];
    const CGRect *rects = pieces.bytes;
    for (NSUInteger piece = 0; piece < pieces.length / sizeof(CGRect); piece++) {
      CGRect rect = rects[piece];
      CGRect cut = CGRectIntersection(rect, regions[index]);
      if (CGRectIsEmpty(cut) || CGRectIsNull(cut)) {
        [remaining appendBytes:&rect length:sizeof(CGRect)];
        continue;
      }
      CGRect candidates[] = {
        CGRectMake(rect.origin.x, rect.origin.y, rect.size.width, CGRectGetMinY(cut) - rect.origin.y),
        CGRectMake(rect.origin.x, CGRectGetMaxY(cut), rect.size.width, CGRectGetMaxY(rect) - CGRectGetMaxY(cut)),
        CGRectMake(rect.origin.x, rect.origin.y, cut.origin.x - rect.origin.x, rect.size.height),
        CGRectMake(CGRectGetMaxX(cut), rect.origin.y, CGRectGetMaxX(rect) - CGRectGetMaxX(cut), rect.size.height)
      };
      for (NSUInteger candidate = 0; candidate < 4; candidate++) {
        if (!CGRectIsEmpty(candidates[candidate])) [remaining appendBytes:&candidates[candidate] length:sizeof(CGRect)];
      }
    }
    pieces = remaining;
  }
  CGRect result = CGRectZero;
  CGFloat bestScore = CGFLOAT_MAX;
  const CGRect *rects = pieces.bytes;
  for (NSUInteger index = 0; index < pieces.length / sizeof(CGRect); index++) {
    CGRect candidate = NECallClampFloatingFrame(frame, rects[index]);
    CGFloat lostArea = frame.size.width * frame.size.height - candidate.size.width * candidate.size.height;
    CGFloat score = lostArea * 10000 + hypot(candidate.origin.x - frame.origin.x, candidate.origin.y - frame.origin.y);
    if (score < bestScore) { result = candidate; bestScore = score; }
  }
  return result;
}

static BOOL NECallFrameIsUsable(CGRect frame) {
  return isfinite(frame.origin.x) && isfinite(frame.origin.y) &&
         isfinite(frame.size.width) && isfinite(frame.size.height) &&
         frame.size.width > 0 && frame.size.height > 0;
}

typedef struct {
  NSUInteger count;
  BOOL wide;
  BOOL enlarged;
  CGRect rect;
  NSUInteger columns, rows, largeColumn, largeRow, columnSpan, rowSpan;
} NECallGroupTemplate;

static NECallGroupTemplate NECallGroupTemplateForCount(NSUInteger count, BOOL wide, BOOL enlarged) {
  // Reference outer regions; individual frames are calculated from one four-unit grid.
  static const NECallGroupTemplate templates[] = {
    {3,YES,NO,{{159,20},{633,631}},2,2,0,0,0,0},
    {4,YES,NO,{{159,20},{633,631}},2,2,0,0,0,0},
    {5,YES,NO,{{20,32},{911,605}},3,2,0,0,0,0},
    {9,YES,NO,{{162,20},{628,628.667}},3,3,0,0,0,0},
    {10,YES,NO,{{54,18},{843,631.25}},4,3,0,0,0,0},
    {3,YES,YES,{{20,33},{906.5,603}},3,2,1,0,2,2},
    {4,YES,YES,{{50,20},{843,635}},4,3,1,0,3,3},
    {5,YES,YES,{{161,20},{630,629}},3,3,1,0,2,2},
    {6,YES,YES,{{161,20},{630,629}},3,3,1,0,2,2},
    {7,YES,YES,{{63,20},{826,629}},4,3,2,0,2,2},
    {8,YES,YES,{{63,20},{826,629}},4,3,2,0,2,2},
    {9,YES,YES,{{63,20},{826,629}},4,3,2,0,2,2},
    {10,YES,YES,{{19,65},{913.534,546.733}},5,3,3,0,2,2},
    {3,NO,NO,{{20,113},{426,425}},2,2,0,0,0,0},
    {4,NO,NO,{{20,113},{426,425}},2,2,0,0,0,0},
    {5,NO,NO,{{20,23},{426,632}},2,3,0,0,0,0},
    {9,NO,NO,{{20,123},{426,430.667}},3,3,0,0,0,0},
    {10,NO,NO,{{20,48},{426,578.083}},3,4,0,0,0,0},
    {3,NO,YES,{{20,43},{426,575}},3,4,0,0,3,3},
    {4,NO,YES,{{20,43},{426,575}},3,4,0,0,3,3},
    {5,NO,YES,{{20,126},{426,426}},3,3,1,0,2,2},
    {6,NO,YES,{{20,126},{426,426}},3,3,1,0,2,2},
    {7,NO,YES,{{20,48},{426,578.833}},3,4,1,0,2,2},
    {8,NO,YES,{{20,48},{426,578.833}},3,4,1,0,2,2},
    {9,NO,YES,{{20,48},{426,578.833}},3,4,1,0,2,2},
    {10,NO,YES,{{37,20},{393,641.933}},3,5,1,0,2,2}
  };
  for (NSUInteger index = 0; index < sizeof(templates)/sizeof(templates[0]); index++) {
    NECallGroupTemplate candidate = templates[index];
    if (candidate.count == count && candidate.wide == wide && candidate.enlarged == enlarged) return candidate;
  }
  CGSize reference = wide ? CGSizeMake(951,669) : CGSizeMake(466,678);
  NSUInteger columns = count == 1 ? 1 : (count <= 4 ? 2 : 3);
  NSUInteger rows = (count + columns - 1) / columns;
  NSUInteger span = enlarged ? 2 : 0;
  if (enlarged) {
    columns = wide ? 3 : 2;
    rows = MAX(span, (count + span*span - 1 + columns - 1) / columns);
  }
  if (count > 10) {
    CGFloat bestSide = 0;
    for (NSUInteger candidate = MAX((NSUInteger)1,span); candidate <= count; candidate++) {
      NSUInteger candidateRows = MAX(span,(count + (enlarged ? span*span-1 : 0) + candidate-1)/candidate);
      CGFloat side = MIN((reference.width-40-(candidate-1)*4)/candidate,
                         (reference.height-40-(candidateRows-1)*4)/candidateRows);
      if (side > bestSide) { bestSide = side; columns = candidate; rows = candidateRows; }
    }
  }
  CGFloat side = MAX(0,MIN((reference.width-40-(columns-1)*4)/columns,
                          (reference.height-40-(rows-1)*4)/rows));
  CGSize size = CGSizeMake(columns*side+(columns-1)*4,rows*side+(rows-1)*4);
  return (NECallGroupTemplate){count,wide,enlarged,
      {{(reference.width-size.width)/2,(reference.height-size.height)/2},{size.width,size.height}},
      columns,rows,enlarged ? columns-span : 0,0,span,span};
}

static CGRect NECallGroupGridFrame(NECallGroupTemplate grid, NSUInteger column, NSUInteger row,
                                   NSUInteger columnSpan, NSUInteger rowSpan, CGPoint origin,
                                   CGFloat scale, CGFloat displayScale) {
  CGFloat width = (grid.rect.size.width-(grid.columns-1)*4)/grid.columns;
  CGFloat height = (grid.rect.size.height-(grid.rows-1)*4)/grid.rows;
  CGFloat x = origin.x + (grid.rect.origin.x+column*(width+4))*scale;
  CGFloat y = origin.y + (grid.rect.origin.y+row*(height+4))*scale;
  CGFloat right = x+(columnSpan*width+(columnSpan-1)*4)*scale;
  CGFloat bottom = y+(rowSpan*height+(rowSpan-1)*4)*scale;
  x = round(x*displayScale)/displayScale;
  y = round(y*displayScale)/displayScale;
  right = round(right*displayScale)/displayScale;
  bottom = round(bottom*displayScale)/displayScale;
  return CGRectMake(x,y,MAX(0,right-x),MAX(0,bottom-y));
}

NSArray<NSValue *> *NECallGroupVideoFrames(CGRect contentRect, NSUInteger itemCount,
                                         NSInteger largeViewIndex, BOOL usesWideLayout,
                                         CGFloat displayScale) {
  NSMutableArray<NSValue *> *frames = [NSMutableArray arrayWithCapacity:itemCount];
  CGRect zero = CGRectZero;
  for (NSUInteger index = 0; index < itemCount; index++) {
    [frames addObject:[NSValue value:&zero withObjCType:@encode(CGRect)]];
  }
  if (itemCount == 0 || !NECallFrameIsUsable(contentRect)) return frames;
  BOOL enlarged = itemCount > 1 && largeViewIndex >= 0 && (NSUInteger)largeViewIndex < itemCount;
  NECallGroupTemplate grid = NECallGroupTemplateForCount(itemCount,usesWideLayout,enlarged);
  CGSize reference = usesWideLayout ? CGSizeMake(951,669) : CGSizeMake(466,678);
  CGFloat scale = MIN(contentRect.size.width/reference.width,contentRect.size.height/reference.height);
  CGPoint origin = CGPointMake(CGRectGetMidX(contentRect)-reference.width*scale/2,
                                CGRectGetMidY(contentRect)-reference.height*scale/2);
  if (!isfinite(displayScale) || displayScale <= 0) displayScale = 1;
  if (enlarged) {
    CGRect large = NECallGroupGridFrame(grid,grid.largeColumn,grid.largeRow,grid.columnSpan,grid.rowSpan,
                                        origin,scale,displayScale);
    frames[largeViewIndex] = [NSValue value:&large withObjCType:@encode(CGRect)];
  }
  NSUInteger member = 0;
  for (NSUInteger slot = 0; slot < grid.columns*grid.rows && member < itemCount; slot++) {
    NSUInteger column = slot % grid.columns, row = slot / grid.columns;
    if (enlarged && column >= grid.largeColumn && column < grid.largeColumn+grid.columnSpan &&
        row >= grid.largeRow && row < grid.largeRow+grid.rowSpan) continue;
    if (enlarged && member == (NSUInteger)largeViewIndex) member++;
    if (member >= itemCount) break;
    CGRect rect = NECallGroupGridFrame(grid,column,row,1,1,origin,scale,displayScale);
    frames[member++] = [NSValue value:&rect withObjCType:@encode(CGRect)];
  }
  return frames;
}

CGRect NECallSafeContentFrame(NECallLayoutEnvironment environment) {
  CGFloat insets[] = {environment.safeAreaTop, environment.safeAreaLeft,
                      environment.safeAreaBottom, environment.safeAreaRight};
  if (!NECallFrameIsUsable(environment.bounds)) return CGRectZero;
  for (NSUInteger index = 0; index < 4; index++) {
    if (!isfinite(insets[index]) || insets[index] < 0) return CGRectZero;
  }
  CGRect frame = CGRectMake(CGRectGetMinX(environment.bounds) + environment.safeAreaLeft,
                            CGRectGetMinY(environment.bounds) + environment.safeAreaTop,
                            CGRectGetWidth(environment.bounds) - environment.safeAreaLeft - environment.safeAreaRight,
                            CGRectGetHeight(environment.bounds) - environment.safeAreaTop - environment.safeAreaBottom);
  return NECallFrameIsUsable(frame) ? frame : CGRectZero;
}

BOOL NECallUsesPortraitBottomControls(NECallLayoutEnvironment environment) {
  if (!environment.usesSideControls) return NO;
  CGRect overlay = NECallOverlayFrame(environment);
  return !CGRectIsEmpty(overlay) && CGRectGetHeight(overlay) > CGRectGetWidth(overlay);
}

CGRect NECallOperationFrame(NECallLayoutEnvironment environment, NSUInteger buttonCount,
                            CGFloat legacyScale) {
  CGRect safe = NECallOverlayFrame(environment);
  if (CGRectIsEmpty(safe) || buttonCount == 0) return CGRectZero;
  if (!environment.usesSideControls) {
    return CGRectMake(CGRectGetMinX(environment.bounds) + CGRectGetWidth(environment.bounds) * 0.1,
                      CGRectGetMaxY(environment.bounds) - 50 * legacyScale - 60,
                      CGRectGetWidth(environment.bounds) * 0.8, 60);
  }
  if (NECallUsesPortraitBottomControls(environment)) {
    CGFloat height = MIN(NECallSideControlWidth, CGRectGetHeight(safe));
    CGFloat maxWidth = MAX(0, CGRectGetWidth(safe) - 40);
    CGFloat spacing = buttonCount < 2 ? 24.0 : MAX(4.0, MIN(24.0, (maxWidth - buttonCount * 44.0 - 40.0) / (buttonCount - 1)));
    CGFloat width = MIN(maxWidth, buttonCount * 44.0 + (buttonCount - 1) * spacing + 40.0);
    if (width <= 0) return CGRectZero;
    return NECallClampFloatingFrame(CGRectMake(CGRectGetMidX(safe) - width / 2,
                                              CGRectGetMaxY(safe) - height - 20, width, height), safe);
  }
  CGFloat width = MIN(NECallSideControlWidth, CGRectGetWidth(safe));
  CGFloat height = MIN(CGRectGetHeight(safe) - 40, buttonCount * 44.0 + (buttonCount - 1) * 28.0 + 40);
  if (height <= 0) return CGRectZero;
  return NECallClampFloatingFrame(CGRectMake(NECallControlColumnCenterX(environment) - width / 2,
                                            CGRectGetMaxY(safe) - height - 20, width, height), safe);
}

CGFloat NECallControlColumnCenterX(NECallLayoutEnvironment environment) {
  CGRect frame = NECallOverlayFrame(environment);
  if (CGRectIsEmpty(frame)) return 0;
  CGFloat halfWidth = MIN(NECallSideControlWidth, frame.size.width) / 2;
  CGFloat center = CGRectGetMaxX(frame) - NECallSideControlTrailingMargin - halfWidth;
  if (environment.usesSideControls && isfinite(environment.systemControlCenterX) &&
      environment.systemControlCenterX > CGRectGetMidX(frame) &&
      environment.systemControlCenterX <= CGRectGetMaxX(frame)) center = environment.systemControlCenterX;
  return MAX(CGRectGetMinX(frame) + halfWidth, MIN(center, CGRectGetMaxX(frame) - halfWidth));
}

CGRect NECallSmallVideoFrame(NECallLayoutEnvironment environment) {
  CGRect safe = NECallOverlayFrame(environment);
  if (CGRectIsEmpty(safe)) return CGRectZero;
  if (!environment.usesSideControls) {
    return CGRectMake(CGRectGetMaxX(environment.bounds) - 110,
                      CGRectGetMinY(environment.bounds) + environment.safeAreaTop + 20, 90, 160);
  }
  BOOL portraitBottom = NECallUsesPortraitBottomControls(environment);
  CGFloat margin = CGRectGetWidth(safe) > CGRectGetHeight(safe) ? 24 : 20;
  // 对齐 Figma 5908:5105：Duo 竖屏底部为高 76pt、底距 20pt 的横向会控胶囊，小画面位于其上方 24pt（总底距 120pt）。
  CGFloat bottomMargin = portraitBottom ? 120 : 20;
  // 画稿小窗160×284对应812高画布，较矮窗口等比缩小，较大窗口不额外放大。
  CGFloat scale = MIN(1, CGRectGetHeight(safe) / 812.0);
  CGFloat availableWidth = portraitBottom
      ? MAX(0, CGRectGetWidth(safe) - margin * 2)
      : MAX(0, CGRectGetWidth(safe) - 76 - 18 - margin * 2);
  CGFloat width = MIN(160 * scale, availableWidth);
  CGFloat availableHeight = MAX(0, CGRectGetHeight(safe) - 108 - (portraitBottom ? bottomMargin : 0));
  CGFloat height = MIN(width * 284.0 / 160.0, availableHeight);
  width = height * 160.0 / 284.0;
  return NECallClampFloatingFrame(CGRectMake(CGRectGetMinX(safe) + margin,
                                            CGRectGetMaxY(safe) - height - bottomMargin, width, height), safe);
}

CGSize NECallFloatingVideoSize(NECallLayoutEnvironment environment, CGSize fallbackSize) {
  if (!environment.usesSideControls) return fallbackSize;
  CGRect smallVideo = NECallSmallVideoFrame(environment);
  return NECallFrameIsUsable(smallVideo) ? smallVideo.size : fallbackSize;
}

CGFloat NECallFloatingVideoCornerRadius(NECallLayoutEnvironment environment) {
  return environment.usesSideControls ? 8 : 0;
}

CGRect NECallSmallVideoAvailableFrame(NECallLayoutEnvironment environment, BOOL reservesSideControls) {
  CGRect frame = NECallOverlayFrame(environment);
  if (environment.usesSideControls && !CGRectIsEmpty(frame)) {
    BOOL portraitBottom = NECallUsesPortraitBottomControls(environment);
    CGFloat margin = frame.size.width > frame.size.height ? 24 : 20;
    frame.origin.x += margin;
    if (portraitBottom) {
      frame.size.width = MAX(0, frame.size.width - margin * 2);
      frame.origin.y += 108;
      CGFloat bottomReserve = reservesSideControls ? 120 : 20;
      frame.size.height = MAX(0, frame.size.height - 108 - bottomReserve);
    } else {
      frame.size.width = MAX(0, frame.size.width - margin - (reservesSideControls ? 112 : margin));
      frame.origin.y += 108;
      frame.size.height = MAX(0, frame.size.height - 128);
    }
  }
  return frame;
}

CGRect NECallOverlayFrame(NECallLayoutEnvironment environment) {
  CGRect safe = NECallSafeContentFrame(environment);
  if (CGRectIsEmpty(safe)) return CGRectZero;
  return environment.usesSideControls ? environment.bounds : safe;
}

CGRect NECallClampFloatingFrame(CGRect frame, CGRect availableFrame) {
  if (!NECallFrameIsUsable(frame) || !NECallFrameIsUsable(availableFrame)) return CGRectZero;
  frame.size.width = MIN(frame.size.width, availableFrame.size.width);
  frame.size.height = MIN(frame.size.height, availableFrame.size.height);
  frame.origin.x = MAX(CGRectGetMinX(availableFrame),
                       MIN(frame.origin.x, CGRectGetMaxX(availableFrame) - frame.size.width));
  frame.origin.y = MAX(CGRectGetMinY(availableFrame),
                       MIN(frame.origin.y, CGRectGetMaxY(availableFrame) - frame.size.height));
  return frame;
}

CGRect NECallRepositionFloatingFrame(CGRect frame, CGRect previousAvailableFrame,
                                    CGRect availableFrame) {
  if (!NECallFrameIsUsable(previousAvailableFrame)) return NECallClampFloatingFrame(frame, availableFrame);
  CGFloat previousTravelX = previousAvailableFrame.size.width - frame.size.width;
  CGFloat previousTravelY = previousAvailableFrame.size.height - frame.size.height;
  CGFloat fractionX = previousTravelX > 0 ? (frame.origin.x - previousAvailableFrame.origin.x) / previousTravelX : 0;
  CGFloat fractionY = previousTravelY > 0 ? (frame.origin.y - previousAvailableFrame.origin.y) / previousTravelY : 0;
  frame.origin.x = availableFrame.origin.x + MAX(0, availableFrame.size.width - frame.size.width) * fractionX;
  frame.origin.y = availableFrame.origin.y + MAX(0, availableFrame.size.height - frame.size.height) * fractionY;
  return NECallClampFloatingFrame(frame, availableFrame);
}
