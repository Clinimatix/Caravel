# Install Bosun with PowerShell

For stable Bosun, run `dotnet tool install --global Clinimatix.Caravel.Bosun --version 26.1.6` and check `caravel --version`. See [NuGet instructions](RELEASE-POLICY.md#installing-stable-packages). The website installer has a separate catalog. Check that it lists your exact version before using it. The prerelease channel selects a preview.

Inspect the [installer source](../scripts/install.ps1) and verify the digest for your chosen revision before
executing it. Existing applications need their own dependency, recovery-handler and
deployed-runtime updates; see [security maintenance](DEPENDENCY-MAINTENANCE.md).

## Choose and inspect the installer

From the repository root, use PowerShell 7 and a patched .NET 10 SDK. Run `dotnet --version` in the installer directory to check the selected SDK. For the 10.0.4xx band, use 10.0.405 or a later servicing patch.
Follow the [serviced runtime policy](DEPENDENCY-MAINTENANCE.md) for security updates. Run as
your ordinary user. The installer never elevates, changes execution policy, installs an SDK,
changes PATH or changes persistent NuGet configuration. If your policy blocks scripts,
follow your organization's approved signing/execution process; do not bypass it.

For the repository installer that introduced 26.1.6, verify SHA-256
`5afa96648bd82b198a412bf1e11c7bd8525bc6024533236617cf71923135f26d`
**before executing it**. If the digest differs, stop and check the reviewed source for that revision. A checksum downloaded from
the same endpoint alone provides no independent authenticity assurance.

```powershell
Copy-Item ./scripts/install.ps1 ./caravel-install.ps1
Get-FileHash ./caravel-install.ps1 -Algorithm SHA256
Get-Content ./caravel-install.ps1
# After verifying the digest and inspecting the script:
./caravel-install.ps1 -Channel stable
```

To select a specific preview, run the verified script with `-Version`:

```powershell
./caravel-install.ps1 -Version 26.1.5-rc3
```

Avoid piping an unverified download into `Invoke-Expression`. The script's embedded catalog
pins immutable release ZIP SHA-256 values and source commits. It downloads only from the
Caravel GitHub releases path, checks the archive checksum, then validates Bosun's package
ID, exact version, repository URL and source commit. It never downloads another script.
NuGet resolves third-party dependencies from nuget.org using normal NuGet validation;
Caravel packages are mapped exclusively to the verified local feed with an isolated cache.

The archive must contain exactly one Bosun package at its expected top-level path. Nested,
duplicate or differently cased package entries are rejected. Only that entry is copied;
other archive paths are never extracted. Its single package manifest must parse without
DTDs and match the pinned identity and source. Offline fixtures cover these rejection
boundaries and transport retry orchestration with a fake HTTP boundary, without executing
package payloads.

## Channels and repeated calls

The repository script defaults to stable 26.1.6. Use `-Channel prerelease` for 26.1.5-rc3 or `-Version 26.1.5-rc2` for RC2. Use `./caravel-install.ps1 -Version 26.1.6` for an exact stable pin. Use `-Version` only for an exact entry in the verified script.

The default destination is `$HOME/.caravel/tools/<version>`; `-InstallRoot <directory>`
selects another writable root. Invoke the printed full path, for example:

```powershell
& "$HOME/.caravel/tools/26.1.6/caravel" version
& "$HOME/.caravel/tools/26.1.6/caravel" new MyApp
```

Earlier version directories remain available for rollback. Repeating the same version
checks its receipt, command file and `dotnet tool list`, then returns without download or reinstall.
Unknown or inconsistent existing directories are preserved and rejected; inspect them or
choose a different root. A receipt is local state, not a tamper-proof attestation.

Downloads receive at most three attempts. Integrity and provenance failures stop before
installation. Tool installation runs once; failure removes only the newly created version
directory and temporary files, restores the process cache setting and propagates the error.
Retry deliberately after fixing the reported problem. An abrupt process termination may
leave an incomplete directory; inspect it and choose a fresh root rather than overwriting
unknown contents. User/project feeds, dependency locks and earlier installations are untouched.
