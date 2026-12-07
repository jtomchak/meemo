# Meemo

**[meemo.jtomchak.com →](https://jtomchak.github.io/meemo/)** — download the notarized DMG

A macOS emoji picker in the spirit of Rocket — rebuilt from scratch with
SwiftUI + AppKit for macOS 26/27. Type `:` anywhere, search, hit return.

## Build & run

```bash
./scripts/make_emoji_json.py   # (already run; regenerates from ./data)
./scripts/build-app.sh release
open Meemo.app
```

## Distribution (notarized DMG)

One-time credential setup (requires an Apple Developer account with
Developer ID, and an app-specific password from appleid.apple.com):

```bash
xcrun notarytool store-credentials meemo-notary \
  --apple-id <your-apple-id> \
  --password <app-specific-password> \
  --team-id NSLC4354J7
```

Then, for every release:

```bash
./scripts/release.sh
```

This builds with Hardened Runtime + secure timestamp under the Developer ID
identity, submits to Apple's notary service, staples the app and the DMG,
and verifies both through Gatekeeper (`spctl --assess`). The artifact lands
in `dist/Meemo-<version>.dmg`.

The build signs automatically with the first "Developer ID Application"
identity in your keychain; the Accessibility (TCC) grant survives rebuilds
under that identity (ad-hoc signing does not).

## Auto-updates (Sparkle)

Meemo updates itself with [Sparkle](https://sparkle-project.org) 2. The feed
is `https://jtomchak.github.io/meemo/appcast.xml` (the `gh-pages` branch), and
every update is verified against the EdDSA public key in `scripts/Info.plist`
(`SUPublicEDKey`) as well as Apple notarization.

- **Signing key**: the private key lives in the login keychain (created once
  with `.build/artifacts/sparkle/Sparkle/bin/generate_keys`). **Back it up**
  (`generate_keys -x <file>`, then store it in a password manager). Without
  it, installed copies can never be updated again.
- **Per release**: `release.sh` signs the stapled DMG with `sign_update` and
  writes `dist/Meemo-<version>.appcast-item.xml`. To sign from an exported
  key file instead of the keychain (and skip the keychain prompt), set
  `SPARKLE_KEY_FILE=<file>`. Fill in the release notes, prepend the item to
  `appcast.xml` on `gh-pages`, and attach the DMG to the GitHub release
  `v<version>`. The enclosure URL points at that release.
- `CFBundleVersion` must increase every release: Sparkle compares
  `sparkle:version` against it.
- The embedded `Sparkle.framework` is re-signed under our Developer ID by
  `build-app.sh`. Its XPC services are dropped because Meemo isn't sandboxed.

## How it works

Then grant **Accessibility** permission (System Settings → Privacy & Security
→ Accessibility → add Meemo). The first launch shows the system prompt; the
menu-bar item also has a direct shortcut to the pane. Meemo retries the event
tap automatically every 2 s until permission is granted.

## How it works

- **Trigger** (`TriggerMonitor`, `TriggerKey`): a `CGEventTap` swallows the
  trigger in any app and opens the picker. The trigger is either a typed
  character or any key combination recorded in Settings (⌘:, ⌃⌥E, F13…).
  A combination matches on key code + exact modifiers, always opens (word
  boundary and Escape dismissal don't apply), and closes the picker when
  pressed again; keys that would hijack typing (a plain letter, digit, space,
  Return, arrows) can't be recorded. The default `:` opens the picker except
  immediately after a letter or number:
  `10:45`, `end:`, and `café:` remain ordinary text. It reads a short prefix
  before the caret with bounded AX timeouts, falling back to the last typed
  character when the app exposes no caret context. Empty fields and whitespace
  still allow invocation. While the picker is visible it routes *all*
  keystrokes (search, arrows, return, escape) so the target app never sees
  them and never loses focus.
- **Escape dismissal**: after dismissing the picker with Escape, more colons
  type normally for that specific input's current focus session. Moving the
  caret or typing spaces does not reset it. Switching inputs, blurring and
  refocusing the same input, or leaving the app re-enables invocation.
  AX focus notifications preserve even quick focus-away-and-back transitions.
- **Panel** (`PanelController`): a borderless, non-activating `NSPanel`
  positioned next to the text caret (AX bounds-for-range, with a timeout
  fallback to the mouse), hosting a SwiftUI view with `.ultraThinMaterial`.
- **Insertion** (`Insertion`): every pick is inserted at the caret *and*
  copied to the clipboard. Insertion itself is two-tier: AX (`kAXSelectedText`)
  when the focused element advertises it as writable (Messages reports
  success for read-only writes without changing the draft, so the capability
  check matters); otherwise clipboard + synthetic Cmd-V. The emoji stays on
  the clipboard either way, so it's reusable even if both tiers fail.
- **Data** (`MeemoCore`): 3,963 fully-qualified emoji from Unicode
  `emoji-test.txt` (2026) with CLDR 49 English names + keywords, grouped into
  9 categories, skin-tone variants precomputed per base. Search is an in-memory
  index (short-name prefix > keyword prefix > substring > fuzzy subsequence,
  boosted by usage counts).
- **Updates** (`Updates`): `SPUStandardUpdaterController` with gentle
  reminders. Meemo is a menu bar app, so a background-found update turns the
  menu item into "Install Update x.y.z…" instead of opening an alert behind
  other windows. `meemo://check-for-updates` triggers a check.
- **Settings**: trigger (preset character or recorded shortcut), default skin tone, leave-on-clipboard,
  launch-at-login (`SMAppService`).
- **App suppression** (Rocket's `deactivated-apps`): the menu bar item shows
  "Suppress in <frontmost app>" and a "Suppressed Apps" submenu for managing
  the list; in suppressed apps the trigger character passes through untouched.
- **Scripting hook**: `open meemo://open` shows the picker (also used for
  automated verification — see `docs/panel-screenshot.png`).
- **Built-in verification**: `open meemo://selftest` drives the full
  production pipeline — posts a literal `:` (layout-independent via
  `keyboardSetUnicodeString`), expects the event tap to swallow it and the
  panel to open at the caret, types "grin", presses Return, and verifies 😀
  landed via AX insertion. `open meemo://status` reports Accessibility trust
  and tap state. Check results in Console.app (subsystem `com.meemo.emoji`)
  or: `/usr/bin/log show --last 1m --predicate 'subsystem == "com.meemo.emoji"' --info`.

## Tests

```bash
swift test
```

Dataset integrity (uniqueness, groups, 315 skin-tone bases, well-known emoji)
and search behavior (ranking, keywords, fuzzy, usage boost).

### Messages regression check

With Messages running and an **empty message composer focused**:

```bash
open meemo://messages-test
/usr/bin/log show --last 1m --predicate 'subsystem == "com.meemo.emoji" AND category == "messages-test"' --info
```

This opt-in check opens the picker through the real trigger, searches for
`grinning_face`, confirms through the picker's handler, and reads the composer
back to verify 😀 appeared. It then deletes only that exact test emoji and checks
the draft is empty again. It refuses existing drafts and **never posts Return
to Messages or clicks Send**. No conversation contents are logged.

## Project layout

```
Sources/MeemoCore/   dataset model + search (pure, tested)
Sources/Meemo/       app: store, trigger, insertion, panel, views
scripts/             emoji dataset generator, .app assembly
data/                upstream Unicode sources (emoji-test.txt, CLDR en)
```
