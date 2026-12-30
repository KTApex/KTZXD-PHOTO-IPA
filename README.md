<p align="center">
  <img src="docs/pocketbooks-showcase.jpg" alt="PocketBooks — Stealth Multi-Disguise Privacy Vault for iOS" width="100%" />
</p>

<h1 align="center">PocketBooks</h1>

<p align="center">
  <strong>Stealth Multi-Disguise Privacy Vault • Liquid Glass UI • Offline <code>llama.cpp</code> Metal AI • Encrypted Music &amp; Media Suite for iOS</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/iOS-16.4%2B-0A84FF?style=flat-square&logo=apple&logoColor=white" alt="iOS 16.4+" />
  <img src="https://img.shields.io/badge/SwiftUI-Native-F05138?style=flat-square&logo=swift&logoColor=white" alt="SwiftUI" />
  <img src="https://img.shields.io/badge/Encryption-AES--256--GCM-30D158?style=flat-square" alt="AES-256-GCM" />
  <img src="https://img.shields.io/badge/Offline%20AI-llama.cpp%20Metal-BF5AF2?style=flat-square" alt="llama.cpp Metal" />
  <img src="https://img.shields.io/badge/CI-Unsigned%20IPA-24292F?style=flat-square&logo=githubactions&logoColor=white" alt="GitHub Actions IPA" />
</p>

---

## Complete Feature Overview

### 1. Multi-Disguise Outer Shells & Alternate App Icons
PocketBooks launches as a completely ordinary, fully working utility app — never hinting at a hidden vault. Switch both the outer disguise app **and** Home Screen icon anytime from **Settings**:

| Disguise Shell | Real Functionality | How to Unlock Vault |
|---|---|---|
| **Books** *(Default)* | Working eBook reader with 4 preloaded classics + real `.pdf` & `.txt` book import (`PDFKit` & customizable reader themes) | Tap **`Reading Now`** 5 times, long-press the featured book cover (`2.2s`), or search your secret code (default `#1234`, zero search history) |
| **Calculator** | Working dark iOS-style Calculator with exact 4-column layout | Tap `AC`, enter your **PIN**, then tap **`=`** (or long-press the top number display for `2s`) |
| **Notes** | Working iOS Notes & Checklist app with persistent notes | Tap the **`Notes`** title 5 times or search your secret code |

---

### 2. Liquid Glass UI/UX & Floating Taskbar
- **Floating Liquid Glass Taskbar:** Translucent frosted-glass capsule dock with specular rim highlights, soft haptics, and spring-animated glowing active pill (`Library`, `Albums`, `AI`, `Vault+`, `Backup`, `Settings`).
- **5 Live Liquid Accent Themes:** `Ocean`, `Aurora`, `Emerald`, `Amber`, and `Rose` — dynamically adapts to both Light & Dark Mode.
- **2-Column Liquid Glass Album Cover Cards:** Live encrypted thumbnail covers, item counts, and padlock badges for individually locked albums.

---

### 3. 120fps Encrypted Photo & Video Vault
- **Zero-Leak Storage:** Every photo, video, thumbnail, note, PDF, audio track, and contact is encrypted with **AES-256-GCM** (`CryptoKit`) using a 256-bit master key stored in **iOS Keychain** (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), with `isExcludedFromBackup = true` and `UIFileSharingEnabled = false`.
- **120fps ProMotion Performance:** Bounded `NSCache` (thumbs + full-res), GeometryReader-free `LazyVGrid` cells, background `Task.detached` decryption + `UIImage.preparingForDisplay()` pre-decoding, and adjacent fullscreen prefetching.
- **iPhone Photos Experience:**
  - `Years` / `Months` / `Days` / `All Photos` timeline switcher
  - Fullscreen viewer with horizontal swipe, pinch + pan zoom, double-tap zoom, swipe-down dismiss, and iPhone Photos-style **bottom thumbnail scrubber**
  - Unobstructed native `VideoPlayer` scrubbing (auto-hides photo strip on videos + auto-wipes temp files on dismiss)
  - **Privacy Curtain:** One-tap eye button blurs all grid thumbnails for safe browsing in public
  - **Side-by-Side Photo Compare:** Select any 2 photos to compare side-by-side
  - **Captions, `#tags`, Filter Pills & Sort:** Edit captions/tags in Details (`ⓘ`), search by filename/caption/`#tag`/date, filter by `All / Photos / Videos / Favorites`, sort by `Newest / Oldest / Largest`
  - **In-App Private Camera:** Captures photos directly into encrypted storage without touching iPhone Photos
  - **Batch Import & Unhide:** Multi-select `PhotosPicker` import (with optional delete-originals prompt), EXIF/GPS stripping, SHA-256 duplicate skipping, and one-tap **Unhide (`↑`)** back to iPhone Photos
  - **Custom Albums, Per-Album PIN Lock & 30-Day Recently Deleted:** Long-press any album card to lock it with its own PIN; deleted items stay in 30-day trash before permanent destruction
- **Slideshow:** `Cross-Fade`, `Ken Burns`, and `Slide` transitions; `2s / 4s / 6s` speed; Shuffle, Loop, optional Date & Caption overlay, and 100% in-memory decryption.

---

