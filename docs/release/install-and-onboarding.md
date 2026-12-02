# CofDeck install and onboarding

CofDeck runs as a paired local companion between your Mac (`/Applications/CofDeck.app`) and your Android device (`dist/CofDeck.apk`) over private LAN Wi-Fi with TLS leaf-certificate pinning. Do not enter provider credentials into CofDeck; Codex quota and sessions are read locally via the official Codex CLI.

## 1. Install and run on macOS

- **Already installed location:** `/Applications/CofDeck.app` (built via `./scripts/build-macos-app.sh` and ad-hoc signed).
- **First launch:** Open **CofDeck** from `/Applications/CofDeck.app` or Spotlight.
  - Because `CofDeck.app` is ad-hoc signed for local use (not notarized with an Apple Developer ID), if Gatekeeper prompts on another Mac, right-click `CofDeck.app` -> **Open** (or allow in System Settings -> Privacy & Security).
  - The Companion Window opens automatically on launch and adds a **CofDeck** icon to the Menu Bar. Closing the window hides it to the Menu Bar (`Open CofDeck Window` restores it).
  - You can enable **Launch at Login** inside the Companion Window's General settings (`SMAppService.mainApp`).

## 2. Install on Android

- **APK locations:**
  - Release (locally signed): `dist/CofDeck.apk`
  - Debug: `dist/CofDeck-debug.apk`
  - Checksums: `dist/SHA256SUMS.txt`
- **Install via ADB (USB debugging enabled):**
  ```bash
  ~/Library/Android/sdk/platform-tools/adb install -r dist/CofDeck.apk
  ```
- **Or install directly:** Copy `dist/CofDeck.apk` to your phone and open it to install.

## 3. Pair Android with Mac (Same Wi-Fi)

1. Ensure your Mac and Android phone are on the **same Wi-Fi network**.
2. On Mac, open **CofDeck Companion** -> **Connection** -> click **Start Pairing (120s)**.
   - Mac displays your **6-digit Pairing PIN**, **Wi-Fi Address**, and **TLS SHA-256 Fingerprint**.
3. On Android, tap **Pair**:
   - Android automatically scans your local Wi-Fi (Bonjour `_cofdeck._tcp` + port `8765` LAN scan) and lists available Macs under **Devices on Same Wi-Fi**.
   - Tap your Mac in the list — Android automatically fetches its **TLS SHA-256 Fingerprint**.
4. Confirm the fingerprint matches your Mac screen, tick the verification checkbox, enter the **6-digit Pairing PIN**, and tap **Confirm & Pair**.

## 4. Rebuild from source

- **macOS:** `./scripts/build-macos-app.sh`
- **Android:** `./scripts/build-android-apk.sh`
- **Known limitation:** Public distribution requires Apple Developer ID signing + notarization and a physical Android hardware qualification pass; USB transport, clipboard sync, remote trackpad, and plugins remain deferred.
