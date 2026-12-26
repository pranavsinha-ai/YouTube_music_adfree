# Architecture Specification: YouTube Music Ad-Free (Multi-Platform Apple)

> **Phase 1 Status:** Reconnaissance complete. **No app code or Xcode targets have been generated yet.** Review this spec and approve any open decisions in Section 8 before Phase 2 begins.

---

## 1. Environment & Tooling Verification

| Tool / Component | Status | Observed Value / Notes |
| --- | --- | --- |
| `rea` MCP tools | **Unavailable** | Not declared in this session and not listed in the Agent Marketplace. Live HTTP/HTML/JS reconnaissance was performed directly with `curl` + `python3` against production endpoints instead. |
| Xcode | **Installed (not active via `xcode-select`)** | `/Applications/Xcode.app` — **Xcode 27.3** (`Build 27C47`). Active `xcode-select -p` currently points to `/Library/Developer/CommandLineTools`, so builds can use `DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild ...` without modifying global settings (or the user can run `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`). |
| Apple SDKs | **Available** | `iphoneos27.3`, `iphonesimulator27.3`, `macosx27.3`, `watchos27.3`, `watchsimulator27.3`, `xros27.3`, `appletvos27.3`. |
| Swift | **Available** | Apple Swift **6.4.4** (`arm64-apple-macosx27.3.0`), host macOS **27.3.1** (`Build 26C91`), CPU `arm64`. |
| Rust (`cargo` / `rustc` / `rustup`) | **Missing** | Required in Phase 2 to compile Brave's `adblock-rust` (`content-blocking` feature) into a universal `XCFramework` for `aarch64-apple-ios`, `aarch64-apple-ios-sim`, and `aarch64-apple-darwin`. |
| `xcodegen` | **Missing** | Available via Homebrew (`brew install xcodegen`), or we can generate a clean `.xcodeproj` + Swift Package structure directly. |
| Homebrew | **Available** | `/opt/homebrew/bin/brew` (currently has `cmake`, `ninja`, `zstd`, etc.). |

### Phase 2 Prerequisites (If Building `adblock-rust` Locally)
```bash
# Install Rust toolchain and Apple targets
curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin

# Optional: XcodeGen for declarative project.yml -> .xcodeproj
brew install xcodegen
```

---

## 2. Live Reconnaissance Findings (`youtube.com` vs. `music.youtube.com`)

Requests were issued with realistic macOS Safari and iOS Safari User-Agent strings:
- **macOS Safari:** `Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15`
- **iOS Safari:** `Mozilla/5.0 (iPhone; CPU iPhone OS 26_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Mobile/15E148 Safari/604.1`

### 2.1 Origin & Client Matrix

| URL | User-Agent | HTTP Status | Innertube Client | Version | Player Bundle (`base.js`) | Smart App Banner (`apple-itunes-app`) |
| --- | --- | --- | --- | --- | --- | --- |
| `https://www.youtube.com` | macOS Safari | `200 OK` | `WEB` | `2.20261222.00.00` | `/s/player/e03ac44d/player_es6_tcl.vflset/en_GB/base.js` | `app-id=544007664` (`smart_app_banner_polymer`) |
| `https://www.youtube.com` | iOS Safari | `302` → `https://m.youtube.com/` | `MWEB` | `2.20261222.00.00` | `/s/player/e03ac44d/player-plasma-es6-tcl-en_GB.vflset/base.js` | `app-id=544007664` (`smart_app_banner_polymer`) |
| `https://music.youtube.com` | macOS Safari | `200 OK` | `WEB_REMIX` | `1.20261213.16.00` | `/s/player/e03ac44d/player_es6.vflset/en_GB/base.js` | None observed |
| `https://music.youtube.com` | iOS Safari | `200 OK` | `WEB_REMIX` | `1.20261213.16.00` | `/s/player/e03ac44d/player_es6.vflset/en_GB/base.js` | `app-id=1017492454` (`smart_app_banner_music`) |

> **Important Distinction:** Your prompt refers to "the YouTube Music web client (`https://youtube.com`)". In production:
> - `https://www.youtube.com` serves the standard YouTube web client (`WEB` / `MWEB`).
> - `https://music.youtube.com` serves the YouTube Music web client (`WEB_REMIX`) on **both** desktop and mobile Safari UAs without redirecting to an `m.` subdomain.
>
> See **Section 8** to confirm whether the default start URL should be `https://music.youtube.com` (recommended for YouTube Music) or `https://www.youtube.com`.

