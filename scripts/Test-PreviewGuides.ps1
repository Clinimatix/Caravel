# Run after updating the prerelease catalog and publishing the matching guides.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/install.ps1"
$preview = (Get-CaravelInstallerCatalog).prerelease
if (!$preview) { throw 'Missing prerelease default' }
$floor = $preview.Split('-')[0]
foreach ($guide in 'NEXT-RELEASE','ROADMAP','RELEASE-POLICY','UPGRADING') {
    $body = Get-Content "$PSScriptRoot/../docs/$guide.md" -Raw
    if (!$body.Contains("/releases/tag/v$preview)")) { throw "$guide needs the $preview release link" }
    if ($guide -ne 'UPGRADING' -and $body -notmatch "(?:floor are|minimum )[^\r\n]*?(?<![.\d])$([regex]::Escape($floor))(?![-\d]|\.\d)") {
        throw "$guide needs the stable floor $floor"
    }
    if ($guide -in 'UPGRADING','RELEASE-POLICY') {
        $pins = [regex]::Matches($body, '--version ([-.\w]+)')
        if (!$pins.Count) { throw "$guide lacks version pins" }
        foreach ($pin in $pins) {
            if ($pin.Groups[1].Value -ne $preview) { throw "$guide has an unexpected pin $pin" }
        }
    }
}