### 4. Dedicated Offline Private AI (`llama.cpp` Apple Metal)
Accessible directly from the **`AI`** tab on the floating Liquid Glass Taskbar:
- **Device Hardware Auto-Selector:** Reads your iPhone's physical RAM, chip model (`hw.machine`), CPU core count, and free storage to recommend the safest, fastest GGUF model tier.
- **Curated & Custom GGUF Models:** One-tap download for curated `1B–3B Q4_K_M` models (`Qwen 2.5`, `Llama 3.2`), paste any direct Hugging Face `.gguf` URL, or import local `.gguf` files from iPhone Files.
- **100% Offline Metal Inference:** Live token streaming (UTF-8 multi-byte / Sinhala / Emoji safe), custom System Prompt, Temperature slider, Stop Generation, and automatic RAM unload when the vault locks.

---

### 5. Vault+ Privacy Suite
- **Offline Encrypted Music Vault:** Import `.mp3`, `.m4a`, `.wav`, `.flac`, `.aac` (from iPhone Files or Wi-Fi Transfer) into AES-256 storage with automatic ID3 Title/Artist/Duration metadata, **Custom Playlists**, **Shuffle**, **Repeat (`Off / All / One`)**, **Seek Bar**, **Sleep Timer (`15m / 30m / 60m`)**, and **Screen-Off Background Play + Lock Screen / AirPods Controls** (`UIBackgroundModes: audio`, `MPNowPlayingInfoCenter`, `MPRemoteCommandCenter`).
- **Embedded YouTube Music (`music.youtube.com`):** Sign into your own YT Music account with page-visibility background playback enabled.
- **Private Calendar & Yearly Birthday Reminders:** Graphical calendar with `Birthday 🎂`, `Anniversary ❤️`, `Reminder 🔔`, and `Bill 💳` categories, **Repeat Every Year**, **1 Week Before**, **1 Day Before**, and **On-Day** local notifications, live `In Xd` countdown badges, **Stealth Lock-Screen Alert** toggle, and a **5-Second Test Notification** button.
- **Private Media Downloader & Live Browser Grabber:** Direct encrypted downloads into the Vault Library (TikTok No-Watermark HD, universal HTML5/MP4 extractor, optional Cobalt API endpoint) + live `<video>` stream **`Grab Media`** sniffer inside the **Zero-Trace Private Browser** (`WKWebsiteDataStore.nonPersistent()`).
- **Encrypted Notes & PDF Vault:** Pin/edit/search encrypted notes and view encrypted PDFs 100% in memory via `PDFKit` (zero temp files).
- **Encrypted Voice Memos:** Built-in `AVAudioRecorder` + encrypted playback with automatic temp-file wipe.
- **Private Contacts Vault:** Hidden phonebook completely separate from iOS Contacts with one-tap **Call**, **SMS**, and **WhatsApp** actions.

---

### 6. Security & Anti-Tamper Controls
- **Dual-PIN Decoy Vault:** Secondary PIN opens an isolated decoy gallery (with one-tap 6-wallpaper auto-populate) + Face ID decoupling so Face ID never bypasses Decoy Mode.
- **Intruder Selfie Capture:** Silently captures an encrypted front-camera photo after 2+ failed PIN attempts and logs it in **Security & Break-in Log**.
- **Screen Recording & Screenshot Protection:** Instantly locks back to the disguise shell and logs an event if Screen Recording / AirPlay starts (`UIScreen.isCaptured`), and logs screenshots.
- **Smart Auto-Lock & Panic Triggers:** Non-locking privacy cover on `.inactive` (system popups never kick you out), full lock on `.background`, configurable **Inactivity Auto-Lock** (`Off / 1m / 3m / 5m`), opt-in **Shake-to-Lock** & **Flip Face-Down to Lock**, brute-force cooldown, optional **Self-Destruct** wipe, and **12-Word Recovery Phrase**.

---

### 7. Disk-Streaming Backup, Wi-Fi Transfer & Storage Cleaner
- **Disk-Streaming Encrypted `.zip` Backup & Restore:** Pure-Swift `FileHandle`-streamed PKZIP archive with PBKDF2 + AES-256-GCM encryption (safe for multi-GB libraries) and SHA-256 duplicate-checked restore via native iOS `UIDocumentPickerViewController`.
- **Wi-Fi Local Transfer (PC ↔ iPhone):** Built-in offline LAN HTTP server (`NWListener`) with random 4-digit session PIN for PC browser drag-and-drop uploads (photos, videos, audio, PDFs) and direct encrypted ZIP backup downloads.
- **WebDAV / NAS Sync:** One-tap encrypted `.zip` `PUT` upload to Nextcloud, Synology, or any custom WebDAV server.
- **Storage Cleaner & HEVC Compression:** Top largest media view, one-tap **1080p HEVC** video compression (`AVAssetExportSession`, saves 60–75% space), and vault integrity / orphan `.enc` file sweeper.

---

## Build Unsigned `.ipa` via GitHub Actions

1. Push to `main` (or trigger **Build Unsigned IPA** from the **Actions** tab).
2. The workflow downloads `llama.cpp` (`b13791`) `llama.xcframework`, generates `PocketBooks.xcodeproj` with XcodeGen, compiles an unsigned `arm64` Release `.app`, and packages `PocketBooks-unsigned.ipa`.
3. Open the completed run in **Actions → Artifacts → `PocketBooks-unsigned-ipa`**, download, and unzip it.
4. Install `PocketBooks-unsigned.ipa` on your iPhone using **Sideloadly**, **AltStore**, **SideStore**, or **TrollStore**.

---

## First-Time Setup
1. Launch **Books** on your iPhone.
2. Tap **`Reading Now`** **5 times** (or open **Search** and enter `#1234`) to launch the **3-Step Private Library Setup Wizard**.
3. Configure your **4–6 digit PIN**, **Secret Search Code**, and securely write down your **12-word Recovery Phrase**.
