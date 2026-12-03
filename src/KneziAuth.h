//
//  KneziAuth.h
//  Internal: key normalisation, device id, storage, server calls.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Result codes from -refreshWithCompletion:
typedef NS_ENUM(NSInteger, KZRefreshStatus) {
    KZRefreshOffline = 0,   ///< couldn't reach the server — cache still trusted
    KZRefreshOK      = 1,   ///< server said the key is good
    KZRefreshDead    = 2,   ///< killed / expired / unknown / locked elsewhere
};

@interface KneziAuth : NSObject

+ (NSString *)normalize:(nullable NSString *)raw;
+ (NSString *)keyIdFor:(NSString *)key;      ///< sha256(key)[0:15]
+ (NSString *)hwid;                          ///< stable per device + app
+ (NSString *)keymaskFor:(NSString *)key;

+ (BOOL)isAuthorized;
+ (nullable NSDictionary *)state;
+ (void)clear;

/// Full activation: verify against the site, bind this device, persist cache.
+ (void)activateKey:(NSString *)raw
         completion:(void (^)(BOOL ok, NSString *message, NSDictionary *_Nullable info))done;

/// Silent re-check using the stored key. Never shows UI.
+ (void)refreshWithCompletion:(void (^)(KZRefreshStatus status, NSString *message))done;

@end

NS_ASSUME_NONNULL_END
