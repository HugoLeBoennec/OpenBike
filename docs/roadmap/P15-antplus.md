---
phase: P15
title: ANT+ — desktop USB stick and Android
status: NOT_STARTED
depends_on: [P8]
validation:
  - flutter analyze
  - flutter test
---

# P15 — ANT+ on desktop and Android

## Context

P8 wrote a full ANT+ FE-C stack for desktop and left shipping it as a
stretch. As of build 9 **no released build can use ANT+**:

- **Desktop:** `AntDevicePlugin` is registered on macOS/Windows/Linux, but
  `LibusbBackend` opens `libusb-1.0.dylib` / `.dll` / `.so.0` by name and no
  build bundles it. The build 9 Mac app's `Contents/Frameworks` has no
  libusb, and `tool/windows/build_windows.ps1` copies none. So registration
  fails and is skipped with a log line. The stack has never run against a
  real stick and trainer.
- **Android:** there is no ANT+ code. A rider who has Garmin's **ANT+ Plugins
  Service** installed and an ANT+ USB-C stick plugged in gets nothing:
  OpenBike never calls the service and never opens the stick.

The goal is ANT+ trainer control (FE-C) on desktop with a USB stick and on
Android through the ANT services most Android ANT+ users already have, then
saying so truthfully in [P14](P14-compatibility-guide.md)'s guide and on the
Records page.

## What exists (checked 2026-12-03)

In this repo:

- `lib/infrastructure/ant/`: message framing, channel set-up, FE-C pages
  16/25/48–51, control, `AntFecTrainerAdapter`, `AntUsbTransport` over the
  `UsbBackend` interface, and `LibusbBackend` (`dart:ffi`), which hard-codes
  interface 0 and bulk endpoints `0x81`/`0x01`. It accepts sticks with vendor
  `0x0FCF` and product `0x1008` (ANTUSB2) or `0x1009` (ANTUSB-m).
  Protocol tests are in `test/ant/`.
- It covers FE-C (trainers) only; there are no ANT+ heart-rate, power or
  speed/cadence profiles.
- The macOS entitlements already include the sandbox and
  `com.apple.security.device.usb`.
- **The ANT+ network key is hard-coded in
  `lib/infrastructure/ant/ant_constants.dart`, and this repo is public.**
  See decision 1.

Outside (from the SDK repo and store listings):

- `github.com/ant-wireless/ANT-Android-SDKs`: ANT SDK v.C.B7 and ANT+ SDK
  v.P.B7 (plugin library `antpluginlib_3-9-0.aar`), both 5 June 2023; the
  repo was last pushed 2023-06-26.
- Android needs three of Garmin's apps from Google Play:
  - **ANT Radio Service**, the driver;
  - **ANT USB Service**, for a stick on USB host / OTG; it has had no release
    since 1.6.2 (2023), and AppBrain lists it as no longer maintained;
  - **ANT+ Plugins Service**, which decodes ANT+ profiles and lets several
    apps share one sensor.
- The plugin library controls trainers. The SDK's Plugin Sampler calls
  `AntPlusFitnessEquipmentPcc.requestNewOpenAccess(...)` and then, on
  `getTrainerMethods()`: `requestSetTargetPower`,
  `requestSetTrackResistance` (grade, rolling resistance),
  `requestSetBasicResistance` and `requestSetWindResistance`. Elsewhere on
  the PCC it calls `requestSetUserConfiguration`,
  `subscribeCapabilitiesEvent`, `subscribeCommandStatusEvent` and the
  calibration events. Its comments say to read capabilities before sending
  control. One comment labels the target power as "42.25%", so check the
  unit (watts or percent) in the Javadoc.
- The sample code's license (ANT+ Shared Source License) prohibits
  **redistributing source code that contains the ANT+ network key** and
  reverse-engineering the binaries.
- A search snippet from ANT's developer site says the ANT+ membership and
  certification programmes ended on 30 June 2025. The site refuses
  automated fetches, so confirm it in a browser, including what it means for
  the key and the SDK's terms.

## Decisions to make (maintainer)

