# Security policy

**Please don't report security issues in public issues, discussions, or pull requests.**

## Reporting a vulnerability

On the [Clinimatix/Caravel](https://github.com/Clinimatix/Caravel) repository, open **Security → Report a vulnerability** if that option is available. If it isn't, contact a maintainer through an established private channel to arrange a report. Do not post vulnerability details publicly or guess a contact address.

Please include:

- the affected version or commit, your .NET SDK version, and your OS
- a minimal, made-up example that reproduces the problem
- what you expected to be protected, and what actually happened
- any workaround you know of

Send only what's needed to reproduce the issue. Please don't include real personal data, secrets, live connection strings or unredacted logs.

Keep the details private, including any fix that would reveal them, until a maintainer has coordinated disclosure with you.

## What to expect

RC2 and RC3 are evaluation releases. The stable compatibility commitment covers the documented 26.1 stable API. We assess each report for severity and exposure on every affected supported line. We do not guarantee a response time.

Each compatible fix requires regression tests and release qualification on its own line. We issue a new patch, keeping the RC suffix for preview fixes and the .NET 10 minimum for all three lines. Published packages and tags are immutable. See [release policy](docs/RELEASE-POLICY.md) and [dependency maintenance](docs/DEPENDENCY-MAINTENANCE.md).

## Supported versions

| Supported line | Platform | Servicing |
| --- | --- | --- |
| 26.1 stable | .NET 10 | Compatible stable patches |
| 26.1 RC2 | .NET 10 | Patches ending in `-rc2` |
| 26.1 RC3 | .NET 10 | Patches ending in `-rc3` |

These are the only supported lines. Use the latest patch on your line. We will announce any retirement separately.
