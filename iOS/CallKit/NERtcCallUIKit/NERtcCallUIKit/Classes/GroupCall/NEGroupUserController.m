// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NEGroupUserController.h"
#import <NEXKitBase/NEXKitBase.h>
#import "NECallUIKitMacro.h"
#import "NEGroupUserViewCell.h"
#import "NESectionHeaderView.h"

@interface NEGroupUserFlowLayout : UICollectionViewFlowLayout
@property(nonatomic) BOOL leftAligned;
@end

@implementation NEGroupUserFlowLayout

- (NSArray<UICollectionViewLayoutAttributes *> *)leftAlignedAttributesFromSuperAttributes:
    (NSArray<UICollectionViewLayoutAttributes *> *)superAttributes {
  if (!self.leftAligned || superAttributes.count == 0) {
    return superAttributes;
  }
  NSMutableArray<UICollectionViewLayoutAttributes *> *copied =
      [NSMutableArray arrayWithCapacity:superAttributes.count];
  NSMutableArray<UICollectionViewLayoutAttributes *> *cells = [NSMutableArray array];
  for (UICollectionViewLayoutAttributes *attr in superAttributes) {
    UICollectionViewLayoutAttributes *copy = [attr copy];
    [copied addObject:copy];
    if (copy.representedElementCategory == UICollectionElementCategoryCell) {
      [cells addObject:copy];
    }
  }
  [cells sortUsingComparator:^NSComparisonResult(UICollectionViewLayoutAttributes *a,
                                                 UICollectionViewLayoutAttributes *b) {
    if (fabs(a.frame.origin.y - b.frame.origin.y) > 1.0) {
      return a.frame.origin.y < b.frame.origin.y ? NSOrderedAscending : NSOrderedDescending;
    }
    return a.indexPath.item < b.indexPath.item ? NSOrderedAscending : NSOrderedDescending;
  }];

  CGFloat currentY = -CGFLOAT_MAX;
  CGFloat leftMargin = self.sectionInset.left;
  for (UICollectionViewLayoutAttributes *attr in cells) {
    if (fabs(attr.frame.origin.y - currentY) > 1.0) {
      currentY = attr.frame.origin.y;
      leftMargin = self.sectionInset.left;
    }
    CGRect frame = attr.frame;
    frame.origin.x = leftMargin;
    attr.frame = frame;
    leftMargin = CGRectGetMaxX(frame) + self.minimumInteritemSpacing;
  }
  return copied;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)layoutAttributesForElementsInRect:(CGRect)rect {
  return [self leftAlignedAttributesFromSuperAttributes:[super layoutAttributesForElementsInRect:rect]];
}

- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath {
  UICollectionViewLayoutAttributes *superAttr = [super layoutAttributesForItemAtIndexPath:indexPath];
  if (!self.leftAligned || !superAttr || !self.collectionView) {
    return superAttr;
  }
  CGRect rowRect = CGRectMake(0, superAttr.frame.origin.y - 1,
                              self.collectionView.bounds.size.width,
                              superAttr.frame.size.height + 2);
  NSArray<UICollectionViewLayoutAttributes *> *rowAttrs =
      [self leftAlignedAttributesFromSuperAttributes:[super layoutAttributesForElementsInRect:rowRect]];
  for (UICollectionViewLayoutAttributes *attr in rowAttrs) {
    if (attr.representedElementCategory == UICollectionElementCategoryCell &&
        [attr.indexPath isEqual:indexPath]) {
      return attr;
    }
  }
  return superAttr;
}

- (BOOL)shouldInvalidateLayoutForBoundsChange:(CGRect)newBounds {
  if (self.leftAligned && self.collectionView &&
      !CGSizeEqualToSize(newBounds.size, self.collectionView.bounds.size)) {
    return YES;
  }
  return [super shouldInvalidateLayoutForBoundsChange:newBounds];
}

@end

@interface NEGroupUserController () <UICollectionViewDelegate,
                                     UICollectionViewDataSource,
                                     UICollectionViewDelegateFlowLayout>

@property(nonatomic, strong) UICollectionView *collection;

@property(nonatomic, strong) NSMutableArray<NEGroupUser *> *datas;

@property(nonatomic, strong) NESectionHeaderView *sectionHeader;

@property(nonatomic, assign) CGFloat space;

@property(nonatomic, assign) CGFloat bottomOffset;

