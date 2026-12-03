//
//  KneziAuth.m
//
//  Wire contract with the site (same one the web panel uses):
//
//    GET  /api/collections/licenses/records/<sha256(key)[0:15]>
//         404            -> fake key
//         status=revoked -> killed
//         expires in past -> expired
//    POST /api/collections/activations/records
//         { keyid, keymask, product, hwid, platform, version }
//         200/201 -> device registered
//         400/403 -> this key is already bound to another device
//
//  Note on the device lock: it is enforced by the server (one activation row
//  per keyid). The client cannot fake it — a patched client still can't create
//  a second row for the same key, so a shared key simply stops working.
//

#import "KneziAuth.h"
#import "KneziConfig.h"
#import "KneziGate.h"

#import <UIKit/UIKit.h>
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>

static NSString *const kKZStateKey   = @"gg.knezi.gate.state";
static NSString *const kKZKeyDefaults = @"gg.knezi.gate.key";
static NSString *const kKZChainService = @"gg.knezi.gate";

#pragma mark - helpers

static NSString *KZBaseURL(void) {
    NSString *base = KNEZI_API_BASE ?: @"";
    while ([base hasSuffix:@"/"]) base = [base substringToIndex:base.length - 1];
    return base;
}

static NSDate *_Nullable KZParseDate(id value) {
    if (![value isKindOfClass:[NSString class]] || [(NSString *)value length] < 10) return nil;
    NSString *s = (NSString *)value;
    static NSISO8601DateFormatter *iso;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ iso = [NSISO8601DateFormatter new]; });
    NSDate *d = [iso dateFromString:s];
    if (d) return d;

    static NSDateFormatter *df;
    static dispatch_once_t once2;
    dispatch_once(&once2, ^{
        df = [NSDateFormatter new];
        df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        df.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        df.dateFormat = @"yyyy-MM-dd HH:mm:ss.SSSZ";
    });
    d = [df dateFromString:s];
    if (d) return d;

    // PocketBase also hands back "2026-12-03 09:12:44.123Z" in some versions.
    NSArray<NSString *> *formats = @[ @"yyyy-MM-dd HH:mm:ss.SSS'Z'", @"yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", @"yyyy-MM-dd" ];
    for (NSString *f in formats) {
        NSDateFormatter *tmp = [NSDateFormatter new];
        tmp.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        tmp.timeZone = [NSTimeZone timeZoneWithAbbreviation:@"UTC"];
        tmp.dateFormat = f;
        NSDate *t = [tmp dateFromString:s];
        if (t) return t;
    }
    return nil;
}

static void KZPost(NSString *path, NSDictionary *body,
                   void (^done)(NSInteger code, id _Nullable json)) {
    NSURL *url = [NSURL URLWithString:[KZBaseURL() stringByAppendingString:path]];
    if (!url) { done(-1, nil); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                      cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                  timeoutInterval:12.0];
    req.HTTPMethod = @"POST";
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:NULL];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req
                                    completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = err ? -1 : [(NSHTTPURLResponse *)resp statusCode];
        id json = nil;
        if (data.length) json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{ done(code, json); });
    }] resume];
}

static void KZGet(NSString *path, void (^done)(NSInteger code, id _Nullable json)) {
    NSURL *url = [NSURL URLWithString:[KZBaseURL() stringByAppendingString:path]];
    if (!url) { done(-1, nil); return; }
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                      cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                  timeoutInterval:12.0];
    [req setValue:@"application/json" forHTTPHeaderField:@"Accept"];

    [[NSURLSession sharedSession] dataTaskWithRequest:req
                                    completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        NSInteger code = err ? -1 : [(NSHTTPURLResponse *)resp statusCode];
        id json = nil;
        if (data.length) json = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
        dispatch_async(dispatch_get_main_queue(), ^{ done(code, json); });
    }] resume;
}

#pragma mark - keychain

static NSString *_Nullable KZChainGet(NSString *account) {
    NSDictionary *q = @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                         (__bridge id)kSecAttrService: kKZChainService,
                         (__bridge id)kSecAttrAccount: account,
                         (__bridge id)kSecReturnData: @YES,
                         (__bridge id)kSecMatchLimit: (__bridge id)kSecMatchLimitOne };
    CFTypeRef out = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &out) == errSecSuccess && out) {
        NSData *d = (__bridge_transfer NSData *)out;
        return [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding];
    }
    return nil;
}

