# Architecture Decision Records

This document captures key architecture and design decisions for PorscheBar.

---

## ADR-001: Pure Swift — no Python dependency

**Date:** 2026-04-02
**Status:** Accepted

**Context:** The original implementation used a Python subprocess (`porsche_helper.py`) with the `pyporscheconnectapi` library to communicate with the Porsche Connect API. This required users to install Python 3, create a virtual environment, and install pip packages.

**Decision:** Reimplement the Porsche Connect API client in pure Swift as a separate package ([SwiftPorscheConnect](https://github.com/peerb/SwiftPorscheConnect)). Remove all Python code.

**Consequences:**
- Zero external runtime dependencies — the app is self-contained
- No Python version conflicts or venv management
- The Swift module can be reused in iOS/watchOS apps
- We own maintenance of the API client (no upstream Python library updates)

---

## ADR-002: Separate Swift Package for API client

**Date:** 2026-04-02
**Status:** Accepted

**Context:** The Porsche Connect API client could live inside the PorscheBar repo or as a standalone package.

**Decision:** Publish as a standalone Swift Package at `peerb/SwiftPorscheConnect`. PorscheBar compiles the package sources directly via `build.sh` (not SPM resolution) for simplicity.

**Consequences:**
- Anyone can `import SwiftPorscheConnect` in their own project
- Clear module boundary — the package has no AppKit/UI dependencies
- PorscheBar doesn't need an Xcode project or SPM workspace
- Package versioned independently (semver tags)

---

## ADR-003: Token storage in Keychain, not filesystem

**Date:** 2026-04-03
**Status:** Accepted

**Context:** OAuth2 tokens were originally stored as plaintext JSON in `~/.porschebar/tokens.json` (matching the Python library's approach). This is readable by any process running as the user.

**Decision:** Store tokens in macOS Keychain via a `KeychainTokenStore` that implements the package's `PorscheTokenStore` protocol. Use `kSecAttrAccessibleWhenUnlockedThisDeviceOnly` for all Keychain items.

**Alternatives considered:**
- `FileTokenStore` with chmod 600 — simpler but less secure
- Encrypted file — more complex, Keychain already handles this

**Consequences:**
- Tokens protected by the system's encryption and access control
- Not synced to iCloud or other devices (`ThisDeviceOnly`)
- Users must re-authenticate after migrating (old JSON tokens not read)
- Legacy JSON file cleaned up on sign-out

---

## ADR-004: No redirect following in auth URLSession

**Date:** 2026-04-02
**Status:** Accepted

**Context:** The Porsche OAuth2 flow (Auth0 Identifier First) requires reading `Location` headers from 302 responses at multiple steps. `URLSession` follows redirects automatically by default.

**Decision:** Create a dedicated `URLSession` with a `URLSessionTaskDelegate` that returns `nil` for all redirects, giving us manual control over each redirect.

**Consequences:**
- Full control over the multi-step auth flow
- Cookies still managed automatically by `HTTPCookieStorage`
- Session invalidated in `deinit` to prevent leaks

---

## ADR-005: Captcha handled via throw/catch, not callbacks

**Date:** 2026-04-02
**Status:** Accepted

**Context:** The Porsche auth flow may require a captcha at any time. The app needs to display it to the user and resume authentication.

**Decision:** The library throws `PorscheConnectError.captchaRequired(PorscheCaptcha)` containing the captcha image. The app catches this, shows UI, and calls `auth.loginWithCaptcha(code:state:)` to resume.

**Alternatives considered:**
- Callback-based: pass a captcha handler into every API call — too invasive
- Delegate pattern: more boilerplate, less ergonomic with async/await

**Consequences:**
- Clean async/await flow — try, catch captcha, retry
- Captcha image is a data URI string — no platform-specific types in the library
- Auto-solve via Vision OCR attempted before showing UI to the user

---

## ADR-006: Vision OCR for captcha auto-solving

**Date:** 2026-04-02
**Status:** Accepted

**Context:** Porsche's auth flow frequently requires solving an SVG-based captcha. Manual entry is disruptive.

**Decision:** Scale the captcha image 4x and run `VNRecognizeTextRequest` with `.accurate` recognition. Accept results with 3+ alphanumeric characters and confidence > 0.4. Fall back to manual UI if OCR fails.

**Consequences:**
- Many captchas solved automatically (no user interaction)
- Some captchas too distorted for OCR — manual fallback always available
- Uses `withCheckedContinuation` for clean async integration (no semaphores)

---

## ADR-007: os.Logger instead of custom file logging

**Date:** 2026-04-03
**Status:** Accepted

**Context:** Debug logging originally wrote to `~/porschebar_debug.log` via a custom `plog()` function, gated by `#if DEBUG`. This didn't work in release builds and left plaintext files on disk.

**Decision:** Replace with Apple's `os.Logger` using subsystem `com.peerb.PorscheBar`.

**Log levels used:**
- `debug` — image downloads, routine events
- `info` — fetch start, SOC results, sign out
- `warning` — OCR decode failures
- `error` — API errors, auth failures

**Consequences:**
- Works in all build configurations (debug, release)
- Log levels for filtering in Console.app
- VINs marked `privacy: .private` — redacted in release, visible during debugging
- System-managed storage — no files accumulating in the home directory
- Viewable live in Console.app: filter by subsystem `com.peerb.PorscheBar`

---

## ADR-008: Full async/await from API client to UI boundary

**Date:** 2026-04-02
**Status:** Accepted (updated 2026-04-03)

**Context:** The original implementation used completion handlers and nested `Task.detached` blocks to bridge async library calls back to the UI. Captcha handling in particular had 3 levels of nested callbacks. This was hard to follow and error-prone.

**Decision:** `PorscheAPIClient.fetchSOC()` is `async throws`, returning `VehicleData` directly. The captcha provider is an `async` closure: `(svg, state) async -> String?`. The UI bridges into async via a single `Task { }` in `RefreshController.refresh()`, using `MainActor.run` for UI updates.

**Consequences:**
- Captcha handling is a flat `if/else` instead of a 3-deep callback pyramid
- Errors propagate naturally via `throws` — no `Result` wrappers
- `withCheckedContinuation` bridges the synchronous modal captcha dialog to async
- Single `Task` entry point in `RefreshController.refresh()` — no nested `Task.detached`

---

## ADR-009: swiftc build script instead of Xcode project

**Date:** 2026-04-02
**Status:** Accepted

**Context:** The app was originally built with a simple `swiftc` invocation in `build.sh`. Adding an Xcode project would enable SPM integration, storyboards, and asset catalogs.

**Decision:** Keep `build.sh` with direct `swiftc` compilation. Reference SwiftPorscheConnect sources directly from the sibling directory.

**Alternatives considered:**
- Xcode project with SPM — more tooling, but heavier setup
- Swift Package Manager executable — would need restructuring

**Consequences:**
- Single `./build.sh` to build — no Xcode required
- Fast builds (no SPM resolution overhead)
- Must manually list source files in build.sh when adding new ones
- No asset catalog — icons and images managed manually
- Code signing via self-signed certificate (see ADR-011)

---

## ADR-010: Menu bar only — no dock icon

**Date:** 2026-04-02
**Status:** Accepted

**Context:** The app's purpose is glanceable vehicle status. A dock icon and window would be unnecessary.

**Decision:** Set `LSUIElement: true` in Info.plist. The app appears only in the menu bar. Temporarily switches to `.regular` activation policy when showing credential/captcha dialogs, then back to `.accessory`.

**Consequences:**
- Minimal footprint — no dock icon, no window
- Dialogs (credentials, captcha) temporarily show in dock so they can receive focus
- No Cmd+Tab presence during normal operation

---

## ADR-011: Self-signed certificate for Keychain trust

**Date:** 2026-04-03
**Status:** Accepted

**Context:** The app stores credentials and OAuth tokens in Keychain. With ad-hoc code signing (`codesign -s "-"`), macOS treats every rebuild as a new unknown app and prompts the user to authorize Keychain access — up to 5 times per launch.

**Decision:** Use a locally-created self-signed code signing certificate ("PorscheBar Development"). The `setup-signing.sh` script guides users through creation. `build.sh` automatically detects and uses it.

**Alternatives considered:**
- Ad-hoc signing — works but resets Keychain trust on every rebuild
- Apple Developer ID ($99/yr) — permanent trust but requires paid account
- No signing — macOS blocks unsigned apps entirely

**Consequences:**
- Keychain trusts the app permanently across rebuilds
- Each developer creates their own certificate (one-time, takes 30 seconds)
- Certificate is local to the machine — not portable or distributable
- Falls back to ad-hoc if no certificate is found (still works, just with prompts)

---

## ADR-012: RefreshController separates coordination from UI

**Date:** 2026-04-03
**Status:** Accepted

**Context:** `AppDelegate` owned both UI (status item, menus, dialogs) and coordination logic (refresh timer, biometric auth, data fetching, error state). At ~370 lines it mixed concerns and was hard to test.

**Decision:** Extract a `RefreshController` that owns the refresh lifecycle, timer, authentication, and state (`isRefreshing`, `lastError`). It communicates with the UI via a `RefreshControllerDelegate` protocol. `AppDelegate` remains a thin UI shell that routes menu actions and implements the delegate.

**Alternatives considered:**
- ViewModel with Combine/ObservableObject — heavier framework dependency for a menu bar app
- Keep everything in AppDelegate — simpler but increasingly tangled

**Consequences:**
- `RefreshController` is testable without AppKit — just swap the delegate
- `AppDelegate` reads as pure UI wiring — menu building, dialogs, delegate callbacks
- Clear boundary: `RefreshController` never imports AppKit, `AppDelegate` never manages timers or auth
- 4 focused delegate methods replace scattered state mutations
