# Loads the build environment into the current PowerShell session only.
# Dot-source it: . .\ebiz\env.ps1 [-Root C:\ebiz-build]
param([string]$Root = 'C:\ebiz-build')

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false
$Tools = "$Root\tools"
$Downloads = "$Root\dl"
$Logs = "$Root\logs"
$BuildSource = "$Root\src"

# Only once per session: PATH gets longer each time, until cmd.exe drops it.
if ($env:EBIZ_BUILD_ROOT -ne $Root) {
    $vsInstaller = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer"
    $env:Path = "$vsInstaller;$env:Path"
    $vsPath = & "$vsInstaller\vswhere.exe" -latest `
        -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if (-not $vsPath) { throw 'Visual Studio with the C++ x64 tools was not found.' }

    cmd /c "`"$vsPath\VC\Auxiliary\Build\vcvars64.bat`" >nul && set" | ForEach-Object {
        $name, $value = $_ -split '=', 2
        if ($name -and $value) { Set-Item -LiteralPath "env:$name" -Value $value }
    }

    $env:RUSTUP_HOME = "$Tools\rustup"
    $env:CARGO_HOME = "$Tools\cargo"
    $env:PUB_CACHE = "$Tools\pub-cache"
    $env:VCPKG_ROOT = "$Tools\vcpkg"
    $env:VCPKG_DISABLE_METRICS = '1'
    $env:VCPKG_DEFAULT_HOST_TRIPLET = 'x64-windows-static'
    $env:LIBCLANG_PATH = "$Tools\llvm\bin"
    $env:FLUTTER_SUPPRESS_ANALYTICS = 'true'
    $env:Path = "$Tools\venv\Scripts;$Tools\cargo\bin;$Tools\flutter\bin;$Tools\llvm\bin;$env:Path"
    $env:EBIZ_BUILD_ROOT = $Root
}

# Runs a native command and stops the script when it fails.
function Invoke-Native([scriptblock]$Command) {
    & $Command
    if ($LASTEXITCODE -ne 0) { throw "Command failed with exit code ${LASTEXITCODE}: $Command" }
}
