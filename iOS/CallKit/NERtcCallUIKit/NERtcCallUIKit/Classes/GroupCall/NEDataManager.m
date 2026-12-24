// Copyright (c) 2022 NetEase, Inc. All rights reserved.
// Use of this source code is governed by a MIT license that can be
// found in the LICENSE file.

#import "NEDataManager.h"
#import <NERtcCallKit/NERtcCallKit.h>
#import "NEGroupUser.h"

@implementation NEDataManager

+ (id)shareInstance {
  static NEDataManager *shareInstance = nil;
  static dispatch_once_t once_token;
  dispatch_once(&once_token, ^{
    if (!shareInstance) {
      shareInstance = [[self alloc] init];
    }
  });
  return shareInstance;
}

- (void)fetchUserWithMembers:(NSArray<GroupCallMember *> *)members
                  completion:
                      (void (^)(NSError *_Nullable, NSArray<NEGroupUser *> *_Nonnull))completion {
  NSMutableArray<NSString *> *accids = [[NSMutableArray alloc] init];
  NSMutableDictionary<NSString *, GroupCallMember *> *dict = [[NSMutableDictionary alloc] init];
  for (GroupCallMember *member in members) {
    if (member.imAccid.length == 0) {
      continue;
    }
    if (dict[member.imAccid] == nil) {
      [accids addObject:member.imAccid];
    }
    dict[member.imAccid] = member;
  }

  if (accids.count == 0) {
    if (completion) {
      completion(nil, @[]);
    }
    return;
  }

  [NIMSDK.sharedSDK.v2UserService getUserList:accids
      success:^(NSArray<V2NIMUser *> *_Nonnull result) {
        NSMutableDictionary<NSString *, V2NIMUser *> *userMap = [[NSMutableDictionary alloc] init];
        for (V2NIMUser *user in result) {
          if (user.accountId.length > 0) {
            userMap[user.accountId] = user;
          }
        }
        NSMutableArray<NEGroupUser *> *usersArray = [[NSMutableArray alloc] init];
        for (NSString *accid in accids) {
          V2NIMUser *user = userMap[accid];
          GroupCallMember *member = dict[accid];
          NEGroupUser *groupUser = [[NEGroupUser alloc] init];
          groupUser.imAccid = accid;
          groupUser.mobile = user.mobile ?: @"";
          groupUser.avatar = user.avatar ?: @"";
          groupUser.nickname = user.name ?: @"";
          if (member) {
            groupUser.uid = member.rtcUid;
            groupUser.state = member.state;
            groupUser.isOpenVideo = member.isOpenVideo;
          }
          [usersArray addObject:groupUser];
        }
        if (completion) {
          completion(nil, usersArray);
        }
      }
      failure:^(V2NIMError *_Nonnull error) {
        NSMutableArray<NEGroupUser *> *usersArray = [[NSMutableArray alloc] init];
        for (NSString *accid in accids) {
          GroupCallMember *member = dict[accid];
          NEGroupUser *groupUser = [[NEGroupUser alloc] init];
          groupUser.imAccid = accid;
          groupUser.mobile = @"";
          groupUser.avatar = @"";
          groupUser.nickname = @"";
          if (member) {
            groupUser.uid = member.rtcUid;
            groupUser.state = member.state;
            groupUser.isOpenVideo = member.isOpenVideo;
          }
          [usersArray addObject:groupUser];
        }
        if (completion) {
          completion(error.nserror, usersArray);
        }
      }];
}

@end
