param(
    [ValidateSet('sqlite', 'sqlserver', 'postgres')][string]$Provider = 'sqlite',
    [switch]$Browser,
    [switch]$VerifyBosunShutdown,
    [string]$CandidatePackageDirectory
)

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot
[xml]$centralPackages = Get-Content -LiteralPath (Join-Path $root 'Directory.Packages.props') -Raw
$azureCorePins = @($centralPackages.Project.ItemGroup.PackageVersion | Where-Object Include -CEQ 'Azure.Core')
if ($azureCorePins.Count -ne 1 -or [string]::IsNullOrWhiteSpace($azureCorePins[0].Version)) {
    throw 'Expected one explicit central Azure.Core version.'
}
$azureCoreVersion = [string]$azureCorePins[0].Version
$azureCoreEvidence = [ordered]@{
    provider = $Provider
    expectedVersion = $azureCoreVersion
    generatedPin = @()
    resolvedApplication = @()
    resolvedTests = @()
    completed = $false
}
$run = Join-Path ([IO.Path]::GetTempPath()) ('caravel identity starter ' + [guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $run
if (-not $IsWindows) {
    # NuGet project graphs must use one physical path, including through macOS /var symlinks.
    Push-Location -LiteralPath $run
    try {
        $physicalPath = & /bin/pwd -P
        if ($LASTEXITCODE -ne 0 -or $physicalPath -isnot [string] -or
            -not [IO.Path]::IsPathFullyQualified($physicalPath)) { throw 'Cannot resolve the test directory physical path.' }
        $run = $physicalPath.Trim()
    } finally { Pop-Location }
}
$packages = Join-Path $run 'packages'
$tool = Join-Path $run 'tool'
$tests = Join-Path $run 'Tests'
$app = Join-Path $run 'Workbench'
$evidence = Join-Path $root ('artifacts/identity-starter-evidence/' + $Provider + '-' + [IO.Path]::GetFileName($run).Replace('caravel identity starter ', ''))
$sqlClientEvidence = [ordered]@{
    provider = $Provider
    expectedVersion = '6.1.8'
    generatedPin = $null
    resolvedApplication = @()
    resolvedTests = @()
    securityCaseCount = 0
    securityPassedCount = 0
    completed = $false
    trx = @()
}
$null = New-Item -ItemType Directory -Path $packages, $tool, $tests
$variables = @('NUGET_PACKAGES', 'DOTNET_GENERATE_ASPNET_CERTIFICATE', 'Caravel__DatabaseProvider', 'Caravel__IdentityDatabase', 'CARAVEL_IDENTITY_TEST_PROVIDER')
if ($CandidatePackageDirectory) { $CandidatePackageDirectory = (Resolve-Path -LiteralPath $CandidatePackageDirectory).Path }
$previous = @{}
foreach ($variable in $variables) { $previous[$variable] = [Environment]::GetEnvironmentVariable($variable) }
function Invoke-Checked([string]$Executable, [string[]]$Arguments) {
    & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Executable failed with exit code $LASTEXITCODE." }
}

Push-Location $root
try {
    $env:DOTNET_GENERATE_ASPNET_CERTIFICATE = 'false'
    $components = @('Core', 'AspNetCore', 'Clarion', 'Auth', 'Queues', 'Mail', 'Bosun')
    $candidateHashes = @{}
    if ($CandidatePackageDirectory) {
        [xml]$properties = Get-Content -LiteralPath (Join-Path $root 'Directory.Build.props') -Raw
        $candidateVersion = [string]$properties.Project.PropertyGroup.Version
        $supplied = @(Get-ChildItem -LiteralPath $CandidatePackageDirectory -Filter '*.nupkg' -File -Recurse)
        foreach ($name in $components) {
            $fileName = "Clinimatix.Caravel.$name.$candidateVersion.nupkg"
            $matches = @($supplied | Where-Object Name -CEQ $fileName)
            if ($matches.Count -ne 1) { throw "Expected one supplied candidate package: $fileName" }
            Copy-Item -LiteralPath $matches[0].FullName -Destination $packages
            $candidateHashes[$name] = (Get-FileHash -LiteralPath $matches[0].FullName -Algorithm SHA256).Hash
            if ((Get-FileHash -LiteralPath (Join-Path $packages $fileName) -Algorithm SHA256).Hash -ne $candidateHashes[$name]) {
                throw "Copied candidate bytes differ: $fileName"
            }
        }
    } else {
        foreach ($name in $components) {
            Invoke-Checked dotnet @('pack', "src/Caravel.$name/Caravel.$name.csproj", '-c', 'Release', '--no-restore', '-o', $packages)
        }
    }
    & (Join-Path $PSScriptRoot 'Test-PackagePaths.ps1') -PackageDirectory $packages
    $version = (Get-ChildItem -LiteralPath $packages -Filter 'Clinimatix.Caravel.Bosun.*.nupkg').BaseName.Substring('Clinimatix.Caravel.Bosun.'.Length)
    $feed = Join-Path $run 'NuGet.Config'
    $escaped = [Security.SecurityElement]::Escape($packages)
    @"
<configuration><packageSources><clear/><add key="local" value="$escaped"/><add key="nuget.org" value="https://api.nuget.org/v3/index.json"/></packageSources><packageSourceMapping><clear/><packageSource key="local"><package pattern="Clinimatix.Caravel.*"/></packageSource><packageSource key="nuget.org"><package pattern="*"/></packageSource></packageSourceMapping></configuration>
"@ | Set-Content -LiteralPath $feed
    $env:NUGET_PACKAGES = Join-Path $run 'cache'
    Invoke-Checked dotnet @('tool', 'install', 'Clinimatix.Caravel.Bosun', '--version', $version, '--tool-path', $tool, '--configfile', $feed)
    $cli = Join-Path $tool $(if ($IsWindows) { 'caravel.exe' } else { 'caravel' })
    $manifestArguments = @{ ToolPath = $cli; BosunPackagePath = (Join-Path $packages "Clinimatix.Caravel.Bosun.$version.nupkg") }
    if ($env:GITHUB_SHA) { $manifestArguments.ExpectedRepositoryCommit = $env:GITHUB_SHA }
    & (Join-Path $PSScriptRoot 'Test-InstalledManifest.ps1') @manifestArguments
    if ($VerifyBosunShutdown) {
        if (-not $CandidatePackageDirectory) { throw 'The shutdown check requires downloaded candidate packages.' }
        $installed = @(Get-ChildItem -LiteralPath $tool -Recurse -Force -File -Filter 'Caravel.Bosun.dll')
        if ($installed.Count -ne 1) { throw 'Expected one installed Bosun assembly.' }
        $fixture = Join-Path $root 'tests/fixtures/InstalledBosunShutdown/InstalledBosunShutdown.csproj'
        $assemblyPath = "-p:BosunInstallDirectory=$($installed[0].DirectoryName)"
        $results = Join-Path $run 'shutdown-results'
        $lockPath = "-p:NuGetLockFilePath=$(Join-Path $run 'shutdown-packages.lock.json')"
        Invoke-Checked dotnet @('restore', $fixture, '--configfile', $feed, $assemblyPath, $lockPath)
        Invoke-Checked dotnet @('restore', $fixture, '--locked-mode', '--configfile', $feed, $assemblyPath, $lockPath)
        Invoke-Checked dotnet @('test', $fixture, '-c', 'Release', '--no-restore', $assemblyPath,
            '--filter', 'FullyQualifiedName~DevCommandTests.WorkerExitStopsWatcherTreeAndReturnsFailure',
            '--logger', 'trx;LogFileName=shutdown.trx', '--results-directory', $results)
        $tested = Join-Path (Split-Path $fixture) 'bin/Release/net10.0/Caravel.Bosun.dll'
        if ((Get-FileHash $tested).Hash -ne (Get-FileHash $installed[0].FullName).Hash) {
            throw 'The tested Bosun assembly differs from the installed package.'
        }
        [xml]$receipt = Get-Content -LiteralPath (Join-Path $results 'shutdown.trx') -Raw
        $cases = @($receipt.TestRun.Results.UnitTestResult)
        if ($cases.Count -ne 2 -or @($cases | Where-Object outcome -ne 'Passed').Count) {
            throw 'Expected both worker-exit shutdown cases to pass.'
        }
    }
    Set-Location -LiteralPath $run
    Invoke-Checked $cli @('new', 'Workbench', '--stack', 'identity')
    [xml]$generatedProject = Get-Content -LiteralPath (Join-Path $app 'Workbench.csproj') -Raw
    $generatedAzureCore = @($generatedProject.Project.ItemGroup.PackageReference | Where-Object Include -CEQ 'Azure.Core')
    $azureCoreEvidence.generatedPin = @($generatedAzureCore | ForEach-Object { [string]$_.Version })
    if ($generatedAzureCore.Count -ne 1 -or $generatedAzureCore[0].Version -cne $azureCoreVersion) {
        throw "Generated Identity starter must pin central Azure.Core $azureCoreVersion."
    }
    $sqlClientPins = @($generatedProject.Project.ItemGroup.PackageReference | Where-Object Include -CEQ 'Microsoft.Data.SqlClient')
    $sqlClientEvidence.generatedPin = @($sqlClientPins | ForEach-Object { [string]$_.Version })
    if ($sqlClientPins.Count -ne 1 -or $sqlClientPins[0].Version -cne '6.1.8') {
        throw 'Generated Identity starter must pin Microsoft.Data.SqlClient 6.1.8.'
    }
    foreach ($relative in @('.config/dotnet-tools.json', 'Properties/launchSettings.json',
        'Database/Identity/IdentityContextModelSnapshot.cs', 'Database/Queue/QueueDbContextModelSnapshot.cs')) {
        if (-not (Test-Path -LiteralPath (Join-Path $app $relative) -PathType Leaf)) { throw "Generated nested file is missing: $relative" }
    }
    if (-not $IsWindows -and @(Get-ChildItem -LiteralPath $app -File -Recurse | Where-Object { $_.Name.Contains('\') }).Count) {
        throw 'Generated filenames contain a Windows directory separator.'
    }
    $env:Caravel__DatabaseProvider = $Provider
    $env:CARAVEL_IDENTITY_TEST_PROVIDER = $Provider
    $env:Caravel__IdentityDatabase = if ($Provider -eq 'sqlite') { Join-Path $run 'must-not-exist.db' } else {
        $variable = if ($Provider -eq 'sqlserver') { 'CARAVEL_TEST_SQLSERVER' } else { 'CARAVEL_TEST_POSTGRES' }
        $value = [Environment]::GetEnvironmentVariable($variable)
        if (-not $value) { throw "Set $variable to a disposable loopback server." }
        $value
    }
    Set-Location -LiteralPath $app
    if ($Provider -ne 'sqlite') {
        # EF's source-file discovery can reuse an excluded snapshot; move this never-applied bundle outside the project.
        $migrationSource = (Resolve-Path -LiteralPath (Join-Path $app 'Database')).Path
        $migrationArchive = [IO.Path]::GetFullPath((Join-Path $run 'bundled-sqlite-migrations'))
        $runRoot = [IO.Path]::GetFullPath($run) + [IO.Path]::DirectorySeparatorChar
        foreach ($target in @($migrationSource, $migrationArchive)) {
            if (-not $target.StartsWith($runRoot, [StringComparison]::OrdinalIgnoreCase)) { throw 'Migration paths must remain inside this owned test run.' }
        }
        Move-Item -LiteralPath $migrationSource -Destination $migrationArchive
    }
    Invoke-Checked dotnet @('restore', '--configfile', $feed)
    Invoke-Checked dotnet @('restore', '--locked-mode', '--configfile', $feed)
    $assets = Get-Content -LiteralPath (Join-Path $app 'obj/project.assets.json') -Raw | ConvertFrom-Json
    $azureCoreEvidence.resolvedApplication = @($assets.libraries.PSObject.Properties.Name | Where-Object { $_ -like 'Azure.Core/*' })
    if ($azureCoreEvidence.resolvedApplication.Count -ne 1 -or $azureCoreEvidence.resolvedApplication[0] -cne "Azure.Core/$azureCoreVersion") {
        throw 'Generated Identity starter restored an unexpected Azure.Core version.'
    }
    $sqlClientLibraries = @($assets.libraries.PSObject.Properties.Name | Where-Object { $_ -like 'Microsoft.Data.SqlClient/*' })
    $sqlClientEvidence.resolvedApplication = $sqlClientLibraries
    if ($sqlClientLibraries.Count -ne 1 -or $sqlClientLibraries[0] -cne 'Microsoft.Data.SqlClient/6.1.8') {
        throw 'Generated Identity starter restored an unexpected Microsoft.Data.SqlClient version.'
    }
    Invoke-Checked dotnet @('tool', 'restore', '--configfile', $feed)
    if ($CandidatePackageDirectory) {
        foreach ($name in $components) {
            $id = "clinimatix.caravel.$name".ToLowerInvariant()
            $consumed = if ($name -eq 'Bosun') { Join-Path $tool ".store/$id/$version/$id/$version/$id.$version.nupkg" }
                else { Join-Path $env:NUGET_PACKAGES "$id/$version/$id.$version.nupkg" }
            if ((Get-FileHash -LiteralPath $consumed -Algorithm SHA256).Hash -ne $candidateHashes[$name]) {
                throw "Installed package differs from supplied candidate: $id"
            }
        }
        $candidateHashes | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $run 'consumed-candidate-sha256.json')
    }
    if ($Provider -ne 'sqlite') {
        Invoke-Checked dotnet @('ef', 'migrations', 'add', 'InitialIdentity', '--context', 'IdentityContext', '--output-dir', 'Database/Identity')
        Invoke-Checked dotnet @('ef', 'migrations', 'add', 'InitialQueue', '--context', 'QueueDbContext', '--output-dir', 'Database/Queue')
    }
    Invoke-Checked $cli @('route:list', '--json')
    if ($Provider -eq 'sqlite' -and (Test-Path -LiteralPath $env:Caravel__IdentityDatabase)) { throw 'Generation or route inspection created a database.' }
    foreach ($file in @('WorkItemApplicationTests.cs', 'IdentityTestDatabase.cs', 'AccountRecipientTests.cs')) {
        (Get-Content -LiteralPath (Join-Path $root "tests/Caravel.Identity.Tests/$file") -Raw).Replace('Caravel.IdentitySample', 'WorkbenchApplication') | Set-Content -LiteralPath (Join-Path $tests $file)
    }
    Copy-Item -LiteralPath (Join-Path $root 'tests/Caravel.Provider.Tests/SqlClientSecurityTests.cs') -Destination $tests
    foreach ($file in @('IdentityStarterFixture.cs', 'IdentityStarterLifecycleTests.cs')) {
        (Get-Content -LiteralPath (Join-Path $root "tests/fixtures/$file") -Raw).Replace('Caravel.IdentitySample', 'WorkbenchApplication') | Set-Content -LiteralPath (Join-Path $tests $file)
    }
    @'
<Project Sdk="Microsoft.NET.Sdk"><PropertyGroup><TargetFramework>net10.0</TargetFramework><Nullable>enable</Nullable><ImplicitUsings>enable</ImplicitUsings><IsTestProject>true</IsTestProject></PropertyGroup><ItemGroup><ProjectReference Include="../Workbench/Workbench.csproj"/><PackageReference Include="Microsoft.AspNetCore.Mvc.Testing" Version="10.0.15"/><PackageReference Include="Microsoft.NET.Test.Sdk" Version="18.10.1"/><PackageReference Include="xunit" Version="2.9.3"/><PackageReference Include="xunit.runner.visualstudio" Version="4.0.0"/></ItemGroup></Project>
'@ | Set-Content -LiteralPath (Join-Path $tests 'StarterTests.csproj')
    '<Solution><Project Path="Workbench/Workbench.csproj"/><Project Path="Tests/StarterTests.csproj"/></Solution>' | Set-Content -LiteralPath (Join-Path $run 'StarterQualification.slnx')
    Invoke-Checked dotnet @('restore', (Join-Path $tests 'StarterTests.csproj'), '--configfile', $feed)
    $testAssets = Get-Content -LiteralPath (Join-Path $tests 'obj/project.assets.json') -Raw | ConvertFrom-Json
    $azureCoreEvidence.resolvedTests = @($testAssets.libraries.PSObject.Properties.Name | Where-Object { $_ -like 'Azure.Core/*' })
    if ($azureCoreEvidence.resolvedTests.Count -ne 1 -or $azureCoreEvidence.resolvedTests[0] -cne "Azure.Core/$azureCoreVersion") {
        throw 'Generated Identity starter tests restored an unexpected Azure.Core version.'
    }
    $sqlClientEvidence.resolvedTests = @($testAssets.libraries.PSObject.Properties.Name | Where-Object { $_ -like 'Microsoft.Data.SqlClient/*' })
    if ($sqlClientEvidence.resolvedTests.Count -ne 1 -or $sqlClientEvidence.resolvedTests[0] -cne 'Microsoft.Data.SqlClient/6.1.8') {
        throw 'Generated Identity starter tests restored an unexpected Microsoft.Data.SqlClient version.'
    }
    Invoke-Checked dotnet @('test', (Join-Path $tests 'StarterTests.csproj'), '-c', 'Release', '--no-restore', '--logger', 'trx', '--results-directory', (Join-Path $run 'results'))
    $results = @(Get-ChildItem -LiteralPath (Join-Path $run 'results') -Filter '*.trx' | ForEach-Object { ([xml](Get-Content -LiteralPath $_.FullName -Raw)).TestRun.Results.UnitTestResult })
    if ($results.Count -eq 0 -or @($results | Where-Object outcome -ne 'Passed').Count -gt 0) { throw 'Generated application qualification requires executed passing tests without skips.' }
    $securityResults = @($results | Where-Object { $_.testName -clike 'Caravel.Provider.Tests.SqlClientSecurityTests.*' })
    if ($securityResults.Count -ne 20 -or @($securityResults | Where-Object outcome -ne 'Passed').Count -gt 0) {
        throw 'Generated application qualification requires all 20 SqlClient security cases to pass.'
    }
    if ($Browser) {
        $previousBrowserRoot = $env:CARAVEL_BROWSER_APP_ROOT
        try {
            $env:CARAVEL_BROWSER_APP_ROOT = $app
            Invoke-Checked node @('--test', (Join-Path $root 'tests/browser/work-items.browser.test.cjs'))
        } finally { $env:CARAVEL_BROWSER_APP_ROOT = $previousBrowserRoot }
    }
    $sqlClientEvidence.completed = $true
    $azureCoreEvidence.completed = $true
    Write-Output "Installed Identity starter passed against ${Provider}. Synthetic artifacts: $run"
} finally {
    try {
        # Retain only bounded test evidence, never the generated app, cache, settings or connection strings.
        $null = New-Item -ItemType Directory -Path $evidence
        $resultDirectory = Join-Path $run 'results'
        $trxFiles = if (Test-Path -LiteralPath $resultDirectory -PathType Container) {
            @(Get-ChildItem -LiteralPath $resultDirectory -Filter '*.trx' -File)
        } else { @() }
        if ($trxFiles.Count -gt 8 -or ($trxFiles | Measure-Object Length -Sum).Sum -gt 16MB -or
            @($trxFiles | Where-Object Length -gt 8MB).Count) { throw 'Starter test evidence exceeds its retention limits.' }
        foreach ($file in $trxFiles) {
            [xml]$resultDocument = Get-Content -LiteralPath $file.FullName -Raw
            $securityCases = @($resultDocument.TestRun.Results.UnitTestResult | Where-Object { $_.testName -clike 'Caravel.Provider.Tests.SqlClientSecurityTests.*' })
            $sqlClientEvidence.securityCaseCount += $securityCases.Count
            $sqlClientEvidence.securityPassedCount += @($securityCases | Where-Object outcome -eq 'Passed').Count
            Copy-Item -LiteralPath $file.FullName -Destination $evidence
            $sqlClientEvidence.trx += [ordered]@{ file = $file.Name; sha256 = (Get-FileHash -LiteralPath (Join-Path $evidence $file.Name) -Algorithm SHA256).Hash }
        }
    } finally {
        try {
            if (Test-Path -LiteralPath $evidence -PathType Container) {
                $sqlClientEvidence | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $evidence 'sqlclient-summary.json')
                $azureCoreEvidence | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $evidence 'azure-core-summary.json')
            }
        } finally {
            foreach ($variable in $variables) { [Environment]::SetEnvironmentVariable($variable, $previous[$variable]) }
            Pop-Location
        }
    }
}
