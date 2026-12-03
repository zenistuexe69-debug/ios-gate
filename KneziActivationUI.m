//
//  KneziActivationUI.m
//
//  One box, one button. Nothing else on screen.
//  Built on stock UIKit alerts so it looks native inside any game and needs
//  zero extra dylibs (no ImGui, no preference bundle, no respring).
//

#import "KneziGateUI.h"
#import "KneziAuth.h"
#import "KneziConfig.h"
#import "KneziGate.h"

@interface KneziGateUI ()
@property (nonatomic, strong) UIAlertController *visible;
@end

@implementation KneziGateUI

+ (instancetype)shared {
    static KneziGateUI *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [KneziGateUI new]; });
    return s;
}

#pragma mark - window plumbing

+ (UIViewController *)topController {
    UIWindow *window = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *w in ((UIWindowScene *)scene).windows) {
            if (w.isKeyWindow) { window = w; break; }
            if (!window) window = w;
        }
        if (window.isKeyWindow) break;
    }
    if (!window) {
        for (UIWindow *w in [UIApplication sharedApplication].windows) {
            if (w.isKeyWindow) { window = w; break; }
            if (!window) window = w;
        }
    }

    UIViewController *vc = window.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

+ (void)present:(UIViewController *)vc attempt:(NSInteger)attempt {
    UIViewController *top = [self topController];
    if (!top || top.isBeingPresented || top.isBeingDismissed) {
        if (attempt < 60) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [self present:vc attempt:attempt + 1]; });
        }
        return;
    }
    if (top.presentedViewController) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.3 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self present:vc attempt:attempt + 1]; });
        return;
    }
    [top presentViewController:vc animated:YES completion:nil];
}

+ (void)dismissVisible:(void (^_Nullable)(void))then {
    KneziGateUI *sh = [self shared];
    UIAlertController *a = sh.visible;
    sh.visible = nil;
    if (!a) { if (then) then(); return; }
    [a dismissViewControllerAnimated:YES completion:^{ if (then) then(); }];
}

#pragma mark - public

+ (void)presentIfNeeded {
    if ([KneziAuth isAuthorized]) return;
    if ([self shared].visible) return;
    [self showKeyBox];
}

+ (void)showKeyBox {
    KneziGateUI *sh = [self shared];
    if (sh.visible) return;

    NSString *stored = KneziGateKey();
    NSString *message = stored.length
        ? @"Your saved key needs re-checking. Paste it again to continue.\nOne key · one device."
        : @"Paste your licence key to unlock the mod.\nOne key · one device.";

    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:KNEZI_GATE_TITLE
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];

    [alert addTextFieldWithConfigurationHandler:^(UITextField *tf) {
        tf.placeholder = @"KNEZI-XXXXX-XXXXX-XXXXX-XXXXX";
        tf.autocapitalizationType = UITextAutocapitalizationTypeAllCharacters;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        tf.spellCheckingType = UITextSpellCheckingTypeNo;
        tf.clearButtonMode = UITextFieldViewModeWhileEditing;
        tf.returnKeyType = UIReturnKeyDone;
        tf.font = [UIFont monospacedSystemFontOfSize:15 weight:UIFontWeightMedium];
        if (stored.length) tf.text = stored;

        NSString *clip = [UIPasteboard generalPasteboard].string;
        if (!tf.text.length && clip.length && [[clip uppercaseString] containsString:@"KNEZI-"]) {
            tf.text = clip;
        }
    }];

    __weak KneziGateUI *weakSh = sh;
    [alert addAction:[UIAlertAction actionWithTitle:@"Activate"
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction *action) {
        NSString *raw = alert.textFields.firstObject.text ?: @"";
        weakSh.visible = nil;
        [KneziGateUI submit:raw];
    }]];

    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel"
                                              style:UIAlertActionStyleCancel
                                            handler:^(UIAlertAction *action) {
        KneziGateUI *s2 = [KneziGateUI shared];
        s2.visible = nil;
    }]];

    sh.visible = alert;
    [self present:alert attempt:0];
}

#pragma mark - checking

+ (void)submit:(NSString *)raw {
    UIAlertController *busy =
        [UIAlertController alertControllerWithTitle:@"Checking key…"
                                            message:@"\n\n"
                                     preferredStyle:UIAlertControllerStyleAlert];

    UIActivityIndicatorView *spinner =
        [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    spinner.translatesAutoresizingMaskIntoConstraints = NO;
    spinner.color = [UIColor systemPurpleColor];
    [busy.view addSubview:spinner];
    [NSLayoutConstraint activateConstraints:@[
        [spinner.centerXAnchor constraintEqualToAnchor:busy.view.centerXAnchor],
        [spinner.bottomAnchor constraintEqualToAnchor:busy.view.bottomAnchor constant:-26]
    ]];
    [spinner startAnimating];

    [KneziGateUI shared].visible = busy;
    [self present:busy attempt:0];

    [KneziAuth activateKey:raw completion:^(BOOL ok, NSString *message, NSDictionary *info) {
        [KneziGateUI dismissVisible:^{
            if (ok) {
                [KneziGateUI showSuccess:message];
            } else {
                [KneziGateUI showFailure:message];
            }
        }];
    }];
}

+ (void)showSuccess:(NSString *)message {
    UIAlertController *okAlert =
        [UIAlertController alertControllerWithTitle:@"Licensed ✅"
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];
    [KneziGateUI shared].visible = okAlert;
    [self present:okAlert attempt:0];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        [KneziGateUI dismissVisible:nil];
    });
}

+ (void)showFailure:(NSString *)message {
    UIAlertController *bad =
        [UIAlertController alertControllerWithTitle:@"Not activated"
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];

    [bad addAction:[UIAlertAction actionWithTitle:@"Try again"
                                            style:UIAlertActionStyleDefault
                                          handler:^(UIAlertAction *a) {
        KneziGateUI *s = [KneziGateUI shared];
        s.visible = nil;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [KneziGateUI showKeyBox]; });
    }]];
    [bad addAction:[UIAlertAction actionWithTitle:@"Close"
                                            style:UIAlertActionStyleCancel
                                          handler:^(UIAlertAction *a) {
        KneziGateUI *s = [KneziGateUI shared];
        s.visible = nil;
    }]];

    [KneziGateUI shared].visible = bad;
    [self present:bad attempt:0];
}

@end
