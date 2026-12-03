//
//  KneziConfig.h
//  knezigate — licence gate for Knezi Cheats iOS mods
//
//  Everything that differs per product/app lives here. Build once, change this
//  file, rebuild — no other source edits needed.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Licence server (your live site). No trailing slash.
static NSString *const KNEZI_API_BASE = @"https://knezi-cheats-q7m2.web.zaka.live";

/// Set to a product name (e.g. @"Apex Aim") to reject keys minted for another
/// product. nil = accept a key for any product.
static NSString *const _Nullable KNEZI_REQUIRED_PRODUCT = nil;

/// Offline grace: how long a valid cache keeps working with no internet.
/// 72 h = 259200 s.
static const NSTimeInterval KNEZI_OFFLINE_GRACE = 259200.0;

/// Bumped on every release. Shows up in the panel as the activation version.
static NSString *const KNEZI_GATE_VERSION = @"1.0.0";

/// Where the owner sends people for a device reset.
static NSString *const KNEZI_SUPPORT = @"@knezi_chan";

/// Shown above the key field.
static NSString *const KNEZI_GATE_TITLE = @"Knezi — activate";

/// Fires (main thread) whenever authorisation flips: yes -> no or no -> yes.
static NSString *const KNEZI_GATE_CHANGED = @"gg.knezi.gate.changed";

NS_ASSUME_NONNULL_END
