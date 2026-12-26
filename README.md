# PocketBooks — Stealth Books Shell + Encrypted iPhone Photos Vault

A zero-dependency native iOS (SwiftUI, iOS 16+) application that launches as a functional **Books** eReader decoy shell and unlocks into an **iPhone Photos-style encrypted vault** with Slideshow and Local Encrypted ZIP Backup.

## Features
- **Decoy Shell (Books Reader):** Functional eBook reader (`Home`, `Library`, `Collections`, `Search`) with 4 preloaded classics, font size controls, Light/Sepia/Dark themes, and bookmarks.
- **Secret Triggers:**
  - Tap **Reading Now** 5 times (or long-press the featured book cover for ~2.2s) to open setup / passcode unlock.
  - Type your secret search code (default `#1234` on first run) into the **Search** tab — zero search history saved.
- **Encrypted Vault (iPhone Photos Style):**
  - AES-256-GCM encryption (`CryptoKit`) with Keychain-stored 256-bit master key (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`), `isExcludedFromBackup = true`, and `UIFileSharingEnabled = false`.
  - Years / Months / Days / All Photos grid, encrypted 320px thumbnail cache, pinch-to-zoom viewer, video playback (auto-wipes temp files), Private Camera, Custom Albums, Favorites, and 30-day Recently Deleted.
  - Optional EXIF/GPS stripping on import, SHA-256 duplicate skipping, Face ID, auto-lock on background (app switcher always shows Books), shake-to-lock, brute-force cooldown, break-in attempt log, 12-word recovery phrase, and optional self-destruct.
- **Slideshow:** Cross-Fade, Ken Burns, and Slide transitions; 2s / 4s / 6s speed; Shuffle & Loop; 100% in-memory decryption.
- **Local Encrypted ZIP Backup:** Pure-Swift standard `.zip` export with PBKDF2 + AES-256-GCM encrypted contents and SHA-256 duplicate-checked restore via iOS Files.

## Build Unsigned `.ipa` on GitHub Actions
1. Push this repository to GitHub (`main` branch).
2. Open the **Actions** tab and run **Build Unsigned IPA** (runs automatically on push to `main`).
3. Download `PocketBooks-unsigned-ipa` from the workflow **Artifacts**.
4. Install `PocketBooks-unsigned.ipa` on your iPhone using **Sideloadly**, **AltStore**, **SideStore**, or **TrollStore**.
