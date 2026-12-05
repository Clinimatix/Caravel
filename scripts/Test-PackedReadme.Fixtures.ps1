param([string]$Target='1.0.0-test')
$ErrorActionPreference = 'Stop'
$staleVersion = "$Target-stale"
$path = Join-Path ([IO.Path]::GetTempPath()) ("fixture-$([guid]::NewGuid()).nupkg")
function Write-Entry($zip,$name,$value) {
    $writer = [IO.StreamWriter]::new($zip.CreateEntry($name).Open())
    try { $writer.Write($value) } finally { $writer.Dispose() }
}
foreach ($pins in @(@($Target,$Target),@($staleVersion,$Target),@($Target,$staleVersion))) {
    try {
        $zip = [IO.Compression.ZipFile]::Open($path,'Create')
        try {
            Write-Entry $zip 'fixture.nuspec' "<package><metadata><id>Artifact.Example</id><version>$Target</version><readme>docs/start.md</readme></metadata></package>"
            Write-Entry $zip 'docs/start.md' @"
## Quick start
dotnet tool install --global Clinimatix.Caravel.Bosun --version $($pins[0])
# Run from the root of the selected checkout.
dotnet add package Clinimatix.Caravel.AspNetCore --version $($pins[1])
## Historical compatibility
dotnet tool install --global Clinimatix.Caravel.Bosun --version 25.1.0-rc1
"@
        } finally { $zip.Dispose() }
        $failure = $null
        try { & "$PSScriptRoot/Test-PackedReadme.ps1" $path } catch { $failure = $_.Exception.Message }
        if ($pins -contains $staleVersion) {
            if ($failure -notlike "Artifact.Example:*pins $staleVersion, expected $Target.") { throw "Unexpected outcome: $failure" }
            "Expected rejection: $failure"
        } elseif ($failure) { throw $failure }
    } finally { [IO.File]::Delete($path) }
}
