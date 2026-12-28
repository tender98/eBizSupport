<#
.SYNOPSIS
Downloads the pinned build tools into <Root>. Finished parts are skipped.

.DESCRIPTION
Needs Visual Studio 2022 or 2026 with "Desktop development with C++", git and Python 3.
Nothing is installed system-wide; delete <Root> to remove everything.
The versions follow .github/workflows/flutter-build.yml of the RustDesk release in use.

.PARAMETER Root
Folder to install the tools into.
#>
param([string]$Root = 'C:\ebiz-build')

$Repo = Split-Path $PSScriptRoot -Parent
New-Item -ItemType Directory -Force "$Root\tools", "$Root\dl", "$Root\logs" | Out-Null
. "$PSScriptRoot\env.ps1" -Root $Root

$VcpkgCommit = '9e593bb18ea69cc5095e012465dcd675a822ed0d'
$RustVersion = '1.75.0'
$FlutterBase = 'https://storage.googleapis.com/flutter_infra_release/releases/stable/windows'

function Get-Verified([string]$Name, [string]$Url, [string]$Sha256) {
    $path = "$Downloads\$Name"
    if (-not (Test-Path $path)) {
        Write-Host "Downloading $Name"
        Invoke-Native { curl.exe -fsSL --retry 5 -o "$path.part" $Url }
        Move-Item "$path.part" $path
    }
    if ((Get-FileHash $path).Hash -ne $Sha256) { throw "${Name}: SHA-256 mismatch" }
    return $path
}

$flutterZip = Get-Verified 'flutter-3.24.5.zip' "$FlutterBase/flutter_windows_3.24.5-stable.zip" `
    'b8a7485acd3c6fb23a76b7ac09f89e8d93d62fbff7147c6f5f8c5686d949eeac'
$bridgeFlutterZip = Get-Verified 'flutter-3.22.3.zip' "$FlutterBase/flutter_windows_3.22.3-stable.zip" `
    'fd7e3e4f4484a8608866bdb12d82051d34f525f80710e87ecae84f5104fc264d'
$engineZip = Get-Verified 'engine.zip' `
    'https://github.com/rustdesk/engine/releases/download/main/windows-x64-release.zip' `
    'ec8cabf36ee4ff24c8d98de25b00e70781eb03876265aee84d0fe554a110036e'
$llvmExe = Get-Verified 'LLVM-15.0.6-win64.exe' `
    'https://github.com/llvm/llvm-project/releases/download/llvmorg-15.0.6/LLVM-15.0.6-win64.exe' `
    '22e2f2c38be4c44db7a1e9da5e67de2a453c5b4be9cf91e139592a63877ac0a2'
$rustupExe = Get-Verified 'rustup-init.exe' `
    'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe' `
    '0dc87b5146cae6cc2f7dd73ba0c44d5937cdbb50b3937d6a5bb3b9a8f303876b'

if (-not (Test-Path "$Tools\cargo\bin\cargo.exe")) {
    Invoke-Native {
        & $rustupExe -y --no-modify-path --profile minimal -c rustfmt `
            --default-toolchain "$RustVersion-x86_64-pc-windows-msvc"
    }
}
if (-not (Test-Path "$Tools\cargo\bin\flutter_rust_bridge_codegen.exe")) {
    Invoke-Native { cargo install cargo-expand --version 1.0.95 --locked }
    Invoke-Native { cargo install flutter_rust_bridge_codegen --version 1.80.1 --features uuid --locked }
}
if (-not (Test-Path "$Tools\venv\Scripts\python.exe")) {
    Invoke-Native { python -m venv "$Tools\venv" }
    Invoke-Native { & "$Tools\venv\Scripts\python.exe" -m pip install -q brotli }
}

if (-not (Test-Path "$Tools\llvm\bin\libclang.dll")) {
    # Unpacked rather than installed, so no administrator rights are needed.
    $unpacker = "$env:ProgramFiles\Bandizip\bz.exe"
    if (-not (Test-Path $unpacker)) { throw "Unpack $llvmExe into $Tools\llvm with 7-Zip, then rerun." }
    Invoke-Native { & $unpacker x -y "-o:$Tools\llvm" $llvmExe | Out-Null }
}

if (-not (Test-Path "$Tools\vcpkg\vcpkg.exe")) {
    # A full clone: vcpkg cannot fetch the objects a partial clone leaves out.
    Invoke-Native { git clone -q https://github.com/microsoft/vcpkg "$Tools\vcpkg" }
    Invoke-Native { git -C "$Tools\vcpkg" -c advice.detachedHead=false checkout -q $VcpkgCommit }
    Invoke-Native { & "$Tools\vcpkg\bootstrap-vcpkg.bat" -disableMetrics }
    New-Item -ItemType Directory -Force "$Tools\vcpkg\downloads" | Out-Null
    Copy-Item $llvmExe "$Tools\vcpkg\downloads"
}

if (-not (Test-Path "$Tools\f3223\flutter")) {
    New-Item -ItemType Directory -Force "$Tools\f3223" | Out-Null
    Invoke-Native { & "$env:SystemRoot\System32\tar.exe" -xf $bridgeFlutterZip -C "$Tools\f3223" }
}
$flutterReady = "$Tools\flutter\.ebiz-ready"
if (-not (Test-Path $flutterReady)) {
    if (Test-Path "$Tools\flutter") { Remove-Item "$Tools\flutter" -Recurse -Force }
    Invoke-Native { & "$env:SystemRoot\System32\tar.exe" -xf $flutterZip -C $Tools }

    # Flutter 3.24.5 takes Visual Studio 2026 for 2019. Later releases contain this same line.
    $file = "$Tools\flutter\packages\flutter_tools\lib\src\windows\visual_studio.dart"
    $text = [IO.File]::ReadAllText($file)
    $known = "      17 => 'Visual Studio 17 2022',"
    if (-not $text.Contains($known)) { throw 'visual_studio.dart does not look as expected.' }
    [IO.File]::WriteAllText($file, $text.Replace($known, "      18 => 'Visual Studio 18 2026',`n$known"))

    $patch = "$Repo\.github\patches\flutter_3.24.4_dropdown_menu_enableFilter.diff"
    Invoke-Native { git -C "$Tools\flutter" -c core.autocrlf=false apply --ignore-whitespace $patch }
    # Makes Flutter rebuild its tool from the patched source.
    Remove-Item "$Tools\flutter\bin\cache\flutter_tools.stamp", `
        "$Tools\flutter\bin\cache\flutter_tools.snapshot" -ErrorAction SilentlyContinue
    Invoke-Native { flutter config --no-analytics --enable-windows-desktop | Out-Null }
    Invoke-Native { flutter precache --windows }
    Expand-Archive $engineZip "$Tools\flutter\bin\cache\artifacts\engine\windows-x64-release" -Force
    New-Item $flutterReady | Out-Null
}


Write-Host 'Tools are ready.'
