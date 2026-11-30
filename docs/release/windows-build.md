# Building the Windows release on a Windows PC

A Mac can't build for Windows, so the Windows release is built on a
Windows PC with `tool/windows/build_windows.ps1`, from the same commit as
the other platforms' store build. It produces a portable zip (unzip and
run `open_bike.exe`) and, on request, an MSIX. For the choice between
those and the Microsoft Store, see `desktop-distribution.md`.

## One-time setup

1. **Git**: `winget install Git.Git`
2. **Flutter 3.47.x**, the version CI and the Mac builds use: clone it with
   `git clone https://github.com/flutter/flutter.git -b 3.47.4 C:\src\flutter`
   and add `C:\src\flutter\bin` to `PATH`.
3. **Visual Studio 2022** with the **Desktop development with C++**
   workload (MSVC, the Windows SDK and CMake come with it):

   ```powershell
   winget install Microsoft.VisualStudio.2022.Community --override "--add Microsoft.VisualStudio.Workload.NativeDesktop --includeRecommended --passive"
   ```

4. **A JDK, with `JAVA_HOME` set.** The `jni` plugin's Windows build looks
   for one through CMake, and fails without it:

   ```powershell
   winget install EclipseAdoptium.Temurin.17.JDK
   ```

   Then set `JAVA_HOME` to its folder (e.g.
   `C:\Program Files\Eclipse Adoptium\jdk-17...`). Android Studio's
   `jbr` folder works too.
5. **Developer Mode** on (Settings → System → For developers). Flutter
   links plugins with symlinks, which need it.
6. Open a new terminal and run `flutter doctor`: the **Windows Version** and
   **Visual Studio** lines must be ticked. The Android lines don't matter
   here.

The build also downloads SQLite's source from sqlite.org, so it needs
internet access.

## Each build

```powershell
git clone https://github.com/HugoLeBoennec/OpenBike.git   # first time only
cd OpenBike
git fetch origin --tags
git checkout --detach android-1.0.0-build8                # the build's tag
powershell -ExecutionPolicy Bypass -File tool\windows\build_windows.ps1
```

The script checks the setup above, builds, and puts the result in
`%USERPROFILE%\OpenBike-releases\<version>-build<N>\`:

| File | What it is |
|---|---|
| `OpenBike-<version>-build<N>-windows-x64.zip` | The app in an `OpenBike` folder, with the Visual C++ runtime DLLs included so it runs without the redistributable |
| `SHA256SUMS.txt` | Checksums for the files above |
| `…-windows-x64.msix` | With `-Msix`: self-signed, installable only after trusting its certificate, so for your own machines |
| `…-windows-x64-store.msix` | With `-Store`: for Partner Center upload, once `msix_config` has the Store identity |

Like the Mac store builds, it passes no `--dart-define`, so there are no
Strava keys and no Sentry DSN.

## Test it

Unzip, run `OpenBike\open_bike.exe`, and pair the trainer. Bluetooth needs
a Bluetooth LE adapter. The exe isn't code-signed, so SmartScreen shows
"Windows protected your PC" the first time: More info → Run anyway.

## Tag it

As for the other platforms, one tag per platform on the commit the build
came from, pushed to GitHub. The script prints the commands at the end:

```powershell
git tag -a windows-1.0.0-build8 -m "Windows release build 1.0.0 (build 8), portable zip."
git push origin windows-1.0.0-build8
```

## MSIX version numbers

The `msix` tool takes pubspec's version and drops the build number:
`1.0.0+8` becomes `1.0.0.0`. The Microsoft Store wants the last number to
be 0 and every upload to be higher than the last one. The first Store
upload can be `1.0.0.0`; after that, pass a higher one, e.g.
`-Store -MsixVersion 1.0.9.0`, or bump pubspec's version.
