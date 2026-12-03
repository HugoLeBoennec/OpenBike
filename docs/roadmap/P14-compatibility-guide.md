---
phase: P14
title: Trainer and sensor compatibility guide
status: NOT_STARTED
depends_on: [P9]
validation:
  - flutter analyze
  - flutter test
---

# P14 — Trainer and sensor compatibility guide

## Context

"Will my trainer work?" is the first question before installing, and nothing
answers it. The Records download page (`records.run/apps/openbike`) lists
features, and until December 2026 it said "Android · ANT+ ready", which no
build has ever been. This phase writes one guide that says exactly what
OpenBike talks to, how to check a trainer before buying or installing, and
what to do when a device doesn't show up. It links the guide from the app,
the download page and the store listings.

Every statement in the guide comes from the code or from a ride on real
hardware, never from a maker's spec sheet alone. When [P15](P15-antplus.md)
ships ANT+ on a platform, the guide gains that platform's ANT+ rows in the
same change.

## What OpenBike supports today (checked 2026-12-03, build 9)

| Device | Protocol | What OpenBike does | Code |
|---|---|---|---|
| Smart trainer | Bluetooth FTMS (service `0x1826`) | Reads power, cadence and speed. Controls ERG (target power, op code `0x05`) and route simulation (grade, wind, rolling resistance, op code `0x11`). | `lib/infrastructure/ble/ftms/` |
| Power meter, or a trainer that only advertises power | Bluetooth Cycling Power (`0x1818`) | Reads power and crank cadence. No resistance control. | `lib/infrastructure/ble/sensors/cycling_power_reader.dart` |
| Speed / cadence sensor | Bluetooth CSC (`0x1816`) | Reads wheel speed and cadence. | `lib/infrastructure/ble/sensors/csc_reader.dart` |
| Heart-rate monitor | Bluetooth HR (`0x180D`) | Reads heart rate and RR intervals. | `lib/infrastructure/ble/sensors/heart_rate_reader.dart` |
| Anything ANT+ | — | Not in any shipped build. | `lib/infrastructure/ant/` (desktop, unshipped — P15) |

- **Roles:** one device per role (`trainer`, `power`, `heartRate`,
  `cadenceSpeed`), all four at once (`SensorRole` in
  `lib/core/domain/entities/paired_devices.dart`).
- **Route difficulty:** the grade sent to the trainer is scaled by the
  difficulty slider, 0–100 %, 50 % by default, and descents are halved again
  (`ftms_device_plugin.dart`, `setSimulationParams`).
- **Distance:** taken from the trainer's speed when it sends no FTMS distance
  (build 8 onwards). The maintainer's own trainer is one of those.
- **Platforms:** Android 7.0+ (BLE required: `android.hardware.bluetooth_le`
  is `required="true"`), iOS 15+, macOS 12+. Windows uses `flutter_blue_plus`
  2.x's WinRT backend but has no released build yet.

Gaps the guide has to state plainly:

- A trainer that speaks only its maker's own Bluetooth protocol, and not
  FTMS, can't be controlled. Many older trainers gained FTMS through a
  firmware update, so "update the trainer's firmware" is the first fix to
  suggest. Don't name brands or models that haven't been tested.
- A trainer that advertises Cycling Power but not FTMS shows up as a power
  source (`CPS` on the scan screen). OpenBike can read it but not set its
  resistance.
- ANT+-only devices don't work until P15 ships for that platform.

## Decisions

- **Where it lives:** one page on Records, `records.run/apps/openbike/trainers`,
  in the same shell and language (English) as the download page. People check
  before installing, the store listings can link to it, and it's one copy to
  keep true. The app and the repo README link to it rather than copying it.
- **No brand list at first.** A "Tested with" table lists only devices
  someone has ridden with: model, firmware, platform, and what worked (ERG,
  simulation, power, cadence, speed, distance). The FTMS rule covers the rest.

## Open questions

- Which trainers and sensors have we actually ridden with? The maintainer's
  trainer is the first row; its model and firmware are needed.
- How do users report a trainer that works or doesn't: the support email
  only, or a form on Records?

## Tasks

### A. Facts
- [ ] Re-check the table above against `lib/` when writing the page: services
      in `ble_constants.dart`, roles in `paired_devices.dart`, difficulty in
      `ftms_device_plugin.dart`, registered device plugins in `main.dart`.
      **Accept:** every claim on the page maps to a row with a file behind
      it; nothing about ANT+ unless P15 shipped it on that platform.
- [ ] Build the "Tested with" table from real rides.
      **Accept:** each row names model, firmware, platform and app build.

### B. The guide page (Records repo)
- [ ] `pages/apps/openbike/trainers.tsx` in `OpenBikeShell`, with:
  1. **Does my trainer work?** The rule (Bluetooth FTMS, also called
     "Fitness Machine Service" or "Bluetooth FTMS" on spec sheets) and how to
     check: the maker's spec page, or OpenBike's scan screen showing it as a
     controllable trainer.
  2. **Sensors:** heart rate, power and cadence/speed over Bluetooth; one per
     role, all at once.
  3. **Platform notes:** Android ("Nearby devices" permission; location on
     Android 11 and older), iPhone/iPad, Mac (System Settings › Privacy &
     Security › Bluetooth), Windows once it ships.
  4. **It doesn't show up:** wake the trainer (pedal); close other apps that
     may hold the connection (some trainers accept only one); turn Bluetooth
     off and on; check the permission; update the trainer's firmware; forget
     and re-pair in OpenBike.
  5. **Not supported yet:** ANT+ (link P15's state), trainers without FTMS.
  6. **Tested with:** the table from A.
- [ ] Link it from the download page (the "Bluetooth smart trainers" feature
      card and the platforms section), add it to the sitemap, give it its
      own title and description in `openbike-seo.ts`.
- [ ] **Accept:** `tsc --noEmit`, `next lint`, `vitest run`, `next build`;
      rendered at 1440 px and 390 px.

### C. In the app
- [ ] Scan screen: a "My trainer isn't listed" entry that opens a short
      sheet with the checklist from B.4 and a link to the page
      (`url_launcher` is already a dependency).
- [ ] Scan list: say what a device can do instead of the protocol code that
      `_protocolLabel` shows today (`FTMS`, `CPS`, `CSC`, `HR`): e.g.
      "Smart trainer", "Power", "Speed & cadence", "Heart rate".
- [ ] If a device offered for the trainer role has Cycling Power but no FTMS,
      say it can be read but not controlled.
- [ ] **Accept:** widget tests for the labels and the sheet; `flutter
      analyze`, `flutter test`.

### D. Store listings
- [ ] Play and App Store descriptions: one line saying it works with
      Bluetooth FTMS smart trainers and Bluetooth sensors, with the guide's
      link. Maintainer approves the wording.

## Validation

```bash
flutter analyze && flutter test
```
Records side: `tsc --noEmit`, `next lint`, `vitest run`, `next build`.

## Definition of done

Frontmatter `status: DONE`, checkboxes ticked, the page live on Records with
the "Tested with" table filled in, the app's scan screen linking to it, and
README status board updated.
