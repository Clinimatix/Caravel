# Clinimatix Caravel development build

This unpublished .NET 10 build is for local testing only. The development version does not identify a public release. For published packages, see [Caravel releases](https://github.com/Clinimatix/Caravel/releases).

## Quick start

Use a disposable development environment with a local NuGet source containing all Caravel packages from the same build. Keep development packages separate from published packages. In a fresh environment, install Bosun and generate the sample:

```sh
dotnet tool install --global Clinimatix.Caravel.Bosun --version 26.2.0-dev
caravel new MyApp --stack identity
```

Follow the generated README for the account walkthrough. To test the library in a separate project, run this from that project directory:

```sh
dotnet add package Clinimatix.Caravel.AspNetCore --version 26.2.0-dev
```

Use a fresh package cache when switching builds with the same development version.
