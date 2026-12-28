<#
.SYNOPSIS
Writes the MD5 and SHA-256 checksums of the finished programs, next to them and into the ReadMe
file.

.DESCRIPTION
<file>.md5 and <file>.sha256 can also be read by "md5sum -c" and "sha256sum -c" of Linux.
Dot-source this file to use Write-Checksum and Write-ReadMe.
#>

$ChecksumAlgorithms = 'MD5', 'SHA256'
# Stands in the ReadMe file for the list of checksums.
$ChecksumPlaceholder = '<CHECKSUMS>'

# Replaces the checksum files of an earlier build of the same name.
function Write-Checksum([string]$Path) {
    $file = Get-Item -LiteralPath $Path -ErrorAction Stop
    foreach ($algorithm in $ChecksumAlgorithms) {
        $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm $algorithm -ErrorAction Stop).Hash
        # No BOM and no CR: the Linux tools would take them for a part of the hash or the name.
        $line = "$($hash.ToLowerInvariant()) *$($file.Name)`n"
        [IO.File]::WriteAllText("$($file.FullName).$($algorithm.ToLowerInvariant())", $line)
        Write-Host "$algorithm $hash"
    }
}

# Lists the checksums of all files of $App in $Version, for Windows and Linux. Taken from the files
# written after the build, so that a program that was replaced since then does not get a matching
# entry.
function Get-ChecksumList([string]$App, [string]$Dist, [string]$Version) {
    # The names of the Linux packages are in lower case.
    $ignoreCase = [StringComparison]::OrdinalIgnoreCase
    $programs = Get-ChildItem -LiteralPath $Dist -File | Where-Object {
        $_.Name.StartsWith("$App-$Version-", $ignoreCase) -and
            $_.Extension -notin '.md5', '.sha256'
    }
    foreach ($program in $programs | Sort-Object Name) {
        "  $($program.Name)"
        foreach ($algorithm in $ChecksumAlgorithms) {
            $path = "$($program.FullName).$($algorithm.ToLowerInvariant())"
            $hash = ([IO.File]::ReadAllText($path) -split ' ')[0]
            '    {0,-6} : {1}' -f $algorithm, $hash
        }
        ''
    }
}

# Writes ReadMe-$App.txt from the one in $SourceFolder. eBizSupport has none, because it shows the
# license and the address of the source itself.
function Write-ReadMe([string]$SourceFolder, [string]$App, [string]$Dist, [string]$Version) {
    $name = "ReadMe-$App.txt"
    $source = "$SourceFolder\$name"
    $text = [IO.File]::ReadAllText($source)
    if (-not $text.Contains($ChecksumPlaceholder)) { throw "$source has no $ChecksumPlaceholder." }
    $list = (Get-ChecksumList $App $Dist $Version) -join "`n"
    if (-not $list) { throw "No $App of version $Version was found in $Dist." }
    $text = $text.Replace($ChecksumPlaceholder, $list.Trim()).TrimEnd() -replace '\r?\n', "`r`n"
    # With a BOM, because older programs misread the Korean text without it.
    [IO.File]::WriteAllText("$Dist\$name", "$text`r`n", [Text.UTF8Encoding]::new($true))
}