@property(nonatomic, assign) BOOL contentSizeObserverAdded;
@property(nonatomic) BOOL ne_constrainedPreview;
@property(nonatomic) BOOL ne_managesPreviewLayout;

@end

@implementation NEGroupUserController

- (void)ne_setConstrainedPreviewPresentation:(BOOL)constrained {
  self.ne_constrainedPreview = constrained;
  self.ne_managesPreviewLayout |= constrained;
  if (_collection && [_collection.collectionViewLayout isKindOfClass:[NEGroupUserFlowLayout class]]) {
    NEGroupUserFlowLayout *layout = (NEGroupUserFlowLayout *)_collection.collectionViewLayout;
    if (layout.leftAligned != constrained) {
      layout.leftAligned = constrained;
      [layout invalidateLayout];
    }
  }
  [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
  [super viewDidLayoutSubviews];
  if (self.ne_constrainedPreview) {
    CGRect targetFrame = CGRectMake(20, 0, MAX(0, self.view.bounds.size.width - 40),
                                    self.view.bounds.size.height);
    BOOL sizeChanged = !CGSizeEqualToSize(self.collection.frame.size, targetFrame.size);
    self.collection.frame = targetFrame;
    if ([self.collection.collectionViewLayout isKindOfClass:[NEGroupUserFlowLayout class]]) {
      NEGroupUserFlowLayout *layout = (NEGroupUserFlowLayout *)self.collection.collectionViewLayout;
      if (!layout.leftAligned || sizeChanged) {
        layout.leftAligned = YES;
        [layout invalidateLayout];
      }
    }
  } else if (self.ne_managesPreviewLayout) {
    CGFloat top = NESectionHeaderView.height + self.space;
    CGRect targetFrame = CGRectMake(20, top, MAX(0, self.view.bounds.size.width - 40),
                                    MAX(0, self.view.bounds.size.height - top));
    BOOL sizeChanged = !CGSizeEqualToSize(self.collection.frame.size, targetFrame.size);
    self.collection.frame = targetFrame;
    if ([self.collection.collectionViewLayout isKindOfClass:[NEGroupUserFlowLayout class]]) {
      NEGroupUserFlowLayout *layout = (NEGroupUserFlowLayout *)self.collection.collectionViewLayout;
      if (layout.leftAligned || sizeChanged) {
        layout.leftAligned = NO;
        [layout invalidateLayout];
      }
    }
  }
}

- (instancetype)init {
  self = [super init];
  if (self) {
    self.datas = [[NSMutableArray alloc] init];
    //        [[[NIMSDK sharedSDK] chatManager] addDelegate:self];
  }
  return self;
}

- (void)viewDidLoad {
  [super viewDidLoad];
  // Do any additional setup after loading the view.
  self.view.clipsToBounds = YES;
  self.space = 10.0;
  UICollectionView *collection = self.collection;
  [collection addObserver:self
               forKeyPath:@"contentSize"
                  options:NSKeyValueObservingOptionNew
                  context:nil];
  self.contentSizeObserverAdded = YES;
  self.view.backgroundColor = [UIColor clearColor];
  [self.view addSubview:self.sectionHeader];
  self.sectionHeader.hidden = YES;
  [self.view addSubview:collection];
  collection.frame = CGRectMake(20, NESectionHeaderView.height + self.space,
                                self.view.frame.size.width - 40, self.view.frame.size.height);
  self.bottomOffset = 120;
}

- (void)addUsers:(NSArray<NEGroupUser *> *)users {
  NEXKitBaseLogInfo(@"GroupUserController count : %lu", users.count);
  [self.datas addObjectsFromArray:users];
  [self.collection reloadData];
  if (self.datas.count > 0 && self.hideHeaderSection == NO) {
    self.sectionHeader.hidden = NO;
  }
}

- (void)removeUsers:(NSArray<NEGroupUser *> *)users {
  [self.datas removeObjectsInArray:users];
  [self.collection reloadData];
  if (self.datas.count < 0 && self.hideHeaderSection == NO) {
    self.sectionHeader.hidden = YES;
  }
}

- (NSMutableArray<NEGroupUser *> *)getAllUsers {
  return self.datas;
}

- (void)removeAllUsers {
  [self.datas removeAllObjects];
}

- (NSInteger)getCurrentCount {
  return self.datas.count;
}

- (UICollectionView *)collection {
  if (_collection == nil) {
    NEGroupUserFlowLayout *flowlayout = [[NEGroupUserFlowLayout alloc] init];
    flowlayout.minimumLineSpacing = 10;
    flowlayout.minimumInteritemSpacing = 10;
    flowlayout.leftAligned = self.ne_constrainedPreview;
    _collection = [[UICollectionView alloc] initWithFrame:CGRectZero
                                     collectionViewLayout:flowlayout];
    _collection.delegate = self;
    _collection.dataSource = self;
    [_collection registerClass:[NEGroupUserViewCell class]
        forCellWithReuseIdentifier:NSStringFromClass(NEGroupUserViewCell.class)];
    _collection.backgroundColor = [UIColor clearColor];
  }
  return _collection;
}

- (NESectionHeaderView *)sectionHeader {
  if (nil == _sectionHeader) {
    _sectionHeader = [[NESectionHeaderView alloc] init];
    _sectionHeader.frame = CGRectMake(0, 0, self.view.frame.size.width, NESectionHeaderView.height);
    _sectionHeader.titleLabel.text = kNEWaittingCalledUser;
    _sectionHeader.dividerLine.hidden = NO;
  }
  return _sectionHeader;
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context {
  UICollectionView *collection = _collection;
  if (object == collection) {
    if ([keyPath isEqualToString:@"contentSize"]) {
      if (self.ne_managesPreviewLayout) {
        [self.view setNeedsLayout];
        return;
      }
      if (self.view.frame.size.height == collection.contentSize.height +
                                             NESectionHeaderView.height + self.space +
                                             self.bottomOffset) {
        return;
      }
      if (self.disableCancelUser == YES) {
        self.view.frame =
            CGRectMake(0, self.view.frame.origin.y, self.view.frame.size.width,
                       collection.contentSize.height + NESectionHeaderView.height +
                           self.space + self.bottomOffset);
        collection.frame =
            CGRectMake(20, NESectionHeaderView.height + self.space, self.view.frame.size.width - 40,
                       self.view.frame.size.height - NESectionHeaderView.height);
      } else {
        self.view.frame =
            CGRectMake(0, 0, self.view.frame.size.width,
                       collection.contentSize.height + NESectionHeaderView.height +
                           self.space + self.bottomOffset);
        collection.frame =
            CGRectMake(20, NESectionHeaderView.height + self.space, self.view.frame.size.width - 40,
                       self.view.frame.size.height - NESectionHeaderView.height);
        self.weakTable.tableFooterView = self.view;
      }
    }
  }
}

- (void)dealloc {
  if (self.contentSizeObserverAdded && _collection != nil) {
    [_collection removeObserver:self forKeyPath:@"contentSize"];
  }
  _collection.delegate = nil;
  _collection.dataSource = nil;
}

/*
#pragma mark - Navigation

// In a storyboard-based application, you will often want to do a little preparation before
navigation
- (void)prepareForSegue:(UIStoryboardSegue *)segue sender:(id)sender {
    // Get the new view controller using [segue destinationViewController].
    // Pass the selected object to the new view controller.
}
*/

#pragma mark-- collection

- (void)collectionView:(UICollectionView *)collectionView
    didSelectItemAtIndexPath:(NSIndexPath *)indexPath {
  if (self.disableCancelUser == YES) {
    return;
  }
  NEGroupUser *user = [self.datas objectAtIndex:indexPath.row];
  [self.datas removeObjectAtIndex:indexPath.row];
  [collectionView reloadData];
  if (self.delegate != nil && [self.delegate respondsToSelector:@selector(didRemoveWithUser:)]) {
    [self.delegate didRemoveWithUser:user];
  }
}

- (NSInteger)collectionView:(UICollectionView *)collectionView
     numberOfItemsInSection:(NSInteger)section {
  return self.datas.count;
}

- (nonnull __kindof UICollectionViewCell *)collectionView:(nonnull UICollectionView *)collectionView
                                   cellForItemAtIndexPath:(nonnull NSIndexPath *)indexPath {
  NEGroupUserViewCell *cell = [collectionView
      dequeueReusableCellWithReuseIdentifier:NSStringFromClass(NEGroupUserViewCell.class)
                                forIndexPath:indexPath];
  NEGroupUser *user = [self.datas objectAtIndex:indexPath.row];
  [cell configureWithUser:user];
  return cell;
}

- (CGSize)collectionView:(UICollectionView *)collectionView
                    layout:(UICollectionViewLayout *)collectionViewLayout
    sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
  return CGSizeMake(40, 40);
}

@end
