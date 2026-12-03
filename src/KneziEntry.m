//
//  KneziEntry.m
//
//  Runs on dylib load — no hooks needed, nothing to call from the game.
//  flow: launch -> saved key checks in silently -> menu unlocked
//        no key   -> one key box -> verified against the site -> unlocked
//
//  The mod only ever asks: KneziGateAuthorized().
//

#import <UIKit/UIKit.h>

#import "KneziAuth.h"
#import "KneziConfig.h"
#import "KneziGate.h"
#import "KneziGateUI.h"

static NSTimeInterval gLastRefresh = 0;

#pragma mark - public API

BOOL KneziGateAuthorized(void) {
    return [KneziAuth isAuthorized];
}

void KneziGateEnforce(void) {
    if ([KneziAuth isAuthorized]) return;
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ [KneziGateUI presentIfNeeded]; });
        return;
    }
    [KneziGateUI presentIfNeeded];
}

NSString *KneziGateKey(void) {
    NSDictionary *s = [KneziAuth state];
    NSString *k = s[@"key"];
    return [k isKindOfClass:[NSString class]] ? k : nil;
}

NSString *KneziGateHWID(void) {
    return [KneziAuth hwid];
}

void KneziGateLogout(void) {
    [KneziAuth clear];
    [[NSNotificationCenter defaultCenter] postNotificationName:KNEZI_GATE_CHANGED object:nil];
}

#pragma mark - bootstrap

static void KZValidate(BOOL showUIOnFailure) {
    gLastRefresh = [[NSDate date] timeIntervalSince1970];

    [KneziAuth refreshWithCompletion:^(KZRefreshStatus status, NSString *message) {
        if (status == KZRefreshDead) {
            if (showUIOnFailure) [KneziGateUI presentIfNeeded];
        } else if (status == KZRefreshOffline) {
            // Cache carries it — stay quiet, the 72 h grace is what pays for this.
            NSLog(@"[KneziGate] offline, %@", message);
        }
    }];
}

static void KZStart(void) {
    if (![KneziAuth isAuthorized]) {
        [KneziGateUI presentIfNeeded];
        return;
    }
    KZValidate(YES);
}

__attribute__((constructor))
static void KZGateLoad(void) {
    // Let the host app finish launching before touching any window.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        KZStart();

        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            // Re-check when the app comes back, at most every 30 minutes.
            NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
            if (now - gLastRefresh < 1800) return;
            if (![KneziAuth isAuthorized]) return;
            KZValidate(NO);
        }];
    });
}
