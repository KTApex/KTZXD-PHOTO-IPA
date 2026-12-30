# PocketBooks — Stealth Multi-Disguise Privacy Vault for iOS

A native **SwiftUI (iOS 16.4+)** stealth privacy suite that opens as a fully functional **Books**, **Calculator**, or **Notes** app with matching alternate app icons — and unlocks into a **Liquid Glass** AES-256-GCM encrypted media, AI, music, and document vault.

---

## Key Features

### 1. Multi-Disguise Outer Shells & Alternate App Icons
Switch both the outer disguise app and Home Screen icon from **Settings**:
| Disguise Shell | Functionality | How to Unlock Vault |
|---|---|---|
| **Books** (Default) | Working eBook reader with 4 classics + real `.pdf` & `.txt` book import (`PDFKit`) | Tap **`Reading Now`** 5 times, long-press the featured cover (`2.2s`), or search your secret code (default `#1234`) |
| **Calculator** | Working iOS-style dark Calculator | Tap `AC`, enter your **PIN**, then tap **`=`** (or long-press the top number display for `2s`) |
| **Notes** | Working Notes & Checklist app | Tap the **`Notes`** title 5 times or search your secret code |

### 2. Liquid Glass UI/UX & Floating Taskbar
- **Floating Liquid Glass Taskbar** with spring-animated glowing active pill (`Library`, `Albums`, `AI`, `Vault+`, `Backup`, `Settings`).
- **5 Live Liquid Accent Themes:** `Ocean`, `Aurora`, `Emerald`, `Amber`, `Rose` (adapts cleanly to Light & Dark Mode).
- **2-Column Liquid Glass Album Cover Cards** with live encrypted thumbnail previews and per-album lock badges.

### 3. 120fps Encrypted Photo & Video Vault
- **AES-256-GCM** (`CryptoKit`) + hardware-backed **iOS Keychain** (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), `isExcludedFromBackup = true`, `UIFileSharingEnabled = false`.
- **120fps Async Engine:** Bounded `NSCache` + off-main-thread `UIImage.preparingForDisplay()` decoding + adjacent fullscreen prefetching.
- **iPhone Photos Experience:** Years / Months / Days / All Photos switcher, bottom thumbnail scrubber, pinch + pan zoom, swipe-down dismiss, **Privacy Curtain** (one-tap blurred grid), **Side-by-Side Photo Compare**, Captions & `#tags` search, Filter pills & Sort, In-App Private Camera, EXIF/GPS stripping, SHA-256 duplicate skipping, Custom Albums with **Per-Album PIN Lock**, and **30-Day Recently Deleted**.
- **Slideshow:** Cross-Fade, Ken Burns, and Slide transitions; `2s / 4s / 6s` speed; Shuffle, Loop, and optional Date & Caption overlay.

### 4. Security & Anti-Tamper Controls
- **Dual-PIN Decoy Vault:** Set a secondary PIN that opens a completely isolated decoy gallery (with one-tap 6-wallpaper auto-populate) + optional Face ID decoupling.
- **Screen Recording & Screenshot Protection:** Auto-locks and logs when Screen Recording / AirPlay starts (`UIScreen.isCaptured`), and logs screenshots.
- **Intruder Selfie Capture:** Silently captures an encrypted front-camera photo after 2+ failed PIN entries.
- **Panic & Auto-Lock:** Auto-lock on background (with `.inactive` privacy cover), Inactivity Auto-Lock (`1m / 3m / 5m`), optional Shake-to-Lock & Flip Face-Down to Lock, brute-force cooldown, optional Self-Destruct wipe, and 12-word Recovery Phrase.

### 5. Dedicated Offline Private AI (`llama.cpp` Apple Metal)
- **Device Hardware Auto-Selector:** Reads your iPhone's RAM, chip model, CPU cores, and free storage to recommend the safest, fastest GGUF quantization tier.
- **Curated & Custom GGUF Models:** Download curated `1B–3B Q4_K_M` models directly, paste any direct Hugging Face `.gguf` URL, or import local `.gguf` files from iPhone Files.
- **100% Offline Metal Inference:** Live token streaming (multi-byte UTF-8 / Sinhala / Emoji safe), custom System Prompt, Temperature control, and automatic RAM unload when the vault locks.

### 6. Vault+ Privacy Suite
- **Offline Encrypted Music Vault:** Import `.mp3`, `.m4a`, `.wav`, `.flac`, `.aac` (via Files or Wi-Fi Transfer) into AES-256 storage with custom Playlists, Shuffle, Repeat (`Off/All/One`), Seek bar, Sleep Timer, and **Screen-Off Background Play + Lock Screen / AirPods controls**.
- **Embedded YouTube Music (`music.youtube.com`):** Sign into your account with screen-off background playback enabled.
- **Private Calendar & Yearly Reminders:** Schedule encrypted Birthdays, Anniversaries, Bills, and Events with **Repeat Every Year**, **1 Week Before**, **1 Day Before**, and **On-Day** local notifications + Stealth Lock-Screen Alert toggle + 5-second Test Notification.
- **Private Media Downloader & Browser Grabber:** Direct encrypted downloads (TikTok No-Watermark HD, HTML5/MP4 extractor, optional Cobalt API endpoint) + live `<video>` stream grabber inside the **Zero-Trace Private Browser** (`WKWebsiteDataStore.nonPersistent()`).
- **Encrypted Notes, PDFs (`PDFKit`), Voice Memos & Private Contacts:** Full AES-256 storage with in-memory PDF viewing and hidden phonebook (Call / SMS / WhatsApp).

### 7. Disk-Streaming Backup, Wi-Fi Transfer & Cleaner
- **Disk-Streaming Encrypted `.zip` Backup & Restore:** `FileHandle`-streamed PKZIP archive with PBKDF2 + AES-256-GCM encryption and SHA-256 duplicate skipping (safe for multi-GB libraries).
- **Wi-Fi Local Transfer (PC ↔ iPhone):** Built-in offline LAN HTTP server (`NWListener`) with 4-digit session PIN for browser drag-and-drop uploads and ZIP backup downloads.
- **WebDAV / NAS Sync:** Direct encrypted `.zip` `PUT` upload to Nextcloud, Synology, or custom WebDAV servers.
- **Storage Cleaner & HEVC Compression:** One-tap `1080p HEVC` video compression (saves 60–75% space), largest-media list, and orphan `.enc` integrity sweeper.

---

## Build Unsigned `.ipa` via GitHub Actions

1. Push to `main` (or trigger **Build Unsigned IPA** manually from the **Actions** tab).
2. GitHub Actions automatically downloads `llama.cpp` (`b13791`) `llama.xcframework`, generates `PocketBooks.xcodeproj` via XcodeGen, compiles an unsigned `arm64` Release `.app`, and packages `PocketBooks-unsigned.ipa`.
3. Download **`PocketBooks-unsigned-ipa`** from the workflow run's **Artifacts** section and unzip it.
4. Sideload `PocketBooks-unsigned.ipa` onto your iPhone using **Sideloadly**, **AltStore**, **SideStore**, or **TrollStore**.

---

## First-Time Setup
1. Open the installed **Books** app.
2. Tap **`Reading Now`** **5 times** (or open **Search** and enter `#1234`) to launch the **3-Step Private Library Setup Wizard**.
3. Set your **4–6 digit PIN**, **Secret Search Code**, and save your **12-word Recovery Phrase**.
