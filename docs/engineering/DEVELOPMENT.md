# Cashflow Development Guide

Engineering manual for setting up, building, testing, and debugging Cashflow.

---

## Local Setup

### Prerequisites
- Flutter SDK (3.x or higher)
- Android SDK / Android Studio (for Android build and emulator support)
- Xcode (for macOS and iOS targets)

Verify toolchains and connected devices:

```bash
flutter doctor
flutter devices
```

Install Dart and Flutter dependencies:

```bash
flutter pub get
```

---

## Common Development Commands

### Running the App
Run on default detected device:
```bash
flutter run
```

Run on a specific device or target:
```bash
flutter run -d chrome
flutter run -d emulator-5554
flutter run -d ios
flutter run -d macos
flutter run -d <wireless-device-id> # e.g. adb-RZCX127ARVK-Q5g91b._adb-tls-connect._tcp
```

Run with Play Store version of coffee (Google Play Billing tip jar):
```bash
flutter run --dart-define=ENABLE_EXTERNAL_DONATIONS=false
```

Run with Buy Me a Coffee version (external donations - default in debug):
```bash
flutter run --dart-define=ENABLE_EXTERNAL_DONATIONS=true
```

### Static Analysis & Formatting
Format code according to project rules:
```bash
dart format lib test
```

Execute static lint analysis:
```bash
flutter analyze
```

### Running Automated Tests
Run all unit and widget tests (runs in parallel via in-memory SQLite):
```bash
flutter test
```

Run a specific test file:
```bash
flutter test test/screens/dashboard_screen_test.dart
```

### Git Quality Hooks
Repository invariants are enforced via git hooks: `pre-commit` performs fast local verification (secrets, formatting, static analysis, script compilation):
```bash
git config core.hooksPath .githooks
chmod +x .githooks/pre-commit
```

---

## Android Emulator Workflow

List configured Android Virtual Devices (AVDs):
```bash
flutter emulators
```

Launch an emulator:
```bash
flutter emulators --launch <emulator-id>
```

Verify connection:
```bash
flutter devices
adb devices
```

Run Cashflow on `emulator-5554`:
```bash
flutter run -d emulator-5554
```

### Terminal Hot Reload Controls
While `flutter run` is active in your terminal:
- Press `r` for **hot reload** (preserves state, updates widget tree).
- Press `R` for **hot restart** (resets state, restarts application).
- Press `q` to terminate the debug session.

---

## Android Wireless Debugging Workflow

Run and debug Cashflow on a physical Android device over local Wi-Fi without a USB cable:

### 1. Enable Wireless Debugging on Device
1. Enable **Developer Options**: Go to **Settings → About Phone → Software Information** and tap **Build Number** 7 times.
2. Go to **Settings → Developer Options → Wireless debugging** and toggle it **ON**.
3. Confirm connection to the same local Wi-Fi network as your development machine.

### 2. Connect via ADB
Pair device (first-time setup only):
```bash
adb pair <ip-address>:<port> <pairing-code>
```

Connect via ADB (if not auto-connected via mDNS TLS):
```bash
adb connect <ip-address>:<port>
```

Verify connected devices:
```bash
flutter devices
# or
adb devices
```

### 3. Run Cashflow on Wireless Target
Launch app on detected wireless device:
```bash
flutter run -d <wireless-device-id>

# Example:
flutter run -d adb-RZCX127ARVK-Q5g91b._adb-tls-connect._tcp
```

### 4. Interactive Development Controls
While `flutter run` is active in your terminal:
- Press `r` for **hot reload** (preserves state, updates widget tree).
- Press `R` for **hot restart** (resets state, restarts application).
- Press `q` to terminate the debug session.

---

## Screenshot Automation

The repository provides automated screenshot generation driven by Flutter integration tests:

```bash
export ANDROID_HOME="$HOME/Library/Android/sdk"
export PATH="$ANDROID_HOME/emulator:$ANDROID_HOME/platform-tools:$PATH"
adb shell pm clear com.vyavahareyash.cashflow >/dev/null
node scripts/capture_screenshots.mjs
```