1. **The network key.** Take it out of the public source:
   - **(a) Recommended:** read it at build time:
     `String.fromEnvironment('ANT_PLUS_NETWORK_KEY')`. Store builds pass it
     with `--dart-define-from-file` from a gitignored file, and the desktop
     ANT+ plugin isn't registered when it's absent.
   - **(b)** Keep it in `openbike_private_plugins`, which doesn't exist yet.

   Either way it stays in old commits, which tags point at. Rewriting public,
   tagged history isn't proposed. Android route A below doesn't need the key
   at all, because the Plugins Service holds it.
2. **Android route.**
   - **A, recommended first:** go through the ANT+ Plugins Service with
     Garmin's plugin library. It works with exactly the setup above (a
     USB-C stick via ANT USB Service, or a phone's built-in ANT radio). It
     shares the trainer with other ANT apps and doesn't need our key. The
     same library also covers heart rate, power and speed/cadence.
     *Risk:* the services have been unmaintained since 2023 and the ANT+
     programme has ended, so a future Android release could break them, with
     no fix coming.
   - **B, fallback:** open the stick directly over Android USB host and
     reuse our Dart FE-C stack. This needs the key, works with sticks only,
     and fights ANT USB Service for the stick when that's installed.
3. **Where the plugin library goes.** It's a binary `.aar` under Garmin's
   terms. Read its licence (thisisant.com/swlicenses) before adding it to
   this public repo. If it can't go here, the Android ANT+ plugin lives in
   `openbike_private_plugins` behind the existing `extraDevicePlugins()`
   seam (`lib/plugins/private_registration.dart`).
4. **Scope.** Trainers (FE-C) first on both platforms. On Android, sensors
   come nearly free through route A, so include them if cheap. Desktop
   sensors (ANT+ heart rate, power, speed/cadence pages) come later.
5. **libusb on the Mac App Store.** libusb is LGPL-2.1, dynamically linked
   from inside a signed, sandboxed app. Confirm that the licence notice plus a
   source link is enough. If it isn't, replace libusb on macOS with a small
   IOKit backend behind the same `UsbBackend` interface.

## Tasks

### A. Network key out of the public source
- [ ] Replace the constant in `ant_constants.dart` with a key parsed from
      `String.fromEnvironment('ANT_PLUS_NETWORK_KEY')` (hex), checked at
      start-up. If it's missing, skip `AntDevicePlugin` registration with a
      log line, like a missing libusb today. Tests inject a dummy key.
- [ ] Store build commands (the macOS/iOS/Android steps in
      `docs/release/`, `docs/release/windows-build.md`,
      `tool/windows/build_windows.ps1`) pass the define from a gitignored
      file.
- [ ] CI check, like the existing Records/OpenCoach grep: the key's bytes
      appear nowhere under `lib/` or `test/`.
- [ ] **Accept:** `flutter analyze`, `flutter test`; a build without the
      define starts and simply has no ANT+.

### B. Desktop: ship libusb
- [ ] **macOS:**
  - Build a universal (arm64 + x86_64) `libusb-1.0.dylib` from a tagged
    libusb release.
  - Embed it in `Contents/Frameworks` with a Copy Files phase, install name
    `@rpath/libusb-1.0.dylib`, signed with the app at export.
  - Make `LibusbBindings` fall back to the bundle's Frameworks path if the
    bare name doesn't load.
  - Add the licence text and a source link to the app's licences page.
  - **Accept:** `lipo -archs` lists both architectures; the exported `.pkg`
    passes App Store validation; in the sandboxed app, `libusb_init`
    succeeds and the stick enumerates.
- [ ] **Windows:**
  - Put `libusb-1.0.dll` (x64; arm64 if built on ARM) next to
    `open_bike.exe` via `windows/CMakeLists.txt`.
  - Make `build_windows.ps1` include it and its licence in the zip and MSIX.
- [ ] **Windows driver:** find which driver Windows 10/11 binds to an
      ANTUSB2 and an ANTUSB-m out of the box, and whether libusb can open
      it. If it needs WinUSB, choose between telling users how (Zadig) and
      shipping an INF.
      **Accept:** the result written up from a real stick.
