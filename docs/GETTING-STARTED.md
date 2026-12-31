# Getting started with Clinimatix Caravel

Follow the [quick start](../README.md#quick-start) to install the CLI, create a Razor app and check its first route. This guide explains how to choose a starter, register services and map endpoints.

Install stable Bosun with `dotnet tool install --global Clinimatix.Caravel.Bosun --version 26.1.6`. Check `caravel --version` before creating a project. The website installer has a separate catalog. Check that it lists your exact version before using it. The prerelease channel selects a preview. See [PowerShell installation](INSTALLER.md) for verification steps.

## Creating and running an app

Use the Bosun version in the quick start. Run these commands from the directory where you want to create the app. Each `caravel new` command creates a new project directory. Choose the starter that matches your application.

| Command | What it does |
| --- | --- |
| `caravel new MyApp` | Creates a Razor Pages web app. |
| `caravel new MyApi --stack api` | Creates an HTTP API with request validation, OpenAPI in Development and a health endpoint. |
| `caravel new MyWorkspace --stack identity` | Creates a web app with local accounts, password sign-in and workspace access checks. Follow its README to create the database and a test account. |
| `caravel serve --project MyApp` | Starts the app. Add `--watch` to restart when files change. |
| `caravel dev --project MyApp` | Runs the app with file watching. Add `--worker <project>` to run a [background worker](DEVELOPMENT.md) alongside it. |
| `caravel route:list --project MyApp` | Lists the app's routes, including ASP.NET Core endpoints. Add `--json` for machine-readable output. |
| `caravel doctor` | Checks the installed SDK and optional tools. |
| `caravel schema --json` | Describes the CLI commands, their arguments and their effects. |

To run Bosun from a framework checkout, use the [source commands in the quick start](../README.md#quick-start). For a version-specific installation that preserves your PATH, see the [PowerShell installer](INSTALLER.md).

For scripts and tools, `schema --json` describes each argument and option: its .NET `type`, whether it's `required`, and its `arity` (how many values it takes). Each command also lists its `effects`, such as whether it runs your app's code or changes a database, so check those before automating it.

The Razor and API starters listen on `https://localhost:7043` and `http://localhost:5043`. The Identity starter uses `https://localhost:7246`. If you need different ports, edit `Properties/launchSettings.json`. For local HTTPS, trust your .NET development certificate with `dotnet dev-certs https --trust`.

The API starter comes with `GET /hello`, `POST /api/greetings` (with a validated `name`) and `GET /health/live`, plus an OpenAPI document at `/openapi/v1.json` in Development. These demo endpoints are public and store nothing. When you're ready to add accounts, ownership checks, request limits and a database, the [backend sample](BACKEND-SAMPLE.md) shows how the pieces fit together.

The Identity starter includes SQLite migrations and a [browser form for authorized commands](AUTHORIZED-COMMANDS.md). To add account management screens, multifactor sign-in or an external identity provider, see [authentication](AUTHENTICATION.md).

## A typical `Program.cs`

```csharp
using Caravel.AspNetCore;

var builder = WebApplication.CreateBuilder(args);
builder.AddCaravel(options => options.AddProvider<AppServiceProvider>());

var app = builder.Build();
app.UseCaravel();

app.Routes(routes =>
{
    routes.Get("/", () => "Hello from Clinimatix Caravel").Name("home");
    routes.Group("/api", api => api.Post("/ping", () => "pong").Name("ping"));
});

if (await app.ExportCaravelRoutesAsync(args)) return;
await app.RunAsync();
```

- `AddCaravel` loads [configuration](CONFIGURATION.md) and registers your service providers.
- `UseCaravel` adds the standard middleware (see [HTTP defaults](#http-defaults)).
- `Routes` maps ASP.NET Core endpoints. You can use it alongside `app.MapGet` and Razor Pages.
- Place `ExportCaravelRoutesAsync` after route mapping and before `RunAsync` so `caravel route:list` can inspect the mapped routes.

## Service providers

A service provider groups related setup in one class: registering services, and running any async work the app needs before it starts taking requests.

```csharp
using Caravel.Core;

public sealed class AppServiceProvider : ServiceProvider
{
    public override void Register(IServiceCollection services)
    {
        services.AddSingleton<IGreeter, Greeter>();
    }

    public override ValueTask BootAsync(CaravelApplication app, CancellationToken cancellationToken)
    {
        // Warm caches, check connections, and so on.
        return ValueTask.CompletedTask;
    }
}
```

Both methods are optional; override only the ones you need.

If one provider needs another to go first, list it in `Dependencies`. Caravel orders providers for you and stops at startup if a dependency is missing, circular, or registered twice. Providers without dependencies run in the order you added them.

**When boot runs.** The app waits for every provider's `BootAsync` to finish before accepting requests. If a failure or cancellation happens during boot, the app doesn't start. If your *route mapping* depends on something a provider sets up, call `await app.UseCaravelAsync()` instead of `UseCaravel()` so boot finishes before you map routes.

**Scoped services.** `CaravelApplication.Services` is the root container. For scoped services such as a database context, create a scope first (`await using var scope = app.Services.CreateAsyncScope()`) rather than resolving them from the root.

## Validation

Turn on .NET's built-in validation in your app:

```csharp
builder.Services.AddValidation();
```

For request bodies you want validated, map the endpoint with plain ASP.NET Core (`app.MapPost`, and so on). .NET 10's validation generator can't always see types behind Caravel's `Routes` syntax. On positional records, target attributes at the property:

```csharp
app.MapPost("/api/greetings", (GreetingRequest request) => new { message = $"Hello, {request.Name}" });

public sealed record GreetingRequest([property: Required, StringLength(100, MinimumLength = 2)] string Name);
```

The [sample app](../samples/Caravel.App/Program.cs) shows this working end to end.

## HTTP defaults

`UseCaravel` sets up:

- Consistent error responses using ASP.NET Core's ProblemDetails and status pages
- A production exception handler and HSTS
- Authorization and antiforgery middleware
- `X-Content-Type-Options: nosniff` on responses

The starter app also adds HTTPS redirection, and the sample publishes an OpenAPI document in Development only.

For a JSON API, configure authentication, authorization, CORS and rate limiting to match the endpoints you expose.

## Things to know about route inspection

`caravel route:list` executes `Program.cs` up to the export call. Registration code runs during inspection, so keep operations such as sending mail or writing to a database out of registration. With `UseCaravel()`, inspection exits before the web server starts and before providers boot. If you call `await app.UseCaravelAsync()` first, providers boot during inspection too.
