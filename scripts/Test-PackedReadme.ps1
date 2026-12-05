param([Parameter(Mandatory)][string]$PackagePath)
$ErrorActionPreference = 'Stop'
$zip = [IO.Compression.ZipFile]::OpenRead((Resolve-Path -LiteralPath $PackagePath))
function Read-Entry($entry) {
    $reader = [IO.StreamReader]::new($entry.Open())
    try { $reader.ReadToEnd() } finally { $reader.Dispose() }
}
try {
    $spec = @($zip.Entries | Where-Object FullName -Match '^[^/]+\.nuspec$')
    if ($spec.Count -ne 1) { throw 'Expected one root nuspec.' }
    $meta = ([xml](Read-Entry $spec[0])).package.metadata
    if (!$meta.id -or !$meta.version -or !$meta.readme) { throw 'Incomplete package metadata.' }
    $readme = Read-Entry ($zip.GetEntry($meta.readme))
    $section = [regex]::Match($readme, '(?ims)^## Quick start[^\S\r\n]*\r?\n(?<body>.*?)(?=^## |\z)')
    foreach ($example in @('tool install --global Clinimatix.Caravel.Bosun','add package Clinimatix.Caravel.AspNetCore')) {
        $command = 'dotnet ' + $example
        $pins = [regex]::Matches($section.Groups['body'].Value, [regex]::Escape($command) + ' --version ([^\s`]+)')
        if ($pins.Count -ne 1) { throw "$($meta.id): expected one pinned Quick start command for $example." }
        if ($pins[0].Groups[1].Value -cne $meta.version) {
            throw "$($meta.id): $example pins $($pins[0].Groups[1].Value), expected $($meta.version)."
        }
    }
    "$($meta.id) $($meta.version): both Quick start install pins passed."
} finally { $zip.Dispose() }