- [ ] **Linux** (best-effort): document a udev rule for `0fcf:1008` and
      `0fcf:1009`.
- [ ] **Stick in use:** when another app (Zwift, Garmin Express) holds the
      stick, claiming the interface fails. Show "ANT+ stick in use by another
      app" instead of an empty scan.
      **Accept:** unit test with a mock `UsbBackend` that returns busy.

### C. Desktop hardware QA `[HW]`
- [ ] An ANTUSB2 and an ANTUSB-m on macOS (Apple silicon; Intel if one is
      available) and Windows 11, with an FE-C trainer:
  - scan finds the trainer;
  - ERG holds the target;
  - route simulation changes resistance with grade;
  - the ride records and exports to `.fit`;
  - unplugging and replugging the stick mid-ride reconnects.

### D. Android, route A (ANT+ Plugins Service)
- [ ] Licence check on `antpluginlib` 3.9.0, then pick its home (decision 3).
- [ ] **Kotlin side**, behind a MethodChannel and an EventChannel:
  - `AntPlusFitnessEquipmentPcc.requestNewOpenAccess`, using the service's
    own device search and picker;
  - subscribe to the general FE data and the trainer's power, speed and
    cadence;
  - read capabilities, then send `requestSetTargetPower` (ERG),
    `requestSetTrackResistance` (grade, rolling resistance) for route
    simulation, and `requestSetUserConfiguration` (rider and bike weight);
  - release the PCC handle when the ride ends.
  - Check units and result codes in the plugin Javadoc.
- [ ] **Missing services:** when access fails because a dependency isn't
      installed (the plugin library reports which package is missing), say
      which Garmin app to install and link its Play listing. Don't scan
      silently.
- [ ] **Manifest:** a `<queries>` entry for each ANT service package OpenBike
      binds to (Android 11+ package visibility).
- [ ] **Dart side:** an Android ANT+ `DevicePlugin` (`scan`, `connect`,
      `canHandle`) and a `TrainerPort` adapter in the style of
      `AntFecTrainerAdapter`. Register it on Android only, through
      `extraDevicePlugins()` if it lives in the private package.
- [ ] **Optional:** heart-rate, bike power and speed/cadence PCCs mapped to
      the existing roles.
- [ ] **Accept:** unit tests against a fake channel; `flutter analyze`,
      `flutter test`.

### E. Android hardware QA `[HW]`
- [ ] **Main setup:** a phone with USB-C OTG and an ANTUSB-m or ANTUSB2, plus
      ANT Radio Service, ANT USB Service and ANT+ Plugins Service installed:
      scan, ERG, route simulation, record, export. Test on Android 14 or
      later and on Android 11 or earlier.
- [ ] Another ANT app connected to the same trainer at the same time.
- [ ] Each service missing in turn shows the install prompt.

### F. Say it truthfully
- [ ] For each platform whose build passed C or E, and only those, add ANT+
      rows to the P14 guide and ANT+ to that platform's spec on the Records
      download page.
- [ ] Records privacy page: route A hands the radio to Garmin's ANT services
      on the phone. Find out what those services send, if anything, and
      describe it.

### Fallback: Android route B (direct USB host)
If the ANT services stop working on current Android:

- Write a Kotlin `UsbBackend` on `android.hardware.usb` (`UsbManager`
  permission, `claimInterface(0)`, bulk transfers on `0x81` and `0x01`),
  driven by the existing Dart stack.
- Add a `USB_DEVICE_ATTACHED` filter for `0fcf:1008` and `0fcf:1009`.
- It needs the key (task A).
- Only one app can claim the stick, so with ANT USB Service installed the
  rider has to pick OpenBike when Android asks.

## Validation

```bash
flutter analyze && flutter test
```

### Pending hardware QA `[HW]`
Sections C and E.

## Definition of done

Frontmatter `status: DONE`. A, B, D and F ticked. C and E run on real
hardware, or recorded here as pending with the reason. The guide and the
Records page updated for each platform that passed. README status board
updated.