static BOOL KZChainSet(NSString *account, NSString *value) {
    NSDictionary *q = @{ (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
                         (__bridge id)kSecAttrService: kKZChainService,
                         (__bridge id)kSecAttrAccount: account };
    SecItemDelete((__bridge CFDictionaryRef)q);
    NSMutableDictionary *add = [q mutableCopy];
    add[(__bridge id)kSecValueData] = [value dataUsingEncoding:NSUTF8StringEncoding];
    add[(__bridge id)kSecAttrAccessible] = (__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly;
    return SecItemAdd((__bridge CFDictionaryRef)add, NULL) == errSecSuccess;
}

#pragma mark -

@implementation KneziAuth

#pragma mark keys + ids

+ (NSString *)normalize:(NSString *)raw {
    if (!raw) return @"";
    NSMutableString *m = [raw mutableCopy];
    [m replaceOccurrencesOfString:@"\u00a0" withString:@" " options:0 range:NSMakeRange(0, m.length)];
    NSArray<NSString *> *parts = [m componentsSeparatedByCharactersInSet:
                                  [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *joined = [parts componentsJoinedByString:@""];
    return [joined uppercaseString];
}

+ (NSString *)sha256:(NSString *)input {
    NSData *in = [input dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(in.bytes, (CC_LONG)in.length, digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

+ (NSString *)keyIdFor:(NSString *)key {
    return [[self sha256:[self normalize:key]] substringToIndex:15];
}

+ (NSString *)keymaskFor:(NSString *)key {
    NSArray<NSString *> *p = [[self normalize:key] componentsSeparatedByString:@"-"];
    if (p.count < 3) return @"KNEZI-*****-****";
    NSString *last = [[p lastObject] length] >= 2
        ? [[p lastObject] substringFromIndex:[p lastObject].length - 2] : @"**";
    return [NSString stringWithFormat:@"%@-%@-*****-*****-*%@", p[0], p[1], last];
}

+ (NSString *)deviceSeed {
    static NSString *seed;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        seed = KZChainGet(@"device");
        if (!seed.length) {
            NSString *fresh = [[NSUUID UUID] UUIDString];
            if (KZChainSet(@"device", fresh)) {
                seed = fresh;
            } else {
                // Keychain blocked (no entitlement) — fall back to the vendor id.
                NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
                NSString *stored = [d stringForKey:@"gg.knezi.gate.seed"];
                if (!stored.length) {
                    stored = [[[UIDevice currentDevice] identifierForVendor] UUIDString]
                             ?: [[NSUUID UUID] UUIDString];
                    [d setObject:stored forKey:@"gg.knezi.gate.seed"];
                    [d synchronize];
                }
                seed = stored;
            }
        }
    });
    return seed ?: @"unknown-device";
}

+ (NSString *)hwid {
    static NSString *hw;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSString *bundle = [NSBundle mainBundle].bundleIdentifier ?: @"ios";
        NSString *raw = [NSString stringWithFormat:@"%@|%@|knezi-v1", [self deviceSeed], bundle];
        hw = [@"ios-" stringByAppendingString:[[self sha256:raw] substringToIndex:32]];
    });
    return hw;
}

#pragma mark state

+ (NSDictionary *)state {
    NSDictionary *s = [[NSUserDefaults standardUserDefaults] dictionaryForKey:kKZStateKey];
    return [s isKindOfClass:[NSDictionary class]] ? s : nil;
}

+ (void)saveState:(NSDictionary *)s {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d setObject:s forKey:kKZStateKey];
    [d synchronize];
}

+ (void)clear {
    NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
    [d removeObjectForKey:kKZStateKey];
    [d removeObjectForKey:kKZKeyDefaults];
    [d synchronize];
}

+ (BOOL)isAuthorized {
    NSDictionary *s = [self state];
    if (!s.count) return NO;

    if (![[s[@"hwid"] description] isEqualToString:[self hwid]]) return NO;   // app data moved
    if ([s[@"revoked"] boolValue]) return NO;

    NSString *exp = s[@"expires"];
    if ([exp isKindOfClass:[NSString class]] && exp.length) {
        NSDate *e = KZParseDate(exp);
        if (e && [e timeIntervalSinceNow] <= 0) return NO;
    }

    double last = [s[@"lastOK"] doubleValue];
    if (last <= 0) return NO;
    if ([[NSDate date] timeIntervalSince1970] - last > KNEZI_OFFLINE_GRACE) return NO;
    return YES;
}

+ (void)announceChange {
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:KNEZI_GATE_CHANGED object:nil];
    });
}

