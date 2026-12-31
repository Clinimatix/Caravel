# Clinimatix Caravel

Clinimatix Caravel is an open-source framework for building .NET applications with ASP.NET Core and Entity Framework Core. Inspired by Laravel, it offers named routes, data access and a command-line tool for creating and running apps. Choose the packages your app needs.

[Features](#what-you-can-build) | [Quick start](#quick-start) | [Documentation](https://github.com/Clinimatix/Caravel/blob/main/docs/README.md) | [Status](#project-status)

In a web app's `Program.cs`, this route responds to `GET /hello/Ada` with `Hello, Ada!`.

```csharp
using Caravel.AspNetCore;

var builder = WebApplication.CreateBuilder(args);
builder.AddCaravel();
var app = builder.Build();
app.UseCaravel();

app.Routes(routes =>
    routes.Get("/hello/{name}", (string name) => $"Hello, {name}!")
        .Name("greeting"));

// Let `caravel route:list` inspect the routes without starting the web server.
if (await app.ExportCaravelRoutesAsync(args)) return;
await app.RunAsync();
```

## What you can build

- **Routing.** Define typed handlers, name routes and group endpoints. Apply ASP.NET Core authorization policies to your routes.
- **Clarion data access.** Query plain C# models with LINQ, and add timestamps, soft deletes, factories, and seeders. EF Core's relationships, transactions, and concurrency controls are still there when you need them. [Meet Clarion](https://github.com/Clinimatix/Caravel/blob/main/docs/CLARION.md).
- **Bosun tooling.** The `caravel` command creates Razor or API apps, runs development sessions, lists routes, generates models, jobs and listeners, and manages migrations. [Data commands](https://github.com/Clinimatix/Caravel/blob/main/docs/BOSUN-DATA.md) | [Development sessions](https://github.com/Clinimatix/Caravel/blob/main/docs/DEVELOPMENT.md).
- **Authentication.** Local Identity accounts with opt-in registration, email confirmation, password recovery and authenticator-app MFA, Windows authentication for intranets, and recipes for OpenID Connect sign-in and bearer-token APIs. [Set up authentication](https://github.com/Clinimatix/Caravel/blob/main/docs/AUTHENTICATION.md).
- **Events.** Dispatch events to ordered, scoped listeners and test them with a recording fake. [Use events](https://github.com/Clinimatix/Caravel/blob/main/docs/EVENTS.md).
- **Durable background work.** Save typed jobs in your database, renew leases for longer work, retry failures, replay dead letters, and enqueue recurring work on fixed intervals. Use an outbox to save a pending job in the same transaction as the data change that triggered it. [Queues](https://github.com/Clinimatix/Caravel/blob/main/docs/QUEUES.md) | [Scheduling](https://github.com/Clinimatix/Caravel/blob/main/docs/SCHEDULING.md).
- **Mail and notifications.** Compose transactional email with templates and attachments, queue delivery, and choose replaceable mail or SMS channels. Development captures make messages easy to test. [Mail](https://github.com/Clinimatix/Caravel/blob/main/docs/MAIL.md) | [Notifications](https://github.com/Clinimatix/Caravel/blob/main/docs/NOTIFICATIONS.md).
- **Storage disks.** Stream files into named, application-owned directories with safe, create-only writes, or opt into [Azure Blob storage](https://github.com/Clinimatix/Caravel/blob/main/docs/AZURE-STORAGE.md) with native conditional transfers. [Use storage](https://github.com/Clinimatix/Caravel/blob/main/docs/STORAGE.md).
- **Application services.** Service providers, async startup, `.env` configuration, built-in validation, consistent HTTP errors, and queue metrics through standard .NET diagnostics.
- **Starters and samples.** Razor and API starters, an optional Identity starter with a browser command flow, data and worker samples, and an [authenticated backend sample](https://github.com/Clinimatix/Caravel/blob/main/docs/BACKEND-SAMPLE.md) that takes you from sign-in to durable processing to reporting.

Choose from these packages. Check [NuGet](https://www.nuget.org/profiles/Clinimatix) for published versions.

| Package | What it gives you |
| --- | --- |
| `Clinimatix.Caravel.Core` | Configuration and service providers |
| `Clinimatix.Caravel.AspNetCore` | Routing and web defaults for ASP.NET Core |
| `Clinimatix.Caravel.Clarion` | Data access on EF Core; works in any .NET app |
| `Clinimatix.Caravel.Bosun` | The `caravel` command-line tool |
| `Clinimatix.Caravel.Auth` | ASP.NET Core Identity with secure defaults |
| `Clinimatix.Caravel.Auth.Windows` | Windows (Negotiate) authentication for intranet apps |
| `Clinimatix.Caravel.Events` | In-process events and scoped listeners |
| `Clinimatix.Caravel.Queues` | Durable database jobs and workers |
| `Clinimatix.Caravel.Scheduling` | Fixed-interval schedules that enqueue jobs |
| `Clinimatix.Caravel.Storage` | Streaming local storage disks |
| `Clinimatix.Caravel.Storage.Azure` | Optional Azure Blob transfers with native ETags, ranges and revision conditions |
| `Clinimatix.Caravel.Mail` | SMTP email, templates, attachments, capture and queued delivery |
| `Clinimatix.Caravel.Notifications` | Mail/SMS channels, capture and an optional Twilio adapter |

## Quick start

Install the [.NET 10 SDK](https://dotnet.microsoft.com/download/dotnet/10.0). The starter uses HTTPS. If you haven't set up a local development certificate, run `dotnet dev-certs https --trust`.

From the directory where you want to create `MyApp`, install Bosun (the `caravel` CLI), create a Razor app and start it. Use [Bosun 26.1.6 on NuGet](https://www.nuget.org/packages/Clinimatix.Caravel.Bosun/26.1.6) and matching libraries. The website installer has a separate catalog. Check that it lists your exact version before using it. The prerelease channel selects a preview.

```powershell
dotnet tool install --global Clinimatix.Caravel.Bosun --version 26.1.6
caravel new MyApp
caravel serve --project MyApp
```

Open the HTTPS address printed by the server. On the `MyApp` home page, follow **Try the named endpoint** to `/hello`. It returns `Hello from Clinimatix Caravel`. Press Ctrl+C to stop the server, then run `caravel route:list --project MyApp` from the same directory. Look for the `GET /hello` route named `hello`.

To use a local framework checkout instead, run these commands from its root:

```powershell
dotnet run --project src/Caravel.Bosun -- new MyApp --framework-source .
dotnet run --project src/Caravel.Bosun -- serve --project MyApp
```

Use `caravel new MyApi --stack api` for an API with request validation, OpenAPI and a health endpoint. Use `caravel new MyWorkspace --stack identity` for a web app with password sign-in and workspace access checks. Its generated README explains how to create the database and a test account. For file watching, run `caravel dev --project MyApp`.

To add Caravel to an existing application, use a feed containing the target version and pin each package you need. For example, run `dotnet add package Clinimatix.Caravel.AspNetCore --version 26.1.6`. When [upgrading](https://github.com/Clinimatix/Caravel/blob/main/docs/UPGRADING.md), update all Caravel packages together, including any central version pins. Regenerate and review your lock files, verify a locked restore and test migrations on a copy of your database. If your app references MailKit or MimeKit 4 directly, review the [MailKit migration steps](https://github.com/Clinimatix/Caravel/blob/v26.1.6/docs/MAIL.md#moving-from-mailkit-4-to-5) before restoring. You can also [configure a local feed](https://github.com/Clinimatix/Caravel/blob/main/docs/RELEASE-POLICY.md#using-a-release-zip) from a matching release ZIP.

## Learn more

- [Getting started](https://github.com/Clinimatix/Caravel/blob/main/docs/GETTING-STARTED.md): app setup, service providers, validation, and security defaults
- [Configuration](https://github.com/Clinimatix/Caravel/blob/main/docs/CONFIGURATION.md): settings files, `.env`, and environment variables
- [Clarion](https://github.com/Clinimatix/Caravel/blob/main/docs/CLARION.md): models, queries, soft deletes, factories, and seeders
- [Database providers](https://github.com/Clinimatix/Caravel/blob/main/docs/DATABASE-PROVIDERS.md): which databases work today
- [Authentication](https://github.com/Clinimatix/Caravel/blob/main/docs/AUTHENTICATION.md): accounts, sign-in and policies
- [Queues](https://github.com/Clinimatix/Caravel/blob/main/docs/QUEUES.md) and [the backend sample](https://github.com/Clinimatix/Caravel/blob/main/docs/BACKEND-SAMPLE.md): durable background work, end to end
- [Dependency maintenance](https://github.com/Clinimatix/Caravel/blob/main/docs/DEPENDENCY-MAINTENANCE.md): advisories, compatible updates and supported-line fixes
- [All documentation](https://github.com/Clinimatix/Caravel/blob/main/docs/README.md)

## Project status

[26.1.6](https://github.com/Clinimatix/Caravel/releases/tag/v26.1.6) is stable. Caravel supports 26.1 stable, 26.1 RC2 and 26.1 RC3 on .NET 10. Both preview lines continue to receive compatible maintenance and security fixes. We will announce any retirement separately. Caravel includes [Fathom](https://github.com/Clinimatix/Caravel/blob/main/docs/FATHOM-TOOLS.md) commands for inspecting projects and a registry for tools an application can expose. The [changelog](https://github.com/Clinimatix/Caravel/blob/main/CHANGELOG.md) lists changes by release.

- **Databases:** SQL Server, PostgreSQL, and SQLite are supported and tested. MariaDB is planned once a provider compatible with EF Core 10 is available. See [database providers](https://github.com/Clinimatix/Caravel/blob/main/docs/DATABASE-PROVIDERS.md).
- **Integration limits:** the Identity starter provides password sign-in/sign-out and work-item forms; complete account/MFA screens and external identity need application integration. Azure credentials, provisioning, scanning and cloud retention require separate setup and qualification.
- **Planned work:** see the [roadmap](https://github.com/Clinimatix/Caravel/blob/main/docs/ROADMAP.md) for features under consideration.
- Keep a rollback plan when changing versions. See [versions and releases](https://github.com/Clinimatix/Caravel/blob/main/docs/RELEASE-POLICY.md) for compatibility and support.

## License and stewardship

Clinimatix Caravel is developed and maintained by Clinimatix, LLC and available under the [MIT license](https://github.com/Clinimatix/Caravel/blob/main/LICENSE), with original authorship preserved. Contributions, bug reports, and ideas are welcome. See [Contributing](https://github.com/Clinimatix/Caravel/blob/main/CONTRIBUTING.md) and [Security](https://github.com/Clinimatix/Caravel/blob/main/SECURITY.md).

Clinimatix Caravel is not affiliated with Laravel or Laravel, Inc.
