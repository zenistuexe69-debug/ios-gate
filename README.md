# knezigate — iOS licence gate for Knezi Cheats

Drop-in dylib that puts a key box in front of your iOS mod and checks every key
against your live site. One key = one device, keys can be killed remotely, and a
validated device keeps working offline for 72 hours.

Everything is wired to **https://knezi-cheats-q7m2.web.zaka.live** already — same
database your admin panel uses. Nothing to host separately.

---

## What the user sees

1. Game opens → after ~2 s a box: `KNEZI-XXXXX-XXXXX-XXXXX-XXXXX`
2. They paste, tap **Activate**
3. `Licensed ✅ · Free Fire IPA · 7d · Valid until 12 Dec 2026`
4. Next launch: no box at all, silent background check.

If the key was killed, expired, or used on another device, the box comes back with
the reason and the menu stays locked.

---

## 1. Build

Needs macOS + Xcode. Three ways, pick one.

**A. GitHub Actions (no Mac on hand)**

```bash
git init && git add . && git commit -m "knezigate"
git remote add origin git@github.com:<you>/knezigate.git
git push -u origin main
```

The included workflow builds on a macOS runner. Open **Actions → build → artifact
`knezigate-dylib`** and download `knezigate.dylib`.

**B. Plain clang (fastest on a Mac)**

```bash
chmod +x build-plain.sh
./build-plain.sh
# -> knezigate.dylib  (arm64 + arm64e, ad-hoc signed)
```

**C. Theos**

```bash
export THEOS=~/theos
make
# -> .theos/obj/arm64/knezigate.dylib
```

---

## 2. Get it into the game

Any of these works — pick what your build already uses.

| Situation | How |
|---|---|
| Already shipping an injected dylib | Load `knezigate.dylib` next to it, or link the sources into your existing tweak |
| TrollStore / no jailbreak | Install the decrypted IPA, then inject `knezigate.dylib` with **TrollFools** (or `insert_dylib` + `ldid -S`), install the repacked IPA |
| Jailbroken | Put it at `/usr/lib/knezigate.dylib` (rootless: `/var/jb/usr/lib/`) and add it to the game's filter plist |
| You build with Theos | Add the three `.m` files to your tweak's `FILES` — done |

After injection the dylib starts itself. No preference bundle, no respring needed.

---

## 3. Use it in the mod

```objc
#import "KneziGate.h"

if (!KneziGateAuthorized()) {   // false until a key is validated
    KneziGateEnforce();         // shows the key box if it isn't up
    return;                     // keep the menu hidden
}
DrawYourMenu();
```

Also available: `KneziGateKey()`, `KneziGateHWID()`, `KneziGateLogout()`, and the
`KNEZI_GATE_CHANGED` notification so a killed key turns the menu off mid-session.

See `example/ModIntegration.m`.

---

## 4. Config — `src/KneziConfig.h`

| Setting | Meaning |
|---|---|
| `KNEZI_API_BASE` | your site (already set) |
| `KNEZI_REQUIRED_PRODUCT` | set `@"Free Fire IPA"` to refuse keys for other products; `nil` accepts any |
| `KNEZI_OFFLINE_GRACE` | 72 h by default |
| `KNEZI_SUPPORT` | handle shown when a key is locked to another device |

Rebuild after changing it.

---

## 5. Server contract (already live)

```
GET  /api/collections/licenses/records/<sha256(KNEZI-…)[0:15]>
     404            -> invalid key
     status=revoked -> killed
     expires < now  -> expired

POST /api/collections/activations/records
     { keyid, keymask, product, hwid, platform:"ios", version }
     200/201 -> device bound
     4xx     -> key already bound to another device
```

The device lock is enforced by the backend, not by the client: one activation row
per key id. A patched dylib still can't create a second row, so a shared key simply
stops working on the second phone.

**Buyer reinstalled / new phone?** Admin panel → **Keys** → the phone icon on that
key → release the device. Next launch it binds again.

---

## 6. Files

```
src/KneziConfig.h        settings (server, product, grace, support)
src/KneziGate.h          public API for your mod
src/KneziAuth.m          key hashing, device id, verify, cache, offline grace
src/KneziActivationUI.m  the key box + result dialogs
src/KneziEntry.m         auto-start on load
example/ModIntegration.m how to gate the menu
build-plain.sh           clang build
Makefile                 Theos build
```

---

## 7. Troubleshooting

| Symptom | Cause / fix |
|---|---|
| "Can't reach the licence server" | no internet, or the site is down — `curl .../api/health` |
| "Invalid key" | key typo, or it was minted for a different collection |
| "Already activated on another device" | release the device in the panel (Keys → phone icon) |
| Box never appears | dylib not loaded — check it's injected into the game binary, not a framework |
| Works, but locks out after 3 days offline | that's the 72 h grace; raise `KNEZI_OFFLINE_GRACE` and rebuild |