Screenshots are saved directly to `screenshots/`.

---

## Agent Evidence Loop

Agents prove each ticket on the emulator with the [verify-ticket](../../.agents/skills/verify-ticket/SKILL.md) skill. The skill:

1. Drives the app by accessibility label using `scripts/adb_ui.sh`.
2. Takes a screenshot for each acceptance criterion.
3. Has a separate reviewer agent judge the screenshots and write `evidence/<ticket>/REPORT.md`, which goes in the PR.

Requirements:

- `emulator-5554` must be running (`emulator -avd Pixel_10a`).
- `adb` and `emulator` must be allowed in your shell allowlist.

`evidence/` is gitignored and never leaves the machine. Running it resets the app data on the emulator.

Reset the emulator to demo data with `./scripts/verify_reset.sh`. Self-check for the helper (no device needed): `./scripts/test_adb_ui.sh`. Navigation notes that agents learn as they go are kept in `.agents/skills/verify-ticket/NAVIGATION.md`.

---

## Testing Guidelines & Pitfall Prevention

Follow these rules to prevent test deadlocks or flaky failures:

1. **In-Memory SQLite testing**: Tests run `sqflite_common_ffi` using `inMemoryDatabasePath` so they can run concurrently without file lock errors.
2. **No async database I/O in `testWidgets`**:
   `testWidgets` runs inside a `fakeAsync` zone. Performing SQLite file operations inside `testWidgets` deadlocks. Place database logic and queries inside standard `test(...)` blocks, and test UI rendering using in-memory model instances and `await tester.pump()`.
3. **Avoid unbounded `pumpAndSettle()`**:
   Screens with animated transitions, looping timers, or continuous streams will cause `pumpAndSettle()` to timeout. Use bounded pumps:
   ```dart
   await tester.pump();
   await tester.pump(const Duration(milliseconds: 100));
   ```
4. **Database cleanup isolation**:
   Ensure every test database file is deleted in both `setUp` and `tearDown` hooks.
5. **Form Field Conventions**:
   Use `initialValue` instead of deprecated `value` on `DropdownButtonFormField`.

---

## Release Builds

### Google Play Store (Android App Bundle)
Google Play Store requires production releases packaged as an Android App Bundle (`.aab`):

```bash
# Standard Play Store App Bundle (.aab)
flutter build appbundle --release

# With specific semantic version and build number:
flutter build appbundle --release --build-name=1.0.0 --build-number=1

# Output artifact location:
# build/app/outputs/bundle/release/app-release.aab
```

### Desktop Targets & Native Installers

Run locally during development:
```bash
flutter run -d macos
flutter run -d windows
flutter run -d linux
```

Automated desktop build & installer packaging script:
```bash
./scripts/build_desktop.sh
```

Manual release commands by platform:
```bash
# macOS App & DMG Disk Image (modern diskutil syntax)
flutter build macos --release
mkdir -p dmg-source && cp -r build/macos/Build/Products/Release/cashflow.app dmg-source/
ln -sf /Applications dmg-source/Applications
diskutil image create from --format UDZO --volumeName "Cashflow" dmg-source "cashflow-macos.dmg"
# (or fallback on older macOS: hdiutil create -volname "Cashflow" -srcfolder dmg-source -ov -format UDZO "cashflow-macos.dmg")

# Windows Executable & Inno Setup Wizard
flutter build windows --release
iscc /DMyAppVersion=4.13.0 windows/installer/cashflow.iss
# Generates windows/installer/Output/cashflow-windows-x64-setup.exe

# Linux Bundle & Debian Package
flutter build linux --release
# Generates cashflow-linux-x64.tar.gz and cashflow-linux-amd64.deb via ./scripts/build_desktop.sh
```

### Other Platform Targets

```bash
# Android APK (direct sideloading / offline installation)
flutter build apk --release

# Web
flutter build web --release

# iOS
flutter build ios --release
```