### 2.2 Security Headers & Injection Constraints
All four responses return:
- `content-security-policy: require-trusted-types-for 'script'`
- `content-security-policy: ... script-src 'nonce-...' 'unsafe-inline' 'strict-dynamic' ... 'unsafe-eval'`
- `x-frame-options: SAMEORIGIN`

**Implication for `WKUserScript`:** WebKit user scripts run in the page world (`.page`) with bypass of page CSP for injection itself, **but** must avoid string-to-HTML sinks (`innerHTML`, `outerHTML`, `insertAdjacentHTML`) and `eval`/`new Function` so Trusted Types policies never throw. Use DOM APIs (`createElement`, `style.textContent = ...`, `Object.defineProperty`, `JSON.parse` / `Response.prototype.json` wrappers) exclusively.

---

## 3. Player Initialization, Audio Streams, Ads & Anti-Adblock

Analysis of the live `music.youtube.com` player bundle (`ytm_base.js`, 2,826,315 bytes) and HTML payloads confirmed:

### 3.1 Player & Media Stream Endpoints
- **Core Innertube APIs:**
  - `/youtubei/v1/player` — primary player metadata, stream manifests, and ad-pod payloads.
  - `/youtubei/v1/player/ad_break` — mid-roll / dynamic ad break fetch endpoint.
  - `/youtubei/v1/browse`, `/youtubei/v1/account/account_menu`, `/youtubei/v1/feedback` — navigation, account state, feedback (seen in `www.youtube.com` bootstrap HTML).
- **Audio/Video Adaptive Streams:**
  - Served from `*.googlevideo.com/videoplayback` (MUST NOT be blocked wholesale; only ad-serving query parameters/hosts should be blocked).

### 3.2 Ad-Serving, Telemetry & Tracking Endpoints
Observed directly in `ytm_base.js`:
- **Ad & Conversion Endpoints:**
  - `/pagead/conversion`
  - `/pagead/gen_*`
  - `/pagead/id`
  - `/pagead/slav`
  - `/pagead/xsul`
  - `/youtubei/v1/player/ad_break`
  - Legacy `/get_video_info`
- **Ad & Tracking Hosts:**
  - `doubleclick.net` (`*.doubleclick.net`)
  - `googlesyndication.com` (`*.googlesyndication.com`)
  - Third-party ad/tracker domains covered by EasyList / EasyPrivacy / uBlock lists via `adblock-rust`
- **Telemetry / QoE:**
  - `/api/stats/qoe` (Quality of Experience telemetry — safe to block via content rules or let fail silently; avoid breaking `/api/stats/playback` or `/api/stats/watchtime` if the user wants accurate YouTube Music listening history / recommendations).

### 3.3 Ad-Pod JSON Keys & Scriptlet Targets
Confirmed present in `ytm_base.js`:
- `adPlacements`
- `playerAds`
- `adSlots`
- `adBreakHeartbeatParams`

**Scriptlet strategy (`.atDocumentStart`, main frame, `.page` world):**
1. **`json-prune` / Response & `JSON.parse` interceptor:** Prune `adPlacements`, `playerAds`, `adSlots`, and `adBreakHeartbeatParams` (plus nested `playerResponse.*` equivalents) from:
   - `window.ytInitialPlayerResponse` (via property trap / `set-constant` guard where safe).
   - `JSON.parse` return values when object contains player response shape.
   - `window.fetch` responses matching `/youtubei/v1/player` (cloning and sanitizing JSON body before returning).
2. **`abort-on-property-read` / `set-constant`:** Minimal, targeted guards only where anti-adblock checks (`adBlock` / `adblock` flags observed in `ytm_base.js`) probe DOM bait elements or expected ad state. Avoid broad overrides that break player initialization.
3. **Never** tamper with `googlevideo.com/videoplayback` URLs or audio codec selection.

---

## 4. Mobile vs. Desktop DOM Selectors & Cosmetic Filtering

Only minimal CSS rules will be injected via `WKUserScript` to hide intrusive upsells, smart banners, and empty ad containers without altering YouTube Music's layout, theme, colors, or controls.

### 4.1 Verified & Target Selectors

