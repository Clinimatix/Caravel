# Check the published stable guides independently of website catalog deployment.
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
$sourceVersion = ([xml](Get-Content "$root/Directory.Build.props" -Raw)).SelectSingleNode('//Version').InnerText
. "$PSScriptRoot/install.ps1"
$version = (Get-CaravelInstallerCatalog).stable
if ($sourceVersion -cne $version -and $sourceVersion -cne '26.2.0-dev') { throw 'Unexpected source version' }
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'Expected a stable installer version' }
foreach ($path in 'README','docs/GETTING-STARTED','docs/INSTALLER','docs/UPGRADING','docs/RELEASE-POLICY','docs/NEXT-RELEASE','docs/ROADMAP') {
    $body = Get-Content "$root/$path.md" -Raw
    if ($path -notin 'docs/GETTING-STARTED','docs/INSTALLER' -and !$body.Contains("/releases/tag/v$version)")) {
        throw "$path needs the $version release link"
    }
    if ($path -in 'docs/NEXT-RELEASE','docs/ROADMAP') { continue }
    $pins = [regex]::Matches($body, '--version ([-.\d][-.\w]*)')
    if (!$pins.Count) { throw "$path lacks version pins" }
    foreach ($pin in $pins) {
        if ($pin.Groups[1].Value -ne $version) { throw "$path has an unexpected pin $pin" }
    }
}
$installer = Get-Content "$root/docs/INSTALLER.md" -Raw
$digest = (Get-FileHash "$PSScriptRoot/install.ps1" -Algorithm SHA256).Hash.ToLowerInvariant()
if (!$installer.Contains($digest)) { throw 'Check installer digest against repository bytes' }
$policy = Get-Content "$root/docs/RELEASE-POLICY.md" -Raw
$security = Get-Content "$root/SECURITY.md" -Raw
foreach ($line in '26.1 stable','26.1 RC2','26.1 RC3') {
    if (!$policy.Contains($line) -or !$security.Contains("| $line | .NET 10 |")) {
        throw "Missing support guidance for $line"
    }
}