+ (NSString *)prettyDate:(nullable NSString *)iso {
    NSDate *d = KZParseDate(iso);
    if (!d) return @"never";
    NSDateFormatter *f = [NSDateFormatter new];
    f.dateStyle = NSDateFormatterMediumStyle;
    f.timeStyle = NSDateFormatterShortStyle;
    return [f stringFromDate:d];
}

#pragma mark activation

+ (void)activateKey:(NSString *)raw
         completion:(void (^)(BOOL, NSString *, NSDictionary *))done {

    NSString *key = [self normalize:raw];
    if (key.length < 12) {
        done(NO, @"That doesn't look like a key. Format: KNEZI-XXXXX-XXXXX-XXXXX-XXXXX", nil);
        return;
    }

    NSString *kid = [self keyIdFor:key];
    NSString *path = [NSString stringWithFormat:@"/api/collections/licenses/records/%@", kid];

    KZGet(path, ^(NSInteger code, id json) {
        if (code == 404 || code == 400) {
            done(NO, @"Invalid key — nothing matches that on the server.", nil);
            return;
        }
        if (code != 200 || ![json isKindOfClass:[NSDictionary class]]) {
            done(NO, @"Can't reach the licence server. Check your connection and try again.", nil);
            return;
        }

        NSDictionary *rec = (NSDictionary *)json;
        NSString *status = [rec[@"status"] description] ?: @"active";
        NSString *product = [rec[@"product"] description] ?: @"";
        NSString *plan = [rec[@"plan"] description] ?: @"";
        NSString *expires = [rec[@"expires"] description];
        if ([expires isEqualToString:@"<null>"] || [expires isKindOfClass:[NSNull class]]) expires = nil;
        NSString *boundHWID = [rec[@"hwid"] description];
        if ([boundHWID isEqualToString:@"<null>"]) boundHWID = nil;

        if ([status.lowercaseString isEqualToString:@"revoked"]) {
            done(NO, @"This key has been killed.", nil);
            return;
        }

        NSDate *expDate = KZParseDate(expires);
        if (expDate && [expDate timeIntervalSinceNow] <= 0) {
            done(NO, [NSString stringWithFormat:@"This key expired on %@.", [self prettyDate:expires]], nil);
            return;
        }

        if (KNEZI_REQUIRED_PRODUCT.length && product.length &&
            ![product.lowercaseString isEqualToString:KNEZI_REQUIRED_PRODUCT.lowercaseString]) {
            done(NO, [NSString stringWithFormat:@"That key is for %@, not this mod.", product], nil);
            return;
        }

        // Someone else already bound this key according to the licence record.
        if (boundHWID.length && ![boundHWID isEqualToString:[self hwid]]) {
            done(NO, [NSString stringWithFormat:@"This key is locked to another device. Message %@ for a reset.",
                      KNEZI_SUPPORT], nil);
            return;
        }

        NSDictionary *body = @{
            @"keyid": kid,
            @"keymask": [self keymaskFor:key],
            @"product": product.length ? product : @"",
            @"hwid": [self hwid],
            @"platform": @"ios",
            @"version": KNEZI_GATE_VERSION ?: @"1.0.0",
        };

        KZPost(@"/api/collections/activations/records", body, ^(NSInteger aCode, id aJson) {
            BOOL firstBind = YES;
            if (aCode == 200 || aCode == 201) {
                firstBind = YES;
            } else if (aCode == 400 || aCode == 403 || aCode == 409) {
                // Server says this key already has a device attached. If that
                // device is us, the cache was wiped on our side — allow it back.
                NSDictionary *old = [self state];
                BOOL sameDevice = [[old[@"hwid"] description] isEqualToString:[self hwid]]
                                  && [[old[@"keyid"] description] isEqualToString:kid];
                if (!sameDevice) {
                    done(NO, [NSString stringWithFormat:@"This key is already activated on another device. Message %@ for a reset.",
                              KNEZI_SUPPORT], nil);
                    return;
                }
                firstBind = NO;
            } else {
                done(NO, @"Can't reach the licence server. Check your connection and try again.", nil);
                return;
            }

            NSMutableDictionary *s = [NSMutableDictionary dictionary];
            s[@"key"] = key;
            s[@"keyid"] = kid;
            s[@"keymask"] = [self keymaskFor:key];
            s[@"product"] = product.length ? product : @"";
            s[@"plan"] = plan.length ? plan : @"";
            s[@"expires"] = expires ?: @"";
            s[@"hwid"] = [self hwid];
            s[@"lastOK"] = @([[NSDate date] timeIntervalSince1970]);
            s[@"revoked"] = @NO;
            [self saveState:s];
            [[NSUserDefaults standardUserDefaults] setObject:key forKey:kKZKeyDefaults];
            [self announceChange];

            NSString *until = expDate
                ? [NSString stringWithFormat:@"Valid until %@", [self prettyDate:expires]]
                : @"Lifetime key";
            NSString *msg = [NSString stringWithFormat:@"%@%@\n%@",
                             product.length ? [product stringByAppendingString:@" · "] : @"",
                             plan.length ? plan : @"active",
                             until];
            if (!firstBind) msg = [msg stringByAppendingString:@"\n(re-activated on this device)"];

            NSDictionary *info = @{ @"product": s[@"product"], @"plan": s[@"plan"],
                                    @"expires": s[@"expires"] ?: @"" };
            done(YES, msg, info);
        });
    });
}

