<#
.SYNOPSIS
Builds the Windows x64 program eBizSupport from the source folder that contains this script.

.PARAMETER Server
Address of your own RustDesk relay server (hbbr), such as rustdesk.example.com. The default is the
environment variable EBIZ_SUPPORT_SERVER.

.PARAMETER PublicKey
Content of id_ed25519.pub of that server. The default is the environment variable EBIZ_SUPPORT_KEY.

.PARAMETER Port
TCP port of that server. The default is the environment variable EBIZ_SUPPORT_PORT.

.PARAMETER Root
Folder of the build tools, see setup-tools.ps1.

.PARAMETER Dist
Folder of the results. The default is <Root>\dist.
#>
param(
    [string]$Server = $env:EBIZ_SUPPORT_SERVER,
    [string]$PublicKey = $env:EBIZ_SUPPORT_KEY,
    [string]$Port = $env:EBIZ_SUPPORT_PORT,
    [string]$Root = 'C:\ebiz-build',
    [string]$Dist
)

if (-not $Server -or $PublicKey -notmatch '^[A-Za-z0-9+/]{43}=$') {
    throw 'Use -Server and -PublicKey with the address and the public key of your own server. See README.md.'
}
if ($Port -notmatch '^[1-9][0-9]{0,4}$' -or [int]$Port -gt 65535) {
    throw 'Use -Port with the TCP port of the relay server of your own server. See README.md.'
}
# Read by src\branding.rs.
$env:EBIZ_SUPPORT_SERVER = $Server
$env:EBIZ_SUPPORT_KEY = $PublicKey
$env:EBIZ_SUPPORT_PORT = $Port

. "$PSScriptRoot\env.ps1" -Root $Root
. "$PSScriptRoot\checksum.ps1"
. "$PSScriptRoot\windows-build.ps1"

if (-not $Dist) { $Dist = "$Root\dist" }

$Source = Split-Path $PSScriptRoot -Parent
$numberFile = "$PSScriptRoot\build-number.txt"
if (-not (Test-Path $numberFile)) { throw "$numberFile is missing. Use the published source." }
$env:EBIZ_BUILD_NUMBER = (Get-Content $numberFile -TotalCount 1).Trim()

$manifest = [IO.File]::ReadAllText("$Source\Cargo.toml")
$match = [regex]::Match($manifest, '(?m)^version = "(.+?)"')
if (-not $match.Success) { throw 'Cargo.toml does not name a version.' }
$Version = "$($match.Groups[1].Value).$env:EBIZ_BUILD_NUMBER"

Write-Host "Building $SupportApp $Version in $Source"
Install-Libraries $Source
Update-Bridge $Source "$Root\bridge-support"
Build-Client $Source $SupportApp
New-Package $Source $SupportApp $Version $Dist
