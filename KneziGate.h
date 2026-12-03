//
//  KneziGate.h
//  Public API — this is the only header your mod code needs.
//
//  Usage inside the mod (menu draw / feature toggle):
//
//      #import "KneziGate.h"
//
//      if (!KneziGateAuthorized()) {
//          KneziGateEnforce();   // shows the key box if it isn't up yet
//          return;               // keep the menu locked
//      }
//      ...draw your menu...
//
//  On launch the dylib validates the saved key in the background, so by the
//  time the menu opens KneziGateAuthorized() is already correct. No blocking.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// YES once the key has been validated against the site (or is inside the
/// 72 h offline grace with a valid cache). Safe to call from any thread.
FOUNDATION_EXPORT BOOL KneziGateAuthorized(void);

/// Shows the activation UI if the current state isn't authorised. No-op
/// otherwise. Must be called on the main thread.
FOUNDATION_EXPORT void KneziGateEnforce(void);

/// The normalised key currently stored, or nil.
FOUNDATION_EXPORT NSString *_Nullable KneziGateKey(void);

/// This device's lock id, as shown in the panel.
FOUNDATION_EXPORT NSString *KneziGateHWID(void);

/// Forgets the key on this device (does NOT free the server-side lock).
FOUNDATION_EXPORT void KneziGateLogout(void);

NS_ASSUME_NONNULL_END
