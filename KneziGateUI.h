//
//  KneziGateUI.h
//  Internal: the key box.
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

@interface KneziGateUI : NSObject

/// Presents the activation flow if needed. Safe to call repeatedly — it won't
/// stack two boxes on top of each other.
+ (void)presentIfNeeded;

@end

NS_ASSUME_NONNULL_END
