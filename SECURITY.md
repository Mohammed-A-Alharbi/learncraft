# Security policy

## Reporting a vulnerability

Please do not open a public issue. Use GitHub's [private vulnerability reporting](../../security/advisories/new) instead. Include what you found, how to reproduce it, and what an attacker could do with it. You will get an answer within a week.

## What matters most

LearnCraft opens files other people can write: vaults in shared folders, packages and backups you import, plugins, and AI Companion output. Reports about any of these are especially welcome:

- An imported package, backup or plugin that writes outside the vault, overwrites data, or runs code.
- A crafted page, link or HTML block that reaches the network or the file system without the user asking.
- The AI helpers escaping the folders and tools they are limited to (see [docs/AI.md](docs/AI.md)).

## Supported versions

Only the latest release gets security fixes.