| Category | Selector / Element | Scope | Action |
| --- | --- | --- | --- |
| Smart App Banner | `meta[name="apple-itunes-app"]` | iOS (`music.youtube.com` & `m.youtube.com`) | Remove meta node at document start / DOM ready so no iOS "Open in App" banner appears (note: `WKWebView` generally suppresses Safari smart banners, removing ensures zero leakage). |
| YouTube Music promo mealbar | `ytmusic-mealbar-promo-renderer`, `yt-mealbar-promo-renderer` | `music.youtube.com` & `www.youtube.com` | `display: none !important;` |
| Modal promo / upgrade dialog wrapper | `tp-yt-paper-dialog:has(ytmusic-mealbar-promo-renderer)`, `tp-yt-paper-dialog:has(yt-mealbar-promo-renderer)` | Desktop & Mobile | `display: none !important;` |
| Anti-adblock enforcement modal | `ytd-enforcement-message-view-model`, `tp-yt-paper-dialog:has(ytd-enforcement-message-view-model)` | `www.youtube.com` / fallback | `display: none !important;` |
| Mobile upsell / "Get the App" prompts | `ytm-mealbar-promo-renderer`, `ytm-promoted-sparkles-web-renderer`, `ytm-companion-ad-renderer` | `m.youtube.com` | `display: none !important;` |
| Empty ad containers | `ytd-ad-slot-renderer`, `ytd-banner-promo-renderer`, `ytmusic-statement-banner-renderer`, `.ytp-ad-module`, `.ytp-ad-overlay-container` | Desktop & Mobile | `display: none !important;` |

> **Zero-Visual-Regression Guardrail:** Do **not** hide generic `tp-yt-paper-dialog` elements without `:has(...)` qualifiers—otherwise legitimate dialogs (playlist creation, share sheet, settings, sign-in confirmations) would break.

---

## 5. `navigator.mediaSession` & Native Control Center / Now Playing Bridge

Direct inspection of `ytm_base.js` confirmed **7 live `navigator.mediaSession` integration points**:
- `navigator.mediaSession.metadata = new MediaMetadata({ title: a.title, artist: a.author, artwork: [{ ..., type: "image/jpeg" }] })`
- `navigator.mediaSession.playbackState = "none" | "playing" | "paused"`
- `navigator.mediaSession.setActionHandler(action, handler)` — verified calls for `"nexttrack"`, `"previoustrack"`, wrapped in `try/catch` (supports standard actions like `"play"`, `"pause"`, `"seekto"`, `"seekbackward"`, `"seekforward"` when registered).
- `navigator.mediaSession.setPositionState(state)` — guarded by `!!navigator.mediaSession.setPositionState`.

### Native Bridge Design (`WKScriptMessageHandler`)
1. Wrap `MediaMetadata` / `navigator.mediaSession.metadata` setter, `playbackState` setter, and `setPositionState` in a small `.atDocumentStart` script.
2. Post structured JSON messages to `window.webkit.messageHandlers.mediaSessionBridge.postMessage(...)`:
   ```json
   {
     "type": "metadata" | "playbackState" | "positionState",
     "title": "String",
     "artist": "String",
     "album": "String",
     "artworkURL": "https://...",
     "playbackState": "playing" | "paused" | "none",
     "duration": 215.4,
     "position": 42.1,
     "playbackRate": 1.0
   }
   ```
3. Fallback listeners on HTML5 `<audio>` / `<video>` elements (`play`, `pause`, `ended`, `timeupdate`, `loadedmetadata`) ensure lock-screen state stays accurate even if the page clears `mediaSession`.
4. Native `NowPlayingBridge` updates:
   - `MPNowPlayingInfoCenter.default().nowPlayingInfo` (title, artist, album, duration, elapsed time, playback rate, cached `MPMediaItemArtwork`).
   - `MPRemoteCommandCenter.shared()` handlers (`playCommand`, `pauseCommand`, `togglePlayPauseCommand`, `nextTrackCommand`, `previousTrackCommand`, `changePlaybackPositionCommand`) dispatch JS back into the `WKWebView`.

---

## 6. Proposed Phase 2 Architecture (Multi-Platform Swift 6 / SwiftUI)

### 6.1 Targets & Project Layout
```text
youtube_music_adfree/
├── project.yml                          # XcodeGen spec (or .xcodeproj)
├── ARCHITECTURE_SPEC.md
├── Rust/
│   └── adblock-bridge/                  # Cargo crate wrapping adblock (content-blocking)
│       ├── Cargo.toml
│       ├── src/lib.rs                   # C-ABI convert_rules_to_webkit_json()
│       └── build-xcframework.sh         # Builds AdblockRust.xcframework
├── Shared/                              # Shared Swift 6 core (iOS, iPadOS, macOS)
│   ├── ShieldEngine/
│   │   ├── AdblockRuleStore.swift       # Calls adblock-rust, compiles WKContentRuleListStore
│   │   ├── FilterListUpdater.swift      # Background fetch + cache in Application Support
│   │   └── ScriptletProvider.swift      # .atDocumentStart scriptlets & cosmetic CSS
│   ├── WebPlayer/
│   │   ├── YouTubeWebView.swift         # Full-bleed WKWebView wrapper (UIKit / AppKit)
│   │   ├── UserAgentProvider.swift      # Platform-clean Safari UA strings
│   │   └── MediaSessionBridge.swift     # WKScriptMessageHandler -> MPNowPlayingInfoCenter
│   └── WatchSync/
│       └── WatchSessionSender.swift     # WCSession sender (iOS -> watchOS)
├── Apps/
│   ├── iOS/                             # iOS & iPadOS targets (AVAudioSession + audio BG mode)
│   ├── macOS/                           # macOS native target (AppKit/SwiftUI + media keys)
│   └── watchOS/                         # watchOS companion (WCSession + NowPlayingView)
```

