# YouTube Music Shield (`YTMusicShield`)

A multi-platform **Swift 6 / SwiftUI** Apple wrapper for **YouTube Music** (`https://music.youtube.com`) targeting **iOS**, **iPadOS**, **macOS**, and **watchOS**, powered by Brave's **`adblock-rust`** engine, WebKit Content Blocker rules, background audio persistence, iCloud Drive metadata libraries, and a self-hosted **`yt-audio-actor`** offline audio backend.

---

## Features

- **Brave Shields-style Ad & Tracker Blocking (`adblock-rust` + `WKContentRuleListStore`):**
  - Prebuilt universal `Frameworks/AdblockRust.xcframework` (`ios-arm64`, `ios-arm64-simulator`, `macos-arm64`) compiled from `adblock v0.14` with the `content-blocking` feature.
  - Background filter-list updater caching EasyList, EasyPrivacy, and uBlock Quick Fixes in `Library/Application Support/YTMusicShield/Filters/` with ETag support.
  - Trusted-Types-safe `.atDocumentStart` scriptlets pruning ad-pod JSON keys (`adPlacements`, `playerAds`, `adSlots`, `adBreakHeartbeatParams`), neutralizing `/youtubei/v1/player/ad_break` & `/pagead/`, removing Smart App Banners, and hiding intrusive upsell dialogs.
- **Native Liquid Glass UI (iOS, iPadOS, macOS):**
  - Full-screen `WKWebView` with persistent `WKWebsiteDataStore.default()` cookies and sessions.
  - Floating translucent glass bottom navigation pill (`Home · Search · Library · Downloads`) that dynamically switches to `Up next · Lyrics · Comments · Related` when the full Now Playing screen is open.
  - Floating glass mini-player pill positioned above the bottom navigation bar, plus a native full-screen `NowPlayingOverlayView` with ambient blurred album art, scrubber, and Liquid Glass transport controls (`shuffle`, `previous`, `play/pause`, `next`, `repeat`).
  - SPA navigation for Home and Search so active playback never stops when switching tabs or searching.
- **Background Audio & Lock Screen Controls:**
  - `AVAudioSession` (`.playback`) + `UIBackgroundModes: audio` on iOS/iPadOS.
  - Unified `MPNowPlayingInfoCenter` and `MPRemoteCommandCenter` routing for both web streams and local offline downloads (lock screen, Dynamic Island, Control Center, AirPods, and macOS media keys).
- **Single-JSON iCloud Drive Metadata Libraries (`Library` tab):**
  - Stores **metadata only** as `Music/<library_name>.json` (no audio bytes synced to iCloud).
  - Link any iCloud Drive `Music` folder (works with Family Sharing via Files) with automatic sync when opening the **Library** tab.
  - Triple-dot (`⋮`) song menu opens a floating glass overlay listing `Add to <library>` and `Create new library`.
  - Dynamic Apple SF Symbol per library based on title keywords, plus confirmation alerts before deleting any library, song, or local copy.
- **Local-Only Deduplicated Downloads (`Downloads` tab):**
  - Audio files are stored locally inside `Application Support/YTMusicShield/Downloads/` (or App Group container when available) with `isExcludedFromBackup = true` so they never sync to iCloud.
  - Deduplicated by canonical `song.id` (shared across multiple libraries with automatic reference-counted cleanup when removed from all libraries).
  - Sequential FIFO download queue supporting direct audio URLs and the self-hosted `backend/yt-audio-actor/` service.
  - Unified status indicator everywhere (Home, Search, Library, Downloads): **grey circle with a white tick** when downloaded locally, no tick otherwise.
  - Playing from **Downloads** sets `Up next` strictly to the downloaded songs in that same library.
- **watchOS Companion App (`WatchConnectivity`):**
  - 4 swipeable native screens:
    1. **Now Playing** — full-bleed song artwork background with Previous / Play-Pause / Next controls.
    2. **Home** — scrollable 2-column grid of song tiles.
    3. **Search** — keyboard/dictation search filtering local library tracks and dispatching searches to iPhone.
    4. **Library** — libraries and songs synced from iPhone's iCloud `Music` folder.
  - *Note:* Apple's `WatchConnectivity` (`WCSession`) supports pairing only between Apple Watch and iPhone (not iPadOS or macOS).

