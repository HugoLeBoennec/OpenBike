<#
.SYNOPSIS
  Builds the OpenBike Windows release from the current checkout: a portable
  zip (always) and, on request, an MSIX. See docs/release/windows-build.md.

.DESCRIPTION
  Run from a checkout of the commit the other platforms' build was tagged on,
  for example:

    git checkout --detach android-1.0.0-build8
    powershell -ExecutionPolicy Bypass -File tool\windows\build_windows.ps1

  Finished files go to $HOME\OpenBike-releases\<version>-build<N>\ (outside
  build\, so `flutter clean` can't delete them):
    OpenBike-<version>-build<N>-windows-<arch>.zip   portable app, unzip and run
    SHA256SUMS.txt                                   checksums of the above
    OpenBike-<version>-build<N>-windows-<arch>.msix  only with -Msix or -Store

  Like the Mac store builds, it passes no --dart-define: no Strava keys and
  no Sentry DSN.

.PARAMETER Msix
  Also make a sideload MSIX, self-signed with a generated test certificate.
  Windows only installs it once that certificate is trusted, so it's for
  testing on your own machines, not for sharing.

.PARAMETER Store
  Also make a Microsoft Store MSIX (unsigned; the Store signs it). Needs the
  Partner Center identity in pubspec.yaml's msix_config first.

.PARAMETER MsixVersion
  MSIX version, four numbers with the last one 0 for the Store
  (e.g. 1.0.8.0). Defaults to pubspec's version with the build number
  dropped, which the msix tool does on its own (1.0.0+8 -> 1.0.0.0).

.PARAMETER OutDir
  Where to put the finished files.

.PARAMETER SkipChecks
  Skip the prerequisite checks (Flutter version, JDK, Visual Studio,
  Developer Mode, clean tree).
#>
[CmdletBinding()]
param(
  [switch]$Msix,
  [switch]$Store,
  [string]$MsixVersion,
  [string]$OutDir,
  [switch]$SkipChecks
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 3

function Step($msg) { Write-Host "==> $msg" -ForegroundColor Cyan }
function Warn($msg) { Write-Host "warning: $msg" -ForegroundColor Yellow }
function Fail($msg) { Write-Host "error: $msg" -ForegroundColor Red; exit 1 }

# Runs a native command and stops on a non-zero exit code (PowerShell 5.1
# doesn't do that by itself).
function Run {
  param([string]$Exe, [Parameter(ValueFromRemainingArguments = $true)]$Args_)
  & $Exe @Args_
  if ($LASTEXITCODE -ne 0) { Fail "$Exe $($Args_ -join ' ') failed (exit $LASTEXITCODE)" }
}

$Repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
Set-Location $Repo

# --- Version -----------------------------------------------------------------

$pubspec = Get-Content (Join-Path $Repo 'pubspec.yaml') -Raw
if ($pubspec -notmatch '(?m)^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$') {
  Fail "couldn't read 'version: x.y.z+N' from pubspec.yaml"
}
$Version = $Matches[1]
$Build = $Matches[2]
$Label = "$Version-build$Build"
if (-not $OutDir) { $OutDir = Join-Path $HOME "OpenBike-releases\$Label" }
Step "OpenBike $Version (build $Build)"

# --- Checks ------------------------------------------------------------------

if (-not (Get-Command git -ErrorAction SilentlyContinue)) { Fail 'git is not on PATH' }
if (-not (Get-Command flutter -ErrorAction SilentlyContinue)) {
  Fail 'flutter is not on PATH (add <flutter>\bin to PATH and open a new terminal)'
}

$head = (git rev-parse --short HEAD).Trim()
$tags = @(git tag --points-at HEAD)
if ($tags.Count -gt 0) {
  Step "Commit $head, tagged $($tags -join ', ')"
} else {
  Warn "commit $head has no build tag; the other platforms' build $Build was tagged elsewhere?"
}
if (@($tags | Where-Object { $_ -like "*-$Label" }).Count -eq 0 -and $tags.Count -gt 0) {
  Warn "none of this commit's tags is for $Label"
}

if (-not $SkipChecks) {
  if (git status --porcelain --untracked-files=no) {
    Fail 'the working tree has uncommitted changes; build from a clean checkout of the tag (or -SkipChecks)'
  }

  # Same Flutter minor as CI and the Mac builds.
  $ci = Get-Content (Join-Path $Repo '.github\workflows\ci.yml') -Raw
  if ($ci -match "FLUTTER_VERSION:\s*'(\d+\.\d+)\.x'") {
    $want = $Matches[1]
    # Joined, because a first run prints download progress before the version.
    $have = (flutter --version) -join "`n"
    if ($have -notmatch "(?m)^Flutter $([regex]::Escape($want))\.\d+ ") {
      Fail "need Flutter $want.x, which CI and the other platforms use (see 'flutter --version')"
    }
  }

  # The jni plugin's Windows build runs CMake's find_package(JNI): a JDK must
  # be installed, found through JAVA_HOME.
  if (-not $env:JAVA_HOME -or -not (Test-Path (Join-Path $env:JAVA_HOME 'include\jni.h'))) {
    Fail 'JAVA_HOME must point to a JDK (17 or newer), e.g. Eclipse Temurin or Android Studio''s jbr folder'
  }

  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  if (-not (Test-Path $vswhere)) {
    Fail 'Visual Studio not found; install Visual Studio 2022 with the "Desktop development with C++" workload'
  }
  $vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Workload.NativeDesktop -property installationPath
  if (-not $vs) {
    Fail 'Visual Studio has no "Desktop development with C++" workload; add it in the Visual Studio Installer'
  }

  # Plugins are linked into the build with symlinks, which need Developer Mode.
  $dev = 0
  try {
    $dev = Get-ItemPropertyValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' `
      -Name AllowDevelopmentWithoutDevLicense
  } catch { }
  if ($dev -ne 1) {
    Fail 'turn on Developer Mode (Settings > System > For developers): Flutter needs it for plugin symlinks'
  }

  $drive = (Get-Item $Repo).PSDrive
  if ($drive.Free -lt 5GB) { Fail "need 5 GB free on $($drive.Name): (have $([math]::Round($drive.Free / 1GB, 1)) GB)" }
}

if ($Store -and $pubspec -notmatch '(?m)^\s+publisher:\s*CN=') {
  Fail 'a Store MSIX needs the Partner Center identity (identity_name, publisher, publisher_display_name) in pubspec.yaml msix_config; see docs/release/desktop-distribution.md'
}

# --- Build -------------------------------------------------------------------

Step 'flutter pub get'
Run flutter pub get

Step 'flutter build windows --release'
Run flutter build windows --release

$arch = if (Test-Path 'build\windows\arm64\runner\Release\open_bike.exe') { 'arm64' } else { 'x64' }
$Release = Join-Path $Repo "build\windows\$arch\runner\Release"
if (-not (Test-Path (Join-Path $Release 'open_bike.exe'))) { Fail "no open_bike.exe in $Release" }

# Ship the Visual C++ runtime next to the exe (app-local deployment), so the
# app also starts on machines without the VC++ Redistributable installed.
$vsPath = $null
$vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (Test-Path $vswhere) { $vsPath = & $vswhere -latest -products * -property installationPath }
$crt = $null
if ($vsPath) {
  $crt = Get-Item (Join-Path $vsPath "VC\Redist\MSVC\*\$arch\Microsoft.VC14*.CRT") -ErrorAction SilentlyContinue |
    Sort-Object FullName | Select-Object -Last 1
}
if ($crt) {
  Step "Bundling the VC++ runtime from $($crt.FullName)"
  Copy-Item (Join-Path $crt.FullName '*.dll') $Release -Force
} else {
  Warn 'VC++ runtime DLLs not found; users will need the Visual C++ Redistributable'
}

New-Item -ItemType Directory -Force $OutDir | Out-Null
$base = "OpenBike-$Label-windows-$arch"

# --- Portable zip ------------------------------------------------------------

Step "Zipping $base.zip"
$stage = Join-Path ([IO.Path]::GetTempPath()) "openbike-$Label"
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory $stage | Out-Null
# One top-level folder in the zip, so unzipping doesn't scatter DLLs.
Copy-Item $Release (Join-Path $stage 'OpenBike') -Recurse
$zip = Join-Path $OutDir "$base.zip"
if (Test-Path $zip) { Remove-Item $zip -Force }
Compress-Archive -Path (Join-Path $stage 'OpenBike') -DestinationPath $zip
Remove-Item $stage -Recurse -Force

# --- MSIX --------------------------------------------------------------------

$msixArgs = @('run', 'msix:create', '--build-windows', 'false')
if ($MsixVersion) { $msixArgs += @('--version', $MsixVersion) }
if ($Store) {
  Step 'Creating the Store MSIX'
  Run dart @msixArgs --store
  Move-Item (Get-ChildItem "$Release\*.msix" | Select-Object -First 1).FullName (Join-Path $OutDir "$base-store.msix") -Force
}
if ($Msix) {
  Step 'Creating the sideload MSIX (self-signed)'
  Run dart @msixArgs --install-certificate false
  Move-Item (Get-ChildItem "$Release\*.msix" | Select-Object -First 1).FullName (Join-Path $OutDir "$base.msix") -Force
}

# --- Checksums and summary ---------------------------------------------------

$sums = Get-ChildItem $OutDir -File | Where-Object { $_.Extension -in '.zip', '.msix' } | ForEach-Object {
  '{0}  {1}' -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.Name
}
Set-Content (Join-Path $OutDir 'SHA256SUMS.txt') $sums -Encoding ascii

Step "Done: $OutDir"
Get-ChildItem $OutDir -File | ForEach-Object { '    {0,-55} {1,8:N1} MB' -f $_.Name, ($_.Length / 1MB) }
Write-Host ''
Write-Host "Test it: unzip $base.zip and run OpenBike\open_bike.exe."
Write-Host 'Then tag the build and push the tag:'
Write-Host "    git tag -a windows-$Label -m `"Windows release build $Version (build $Build), portable zip.`""
Write-Host "    git push origin windows-$Label"