### 6.2 `adblock-rust` + `WKContentRuleListStore` Pipeline
- Enable `adblock = { version = "0.13", features = ["content-blocking"] }` in `Cargo.toml`.
- Export a minimal C-ABI function that accepts raw EasyList / EasyPrivacy / uBlock / Brave YouTube filter text and emits Apple Content Blocker JSON.
- Guard against WebKit's **empty rule list error** (`WKErrorDomain` Code 6) by emitting a single inert dummy rule if conversion yields `[]`.
- Split oversized lists across multiple `WKContentRuleList` identifiers (e.g., `shields.core`, `shields.privacy`, `shields.youtube`) to stay well under WebKit's rule-count limit.
- Cache compiled/downloaded lists in `Library/Application Support/Shields/` with background refresh on app launch + periodic staleness check (e.g., 24h TTL) and ETag/`If-Modified-Since` support.

### 6.3 Background Audio & Session Persistence
- **iOS / iPadOS:**
  - `AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [])`
  - `Info.plist`: `UIBackgroundModes` includes `audio`.
  - Keep `WKWebView` attached to the active view hierarchy and disable media suspension on background transition so playback continues when locked.
- **macOS:**
  - `NSApplication` lifecycle + `MPRemoteCommandCenter` for hardware media keys / Control Center / Touch Bar.
- **Persistence:**
  - Use `WKWebsiteDataStore.default()` exclusively so Google sign-in cookies, `localStorage`, and `IndexedDB` persist across launches.
  - Set `configuration.allowsInlineMediaPlayback = true` and `configuration.mediaTypesRequiringUserActionForPlayback = []`.

### 6.4 watchOS Companion App (`WatchConnectivity`)
- Uses `WCSession.default` to synchronize `applicationContext` + immediate `sendMessage` payloads when reachable:
  - Current track `title`, `artist`, `album`, resized JPEG artwork data (compressed for Bluetooth transfer budget), `isPlaying`, `position`, `duration`.
  - Quick-access playlist/command triggers (`play`, `pause`, `next`, `previous`, `toggleShuffle`, preset playlist URLs).
- Integrates SwiftUI `NowPlayingView` (`WatchKit`) so the Digital Crown controls volume and system Now Playing reflects the active YouTube Music session.

---

## 7. Planned Verification Commands (Phase 2)

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

# iOS Simulator
xcodebuild -scheme "YouTubeMusicShield-iOS" -destination "generic/platform=iOS Simulator" build

# macOS native
xcodebuild -scheme "YouTubeMusicShield-macOS" -destination "platform=macOS" build

# watchOS Simulator
xcodebuild -scheme "YouTubeMusicShield-watchOS" -destination "generic/platform=watchOS Simulator" build
```

---

## 8. Open Decisions Before Phase 2

Please confirm before I scaffold the project and generate targets:
1. **Default Start URL:** Should all platforms load **`https://music.youtube.com`** (`WEB_REMIX`, recommended for YouTube Music) or **`https://www.youtube.com`**? (We can also support a Settings toggle to switch between them.)
2. **Rust Toolchain / `adblock-rust`:** Since `cargo`/`rustup` are not currently installed on this machine, would you like me to:
   - **(A)** Check/install `rustup` + Apple targets and build a real `AdblockRust.xcframework`, or
   - **(B)** Scaffold the complete `Rust/adblock-bridge` crate + `build-xcframework.sh` alongside a bundled pre-converted JSON Content Blocker fallback so Xcode builds pass immediately even before Rust is installed?
3. **Project Generation:** Should I install `xcodegen` via Homebrew (`brew install xcodegen`) and use `project.yml`, or generate a raw `.xcodeproj` / Swift Package workspace?
4. **Target Naming / Bundle ID Prefix:** Any preferred app display name and bundle ID prefix (e.g., `com.example.ytmusicshield`)?