#pragma mark refresh

+ (void)refreshWithCompletion:(void (^)(KZRefreshStatus, NSString *))done {
    NSDictionary *s = [self state];
    if (!s.count) { done(KZRefreshDead, @"No key stored."); return; }

    NSString *kid = s[@"keyid"];
    if (!kid.length) { done(KZRefreshDead, @"No key stored."); return; }

    KZGet([NSString stringWithFormat:@"/api/collections/licenses/records/%@", kid], ^(NSInteger code, id json) {
        if (code < 0) {                                  // network down
            done([self isAuthorized] ? KZRefreshOffline : KZRefreshDead,
                 @"Offline — using the last check.");
            return;
        }
        if (code == 404 || code == 400) {
            [self clear];
            [self announceChange];
            done(KZRefreshDead, @"This key no longer exists.");
            return;
        }
        if (code != 200 || ![json isKindOfClass:[NSDictionary class]]) {
            done([self isAuthorized] ? KZRefreshOffline : KZRefreshDead, @"Server hiccup.");
            return;
        }

        NSDictionary *rec = (NSDictionary *)json;
        NSMutableDictionary *next = [s mutableCopy];

        NSString *status = [rec[@"status"] description] ?: @"active";
        if ([status.lowercaseString isEqualToString:@"revoked"]) {
            next[@"revoked"] = @YES;
            [self saveState:next];
            [self announceChange];
            done(KZRefreshDead, @"This key has been killed.");
            return;
        }

        NSString *expires = [rec[@"expires"] description];
        if ([expires isEqualToString:@"<null>"]) expires = nil;
        NSDate *exp = KZParseDate(expires);
        if (exp && [exp timeIntervalSinceNow] <= 0) {
            [self saveState:next];
            [self announceChange];
            done(KZRefreshDead, @"This key expired.");
            return;
        }

        NSString *boundHWID = [rec[@"hwid"] description];
        if (boundHWID.length && ![boundHWID isEqualToString:[self hwid]]) {
            [self clear];
            [self announceChange];
            done(KZRefreshDead, @"This key moved to another device.");
            return;
        }

        next[@"product"] = [rec[@"product"] description] ?: next[@"product"];
        next[@"plan"] = [rec[@"plan"] description] ?: next[@"plan"];
        next[@"expires"] = expires ?: @"";
        next[@"lastOK"] = @([[NSDate date] timeIntervalSince1970]);
        next[@"revoked"] = @NO;
        [self saveState:next];
        done(KZRefreshOK, @"Valid.");
    });
}

@end