---

## Project Structure

```text
.
├── project.yml                      # XcodeGen project specification
├── YTMusicShield.xcodeproj          # Generated Xcode project (4 targets)
├── ARCHITECTURE_SPEC.md             # Phase 1 reconnaissance & architecture spec
├── Frameworks/
│   └── AdblockRust.xcframework      # Compiled universal adblock-rust framework
├── Rust/
│   └── adblock-bridge/              # Cargo crate & XCFramework build script
├── Shared/
│   ├── Assets.xcassets/             # Multi-platform AppIcon (iOS, macOS, watchOS)
│   ├── Downloads/                   # AudioDownloadService & ServerSettingsView
│   ├── Library/                     # Metadata libraries, Downloads, glass song menu
│   ├── ShieldEngine/                # AdblockRuleStore, updater, scriptlets
│   ├── WatchSync/                   # Shared WatchConnectivity models
│   └── WebPlayer/                   # WKWebView, MediaSessionBridge, Liquid Glass UI
├── Apps/
│   ├── iOS/                         # com.psr.ytmusic (embeds watchOS companion)
│   ├── iPadOS/                      # com.psr.ytmusic.ipad
│   ├── macOS/                       # com.psr.ytmusic.mac
│   └── watchOS/                     # com.psr.ytmusic.watchkitapp
└── backend/
    └── yt-audio-actor/              # Self-hosted FastAPI + yt-dlp + FFmpeg Docker server
```

---

## Requirements

- **macOS** with **Xcode 16+** (verified on Xcode 27.3, Swift 6 strict concurrency `complete`).
- **XcodeGen** (`brew install xcodegen`) — only needed if regenerating `YTMusicShield.xcodeproj` from `project.yml`.
- **Rust toolchain** (`rustup` + `aarch64-apple-ios`, `aarch64-apple-ios-sim`, `aarch64-apple-darwin`) — only needed if rebuilding `AdblockRust.xcframework`.
- **Docker** — optional, to run the self-hosted `backend/yt-audio-actor/` offline download backend.

---

## Build & Run

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

# Regenerate Xcode project (optional)
xcodegen generate

# iOS Simulator
xcodebuild -project YTMusicShield.xcodeproj -scheme YTMusicShield-iOS -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build

# iPadOS Simulator
xcodebuild -project YTMusicShield.xcodeproj -scheme YTMusicShield-iPadOS -destination "generic/platform=iOS Simulator" CODE_SIGNING_ALLOWED=NO build

# macOS native
xcodebuild -project YTMusicShield.xcodeproj -scheme YTMusicShield-macOS -destination "platform=macOS" CODE_SIGNING_ALLOWED=NO build

# watchOS Simulator
xcodebuild -project YTMusicShield.xcodeproj -scheme YTMusicShield-watchOS -destination "generic/platform=watchOS Simulator" CODE_SIGNING_ALLOWED=NO build
```

For physical devices, open `YTMusicShield.xcodeproj` in Xcode, select your Development Team under **Signing & Capabilities**, enable **Developer Mode** on the device, and run.

### Rebuild `AdblockRust.xcframework` (Optional)

```bash
./Rust/adblock-bridge/build-xcframework.sh
```

---

## Self-Hosted Offline Audio Backend (`backend/yt-audio-actor`)

> Intended strictly for user-permitted, royalty-free, or personal content workflows.

```bash
cd backend/yt-audio-actor
docker compose up --build -d
curl http://localhost:8000/health
```

In the app: open **Library** → tap the **gear icon** (`Server Settings`) → enter `http://<host-lan-ip>:8000` (and optional `X-API-Key`) → choose **M4A** or **MP3** → tap **Test Server Connection**.

See [backend/yt-audio-actor/README.md](backend/yt-audio-actor/README.md) for API endpoints and the weekly `yt-dlp` update cron job.
