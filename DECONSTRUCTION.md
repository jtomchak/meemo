# Deconstructing Rocket (and how Meemo maps to it)

Target: `/Applications/Rocket.app` — Rocket 1.9.5 (`net.matthewpalmer.Rocket`),
Matthew Palmer's macOS emoji picker. Everything below was derived from the app
bundle: `Info.plist`, bundled frameworks, resources, SQL, strings, and symbols.

## What Rocket actually is

| Aspect | Finding | Evidence |
|---|---|---|
| Process model | `LSUIElement` menu-bar agent, no Dock icon, launch-at-login | `Info.plist` |
| Language/UI | Objective-C + AppKit with hand-written nibs (no storyboards) | ~30 `.nib` files, `MainMenu.nib` |
| Frameworks | FMDB (SQLite), MASShortcut (Carbon hotkeys), Sparkle (updates) | `Contents/Frameworks` |
| Trigger | Global `CGEventTap` that swallows `:` wherever you type; default hot-key stored as `hot-key-… = ":"` | `defaults read net.matthewpalmer.Rocket` |
| Data | SQLite database built from JSON: `emoji-en.json` (1,967 emoji), `category-*.json`, `unicode-emoji-versions.json`, migrations 0–7 | `Resources/*.sql`, `*.json` |
| Search | SQL `LIKE` over `short_name` + `localized_keyword`, ranked by `usage_count`; fuzzy search is a preference (`use-fuzzy-search`) | `ShortNameQuery.sql` |
| Skin tones | Computed **at query time** in SQL by string surgery (`rtrim`/`ltrim`/`replace` on ZWJ + modifier sequences) | `SkinToneVariantsQuery.sql` |
| Insertion | AX-first (`kAXSelectedText`), clipboard + Cmd-V fallback, optional "leave on clipboard" | `AXSelectedTextRange`/`CGEvent`/`NSPasteboard` strings, `leave-on-clipboard` pref |
| Panel | Non-activating `NSPanel` (`canBecomeKeyWindow`), all keystrokes routed through Rocket's own `KeyDownEventListener` (global tap) — the panel never takes real keyboard focus | strings: `keyCodesCausingConfirmation/CancellationWhenActive/Pending` |
| App suppression | Won't trigger in deactivated apps/websites (Slack, Xcode, Terminal…); uses AppleEvents to peek at Finder/Safari/Chrome | `NSAppleEventsUsageDescription`, `deactivated-apps`, `deactivated-website-patterns` defaults |
| Extras beyond emoji | Snippets, GIFs (bundled gifs), boosters, usage stats, license activation (MRLicenseKit) | nibs + `rocket-pro` default |
| Updates | Sparkle appcast + EdDSA key | `SUFeedURL`, `SUPublicEDKey` |

## Key insights that shaped Meemo

1. **The panel never needs keyboard focus.** While the picker is visible,
   Rocket's event tap swallows and routes every keystroke itself. The target
   app keeps focus — which is exactly why direct AX insertion works.
   Meemo's `TriggerMonitor` reproduces this two-state design.
2. **AX-first insertion.** Setting `kAXSelectedText` on the focused element
   inserts at the caret without touching the clipboard. Paste is only the
   fallback (browsers, Electron). Meemo's `Insertion` copies the tiering.
3. **Skin tones don't need SQL gymnastics.** Rocket reconstructs variant
   codepoints in SQL; the Unicode `emoji-test.txt` already lists every
   variant explicitly. Meemo precomputes base → variants at dataset build
   time (315 bases; couples get 25 combos).

## What Meemo deliberately drops

Snippets, GIFs, boosters, licensing, per-website suppression (Rocket peeks at
Safari/Chrome URLs via AppleEvents), Sparkle, multi-language data (en only for
v1) — per the goal: *emoji only*. Per-app suppression (Rocket's
`deactivated-apps`) **is** implemented, managed from the menu bar item.

## What Meemo modernizes (macOS 26/27)

- Swift 6.4 / tools 6.2, strict concurrency (`@Observable`, `Sendable`).
- SwiftUI app lifecycle: `MenuBarExtra` + `Settings` scene, AppKit bridge only
  where SwiftUI can't reach (non-activating panel, event tap, AX, CGEvent).
- `SMAppService` for launch-at-login (replaces the old `SMLoginItemSetEnabled`
  path Rocket's `LoginItemProvider` handles per-OS-version).
- In-memory search index instead of SQLite (3,963 emoji ≈ sub-millisecond).
- Dataset regenerated from current Unicode sources (2026-04-30 emoji-test,
  CLDR 49) instead of a 2020 snapshot.
