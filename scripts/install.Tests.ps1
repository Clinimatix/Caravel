# Local fixtures: never download or execute dotnet/tool payloads.
$ErrorActionPreference = 'Stop'
. "$PSScriptRoot/install.ps1"
$sandbox = Join-Path ([IO.Path]::GetTempPath()) ('caravel-fixture-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory $sandbox | Out-Null
if (!$IsWindows) {
    # macOS exposes its temporary directory through /var, which is a system symlink.
    # Use the physical fixture path so installer link rejection is tested deliberately.
    Push-Location -LiteralPath $sandbox
    try {
        $physicalPath = & /bin/pwd -P
        if ($LASTEXITCODE -ne 0 -or $physicalPath -isnot [string] -or
            ![IO.Path]::IsPathFullyQualified($physicalPath)) { throw 'Cannot resolve the fixture physical path.' }
        $sandbox = $physicalPath.Trim()
    } finally { Pop-Location }
}
$script:installs = 0
$script:downloads = 0
$script:failInstall = $false
$script:badSdk = $false
$script:badSelectedSdk = $false
$script:omitCommand = $false
$receiveImplementation = ${function:Receive-CaravelArchive}
$originalPackages = $env:NUGET_PACKAGES
function Assert($Condition, $Message) { if (!$Condition) { throw $Message } }
function MustFail([scriptblock]$Action, [string]$Message) {
    try { & $Action | Out-Null } catch { if ($_.Exception.Message -like "*$Message*") { return }; throw }
    throw "Expected failure: $Message"
}
# Check the published catalog before replacing it with synthetic fixture data.
$publishedCatalog = Get-CaravelInstallerCatalog
Assert ($publishedCatalog.stable -ceq '26.1.6') 'Unexpected stable version'
Assert ($publishedCatalog.releases['26.1.6'].sha256 -ceq '8558808b7f92a23f18cd8cb7ed8ada7621427df153faaa4135ab194758c71908') 'Unexpected stable archive'
Assert ($publishedCatalog.releases['26.1.6'].commit -ceq '30fde3189f3ab015736303a74e43631c78af08e4') 'Unexpected stable source'
Assert ($publishedCatalog.releases.ContainsKey($publishedCatalog.prerelease)) 'Prerelease channel is not cataloged'
Assert ($publishedCatalog.prerelease -ceq '26.1.5-rc3') 'Prerelease channel did not advance to the reviewed release candidate'
$currentrc3 = $publishedCatalog.releases['26.1.5-rc3']
Assert ($currentrc3.sha256 -ceq '88f0e6bed919ed40c20d28aa1939dce3bb18693c1542eec78a354f66057cb967') '26.1.5-rc3 archive pin changed'
Assert ($currentrc3.commit -ceq '943541ccb6b2b95c158bdb0074c3bfc634722f5e') '26.1.5-rc3 source pin changed'
$servicedRc3 = $publishedCatalog.releases['26.1.4-rc3']
Assert ($servicedRc3.sha256 -ceq '4e352ef3da6a24f8aa9f1bb3ad571751043cb55c54a20e14a29492ece604f9bc') 'Serviced RC3 archive pin changed'
Assert ($servicedRc3.commit -ceq '6ed425cb5cd80611f290c5028ccc6e3e4204e555') 'Serviced RC3 source pin changed'
$rc3 = $publishedCatalog.releases['26.1.3-rc3']
Assert ($rc3.sha256 -ceq '5d9b1ebe834e188a5d3672901e1398047cb10d63837b671b08eff8e2e243620d') 'RC3 archive pin changed'
Assert ($rc3.commit -ceq '2e2a10e57afa6df1edecf56584496cfe2fb88e47') 'RC3 source pin changed'
$currentrc2 = $publishedCatalog.releases['26.1.5-rc2']
Assert ($currentrc2.sha256 -ceq 'b51063881a8797c99d58536acc00ef9af3a7c263ae9b72c512a4b21a5438d82d') '26.1.5-rc2 archive pin changed'
Assert ($currentrc2.commit -ceq 'b5fd9308fcea22ab9831cf7d440b8f7e1b48a6fa') '26.1.5-rc2 source pin changed'
$servicedRc2 = $publishedCatalog.releases['26.1.4-rc2']
Assert ($servicedRc2.sha256 -ceq '69f3460f998ccc6f3852cef169df55ed3fa69870b7f11fdae7f3e766e5af9d17') 'Serviced RC2 archive pin changed'
Assert ($servicedRc2.commit -ceq '71004bfe568bf71b9ef6b75996aca02dd687482c') 'Serviced RC2 source pin changed'
$currentRelease = $publishedCatalog.releases['26.1.3-rc2']
Assert ($currentRelease.sha256 -ceq 'fc2ac4c0d0fa2fca42d54a7b4dafbac5d124449a87880bb39b033d0a97bd77d5') 'Current release archive pin changed'
Assert ($currentRelease.commit -ceq '415ff3affa2851ba893d34e67e955601f440e961') 'Current release source pin changed'
$previousMaintenance = $publishedCatalog.releases['26.1.2-rc2']
Assert ($previousMaintenance.sha256 -ceq '65211142ccd277b34e2380cef14b6e3fbd1af30a1dcb8920559045fd647c6913') 'Previous maintenance archive pin changed'
Assert ($previousMaintenance.commit -ceq '50664cf0c9dae783d5390d2eb64485df93832fd8') 'Previous maintenance source pin changed'
$previousRelease = $publishedCatalog.releases['26.1.1-rc2']
Assert ($previousRelease.sha256 -ceq 'd695d8d3c179b7542a34d99015eaa354a05ac61f2661a5c6fb0b4fa15c6796bc') 'Previous release archive pin changed'
Assert ($previousRelease.commit -ceq 'fcaa760cef15a81925e389b8727b18a2dadd0271') 'Previous release source pin changed'
foreach ($entry in $publishedCatalog.releases.GetEnumerator()) {
    Assert ($entry.Key -cmatch '^[0-9]{2}\.[0-9]+\.[0-9]+(?:-(?:rc|m)[0-9]+)?$') 'Catalog version is invalid'
    Assert ($entry.Value.sha256 -cmatch '^[0-9a-f]{64}$') 'Catalog archive digest is invalid'
    Assert ($entry.Value.commit -cmatch '^[0-9a-f]{40}$') 'Catalog source commit is invalid'
}
function Invoke-CaravelDotnet([string[]]$Arguments) {
    switch ($Arguments[0]) {
        '--list-sdks' { if ($script:badSdk) { '9.0.100 [fixture]' } else { '10.0.402 [fixture]' } }
        '--version' { if ($script:badSelectedSdk) { '11.0.100-preview.1' } else { '10.0.402' } }
        'tool' {
            if ($Arguments[1] -eq 'install') {
                $script:installs++
                if ($script:failInstall) { throw 'simulated install failure' }
                $config = $Arguments[[array]::IndexOf($Arguments, '--configfile') + 1]
                $text = Get-Content $config -Raw
                Assert ($text.Contains('<clear/>') -and $text.Contains('packageSourceMapping')) 'Feed isolation absent'
                $toolPath = $Arguments[[array]::IndexOf($Arguments, '--tool-path') + 1]
                if (!$script:omitCommand) {
                    $commandName = if ($IsWindows) { 'caravel.exe' } else { 'caravel' }
                    'fixture bytes; never executed' | Set-Content -LiteralPath (Join-Path $toolPath $commandName)
                }
                'fixture install'
            } else { 'clinimatix.caravel.bosun 26.1.1-rc2 caravel' }
        }
        default { throw 'Unexpected dotnet invocation' }
    }
}
# Build a synthetic NuGet package/release archive and pin it in the fixture catalog.
$feed = New-Item -ItemType Directory (Join-Path $sandbox 'input')
$pkgdir = New-Item -ItemType Directory (Join-Path $sandbox 'package')
$commit = '1111111111111111111111111111111111111111'
@"
<package><metadata><id>Clinimatix.Caravel.Bosun</id><version>26.1.1-rc2</version><repository url="https://github.com/Clinimatix/Caravel" commit="$commit"/></metadata></package>
"@ | Set-Content (Join-Path $pkgdir 'Bosun.nuspec')
$package = Join-Path $feed 'Clinimatix.Caravel.Bosun.26.1.1-rc2.nupkg'
[IO.Compression.ZipFile]::CreateFromDirectory($pkgdir, $package)
$script:fixtureArchive = Join-Path $sandbox 'fixture.zip'
[IO.Compression.ZipFile]::CreateFromDirectory($feed, $script:fixtureArchive)
$script:fixtureHash = (Get-FileHash $script:fixtureArchive).Hash
function Get-CaravelInstallerCatalog { @{ stable = $null; prerelease = '26.1.1-rc2'; releases = @{ '26.1.1-rc2' = @{ sha256 = $script:fixtureHash; commit = '1111111111111111111111111111111111111111' } } } }
function Receive-CaravelArchive([string]$Uri, [string]$Destination) {
    $script:downloads++
    Assert ($Uri -ceq 'https://github.com/Clinimatix/Caravel/releases/download/v26.1.1-rc2/Clinimatix.Caravel.26.1.1-rc2.packages.zip') 'Unpinned URL'
    Copy-Item -LiteralPath $script:fixtureArchive -Destination $Destination
}
try {
    $root = Join-Path $sandbox 'tools & spaces'
    MustFail { Install-CaravelBosun -InstallRoot $root } 'No reviewed stable'
    MustFail { Install-CaravelBosun -Version '../escape' -InstallRoot $root } 'reviewed installer catalog'
    $script:badSdk = $true
    MustFail { Install-CaravelBosun -Channel prerelease -InstallRoot $root } '.NET 10 SDK'
    $script:badSdk = $false
    $script:badSelectedSdk = $true
    MustFail { Install-CaravelBosun -Channel prerelease -InstallRoot $root } 'current directory must select'
    $script:badSelectedSdk = $false
    Install-CaravelBosun -Channel prerelease -InstallRoot $root
    Install-CaravelBosun -Version '26.1.1-rc2' -InstallRoot $root
    Assert ($script:installs -eq 1 -and $script:downloads -eq 1) 'Repeat invocation installed/downloaded again'
    $commandName = if ($IsWindows) { 'caravel.exe' } else { 'caravel' }
    $installedCommand = Join-Path $root "26.1.1-rc2/$commandName"
    Remove-Item -LiteralPath $installedCommand
    MustFail { Install-CaravelBosun -Channel prerelease -InstallRoot $root } 'Existing installation is incomplete'
    Assert ($script:installs -eq 1 -and $script:downloads -eq 1) 'Incomplete repeat mutated the installation'
    'fixture bytes; never executed' | Set-Content -LiteralPath $installedCommand
    Assert ($env:NUGET_PACKAGES -ceq $originalPackages) 'Process cache setting leaked'
    $unknown = Join-Path $sandbox 'unknown/26.1.1-rc2'
    New-Item -ItemType Directory $unknown -Force | Out-Null
    'preserve' | Set-Content (Join-Path $unknown 'unrelated')
    MustFail { Install-CaravelBosun -Channel prerelease -InstallRoot (Split-Path $unknown) } 'no installer receipt'
    Assert (Test-Path (Join-Path $unknown 'unrelated')) 'Unknown content lost'
    $badRoot = Join-Path $sandbox 'failed'
    $script:failInstall = $true
    MustFail { Install-CaravelBosun -Channel prerelease -InstallRoot $badRoot } 'simulated install failure'
    Assert (!(Test-Path (Join-Path $badRoot '26.1.1-rc2'))) 'Partial install retained'
    $script:failInstall = $false
    Install-CaravelBosun -Channel prerelease -InstallRoot $badRoot
    $script:omitCommand = $true
    $missingCommandRoot = Join-Path $sandbox 'missing-command'
    MustFail { Install-CaravelBosun -Channel prerelease -InstallRoot $missingCommandRoot } 'identity or command did not match'
    Assert (!(Test-Path (Join-Path $missingCommandRoot '26.1.1-rc2'))) 'Missing-command install was retained'
    $script:omitCommand = $false
    $script:fixtureHash = '0' * 64
    MustFail { Install-CaravelBosun -Channel prerelease -InstallRoot (Join-Path $sandbox 'hashfail') } 'checksum mismatch'
    $script:fixtureHash = (Get-FileHash $script:fixtureArchive).Hash
    $release = @{sha256 = $script:fixtureHash; commit = '2' * 40}
    MustFail { Export-CaravelBosun $script:fixtureArchive $feed '26.1.1-rc2' $release } 'provenance mismatch'
    Assert ($env:NUGET_PACKAGES -ceq $originalPackages) 'Failure cache setting leaked'
    # Exercise the real bounded transport retry implementation with a fake HTTP boundary.
    $script:attempts = 0
    function Invoke-WebRequest { $script:attempts++; throw 'transport fixture failure' }
    function Start-Sleep { }
    MustFail { & $receiveImplementation 'https://example.invalid/fixture' (Join-Path $sandbox 'unused') } 'after three attempts'
    Assert ($script:attempts -eq 3) 'Download retry budget was not three'
    if (!$IsWindows) {
        $linkTarget = New-Item -ItemType Directory (Join-Path $sandbox 'link-target')
        $linkPath = Join-Path $sandbox 'linked-root'
        New-Item -ItemType SymbolicLink -Path $linkPath -Target $linkTarget.FullName | Out-Null
        try { MustFail { Install-CaravelBosun -Channel prerelease -InstallRoot $linkPath } 'must not contain links' }
        finally { Remove-Item -LiteralPath $linkPath }
        Assert (!(Test-Path (Join-Path $linkTarget '26.1.1-rc2'))) 'Link target was modified'
    }
    # A valid ZIP/hash is insufficient when the package manifest is absent or malformed.
    foreach ($manifest in @('missing', 'malformed')) {
        $packageDir = New-Item -ItemType Directory (Join-Path $sandbox "$manifest-package")
        if ($manifest -eq 'malformed') { '<package>' | Set-Content (Join-Path $packageDir 'broken.nuspec') }
        else { 'fixture' | Set-Content (Join-Path $packageDir 'README.txt') }
        $archiveFeed = New-Item -ItemType Directory (Join-Path $sandbox "$manifest-feed")
        [IO.Compression.ZipFile]::CreateFromDirectory($packageDir, (Join-Path $archiveFeed 'Clinimatix.Caravel.Bosun.26.1.1-rc2.nupkg'))
        $archive = Join-Path $sandbox "$manifest.zip"
        [IO.Compression.ZipFile]::CreateFromDirectory($archiveFeed, $archive)
        $outputFeed = New-Item -ItemType Directory (Join-Path $sandbox "$manifest-output")
        $pin = @{sha256 = (Get-FileHash $archive).Hash; commit = $commit}
        $rejected = $false
        try { Export-CaravelBosun $archive $outputFeed '26.1.1-rc2' $pin } catch { $rejected = $true }
        Assert $rejected "Accepted $manifest package manifest"
    }
    Write-Output 'PASS: stable/pinned validation, SDK failure, verified package/provenance, isolated feeds, repeat, failure recovery, unknown-directory preservation, cache restoration.'
} finally {
    # Fixed task-created absolute root only.
    Remove-Item -LiteralPath $sandbox -Recurse -Force
}

# Isolate function mocks in a child scope so neither suite leaks its fake HTTP boundary.
& "$PSScriptRoot/Test-InstallerArchive.Tests.ps1"
