# Upgrading to 26.1.6

Use [26.1.6](https://github.com/Clinimatix/Caravel/releases/tag/v26.1.6) on .NET 10 from [NuGet](https://www.nuget.org/profiles/Clinimatix) or the [release ZIP](RELEASE-POLICY.md#using-a-release-zip).

## Moving from RC2 or RC3 to 26.1.6

Save your deployed build, Bosun version, package references, central pins and lock files. Back up application data and rehearse migrations on a database copy. If you are staying on RC2 or RC3, keep the matching [RC2](https://github.com/Clinimatix/Caravel/releases/tag/v26.1.5-rc2) or [RC3](https://github.com/Clinimatix/Caravel/releases/tag/v26.1.5-rc3) pins.

Before restoring, set every direct `Clinimatix.Caravel.*` reference to `26.1.6`. Check each project and `Directory.Packages.props`. Updating Bosun alone leaves existing apps and generated code as they were.

- If you only use Caravel's `IMailSender.SendAsync`, keep that call. Remove unused MailKit and MimeKit 4.x references and central pins. A direct MailKit 4 pin can force a downgrade. Full MimeKit 4 alongside MimeKit.Core 5 can cause duplicate `MimeMessage` definitions.
- For direct SMTP, reference MailKit 5.2.1. For a `MimeKit.MimeMessage` named `message`, send with `await client.SendAsync(new MailKit.SendRequest(message), cancellationToken);`.
- MailKit brings in MimeKit.Core. For full MIME cryptography, explicitly reference MimeKit 5.2.1. Declare BouncyCastle directly if your code uses it. Align direct `System.Security.Cryptography.Pkcs` pins with 10.0.16 on .NET 10, including in previously generated Identity projects.

See [Moving from MailKit 4 to 5](MAIL.md#moving-from-mailkit-4-to-5) for the complete migration.

## Update package pins and locks

Keep all first-party `Clinimatix.Caravel.*` package references on the same exact version. Update every reference you use, including central package versions in `Directory.Packages.props` if applicable. For example:

```powershell
dotnet add package Clinimatix.Caravel.AspNetCore --version 26.1.6 --no-restore
dotnet add package Clinimatix.Caravel.Auth --version 26.1.6 --no-restore
dotnet add package Clinimatix.Caravel.Queues --version 26.1.6 --no-restore
dotnet tool update --global Clinimatix.Caravel.Bosun --version 26.1.6
```

For a manifest-managed Bosun tool, use `dotnet tool update Clinimatix.Caravel.Bosun --version 26.1.6` in its manifest directory. Update only tools and packages your application uses. Caravel namespaces and the `caravel` command stay the same.

Regenerate dependency locks deliberately, inspect the changes and commit them alongside version pins:

```powershell
dotnet restore --use-lock-file --force-evaluate
dotnet restore --locked-mode
dotnet build --no-restore
```

Confirm that the global command `caravel --version` or the local command `dotnet tool run caravel -- --version` reports `26.1.6`. Test SMTP and queue delivery. Run your application's tests and verify sign-in, command retries and worker recovery with disposable data. Keep the previous package pins, locks and application revision for rollback. Rolling back package versions does not roll back application data or migrations.

## Existing applications and schemas

For upgrades from RC1, compare the Identity and queue tables with your target schemas before deployment. The new workspace, work-item, attributed-history and receipt models are application-owned examples; they are not automatically installed by upgrading a library.

The repository's `samples/Caravel.Identity` adds the explicit `20261003051001_AddWorkItems` migration to `IdentityContext`. If you run that updated sample against an existing sample database, inspect the additive migration and apply it deliberately using the [backend setup commands](BACKEND-SAMPLE.md#prepare-the-two-database-contexts). Keep its existing migration history. Adapted applications should define and review their own native migrations, including the outbox model if adopting transactional notices. Runtime startup never migrates a database.

The [authorized-command guide](AUTHORIZED-COMMANDS.md) explains current membership checks, version preconditions, semantic retry receipts and notice eligibility. Keep those boundaries together when copying or adapting the example. A successful command means business data and dispatch intent committed; it does not promise exactly-once external delivery.

## Try the Identity starter in a new directory

```powershell
caravel new MyWorkspace --stack identity
```

The generator refuses an existing destination. It does not overwrite or upgrade your application. Generate separately and review the editable C# and browser code before adopting it. Existing Razor and API starter choices remain available.

Follow the new application's README: restore packages and local tools, choose a disposable database, explicitly apply both Identity and queue migrations, supply synthetic credentials through process environment variables, and run the Development-only account/workspace seed commands. Workers are opt-in and mail is captured locally. Generation creates no database, account, credential or cloud resource.

Bundled migrations target SQLite. For SQL Server or PostgreSQL in a **new, never-migrated** generated app, first move the bundled `Database` directory outside the project, select `Caravel__DatabaseProvider` and your own connection string, then generate and review native migrations for both contexts. The generated README gives the commands. Never apply SQLite migrations to a server database or discard an existing application's applied migration history.

The small browser UI supports password sign-in/sign-out and work items. Registration is disabled by default; full registration, recovery and MFA screens are not generated. Account endpoints remain available, but you own the pages and confirmation/reset URLs. External OIDC/bearer identity and production mail require deliberate application integration and qualification.

## Opt into Azure Blob storage

```powershell
dotnet add package Clinimatix.Caravel.Storage.Azure --version 26.1.6
```

The new package is optional. Core, Bosun and local storage remain independent of Azure. Supply your own `BlobContainerClient` for an existing container; registration never provisions resources or discovers credentials.

Follow [Azure Blob storage](AZURE-STORAGE.md) for create-only writes, native ETags, ranges, revision-pinned downloads and current application authorization. An ETag is a revision selector, not a content hash or scan verdict. Cloud identity/RBAC, version retention, scanning, private networking and deployment need separate setup and qualification; local emulator checks do not establish those guarantees.
