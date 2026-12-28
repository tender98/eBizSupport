# Steps of the Windows build. Dot-source it after env.ps1 and checksum.ps1.
# $Source is a complete source folder, which also receives the build output.

$SupportApp = 'eBizSupport'
$BuildOptions = '--portable', '--flutter', '--skip-portable-pack', '--hwcodec', '--vram'
$Triplet = 'x64-windows-static'
$BridgeFiles = 'src\bridge_generated.rs', 'src\bridge_generated.io.rs',
    'flutter\lib\generated_bridge.dart', 'flutter\lib\generated_bridge.freezed.dart'

function Install-Libraries([string]$Source) {
    Push-Location $Source
    Invoke-Native {
        & "$env:VCPKG_ROOT\vcpkg.exe" install --triplet $Triplet `
            "--x-install-root=$env:VCPKG_ROOT\installed" *> "$Logs\vcpkg.log"
    }
    Pop-Location
}

# The bridge is generated with Flutter 3.22.3 and downgraded packages, as upstream's bridge.yml does.
function Update-Bridge([string]$Source, [string]$Bridge) {
    $inputHash = (Get-FileHash "$Source\src\flutter_ffi.rs").Hash
    $stamp = "$Bridge\.input-hash"
    if (-not (Test-Path $stamp) -or (Get-Content $stamp) -ne $inputHash) {
        $savedPath, $savedCache = $env:Path, $env:PUB_CACHE
        $env:Path = "$Tools\f3223\flutter\bin;$env:Path"
        $env:PUB_CACHE = "$Tools\pub-cache-bridge"
        robocopy $Source $Bridge /MIR /XD .git target build .dart_tool /NFL /NDL /NJH /NJS | Out-Null
        if ($LASTEXITCODE -ge 8) { throw "robocopy failed with exit code $LASTEXITCODE" }
        Push-Location $Bridge
        $pubspec = "$Bridge\flutter\pubspec.yaml"
        $text = [IO.File]::ReadAllText($pubspec)
        [IO.File]::WriteAllText($pubspec, $text.Replace('extended_text: 14.0.0', 'extended_text: 13.0.0'))
        Invoke-Native { git apply --unsafe-paths .github/patches/flutter_3.22_bridge_pubspec.lock.diff }
        Push-Location flutter
        Invoke-Native { flutter pub get --enforce-lockfile *> "$Logs\bridge-pub.log" }
        Pop-Location
        Invoke-Native {
            flutter_rust_bridge_codegen --rust-input ./src/flutter_ffi.rs `
                --dart-output ./flutter/lib/generated_bridge.dart `
                --c-output ./flutter/macos/Runner/bridge_generated.h `
                --llvm-path "$Tools\llvm" *> "$Logs\bridge.log"
        }
        Pop-Location
        $env:Path, $env:PUB_CACHE = $savedPath, $savedCache
        Set-Content $stamp $inputHash
    }
    foreach ($file in $BridgeFiles) { Copy-Item "$Bridge\$file" "$Source\$file" -Force }
}

function Build-Client([string]$Source, [string]$AppName) {
    Push-Location "$Source\flutter"
    Invoke-Native { flutter pub get --enforce-lockfile *> "$Logs\pub.log" }
    Pop-Location
    Push-Location $Source
    $options = $BuildOptions
    if ($AppName -eq $SupportApp) {
        $features = python build.py @BuildOptions --print-features | Select-Object -Last 1
        Invoke-Native {
            cargo build --locked --features "$features,support" --lib --release *> "$Logs\cargo-$AppName.log"
        }
        $options += '--skip-cargo'
    }
    Invoke-Native { python build.py @options *> "$Logs\build-$AppName.log" }
    Pop-Location
}


function New-Package([string]$Source, [string]$AppName, [string]$Version, [string]$Dist) {
    $stage = "$Root\stage"
    if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
    Copy-Item "$Source\flutter\build\windows\x64\runner\Release" $stage -Recurse


    # The packed exe's name decides the extraction folder; keep it apart from RustDesk's.
    Rename-Item "$stage\rustdesk.exe" "$AppName.exe"

    $runnerRes = Get-ChildItem "$Source\flutter\build" -Recurse -Filter Runner.res | Select-Object -First 1
    if (-not $runnerRes) { throw 'Runner.res was not found.' }
    Copy-Item $runnerRes.FullName "$Source\libs\portable\Runner.res" -Force

    # Upstream drops this entry for the packer only.
    $manifest = "$Source\res\manifest.xml"
    $original = [IO.File]::ReadAllText($manifest)
    try {
        [IO.File]::WriteAllText($manifest, ($original -replace '(?m)^.*dpiAware.*\r?\n', ''))
        Push-Location "$Source\libs\portable"
        Invoke-Native { python generate.py -f $stage -o . -e "$stage\$AppName.exe" *> "$Logs\package-$AppName.log" }
    } finally {
        Pop-Location
        [IO.File]::WriteAllText($manifest, $original)
    }

    New-Item -ItemType Directory -Force $Dist | Out-Null
    $output = "$Dist\$AppName-$Version-x86_64.exe"
    Copy-Item "$Source\target\release\rustdesk-portable-packer.exe" $output -Force
    Get-Item $output | Select-Object FullName, Length
    Write-Checksum $output
}
