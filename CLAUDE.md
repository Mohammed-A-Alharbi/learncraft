# Working on LearnCraft

This repository is **public**. No keys, passwords, personal data, private notes or paths of one computer in code, docs, commits or release notes.

- Read [CONTRIBUTING.md](CONTRIBUTING.md) first, then [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md), and [docs/DESIGN.md](docs/DESIGN.md) before changing the interface.
- Before every commit: `dart format lib test -l 200`, `flutter analyze`, `flutter test`.
- The vault format only grows: never rename or remove a field ([docs/VAULT.md](docs/VAULT.md)).

## Publish a release

There is no release yet and no release workflow. Publish only when the owner asks.

1. CI is green on `main`.
2. Raise `version:` in `pubspec.yaml`, both the version and the number after `+`. Write the changes in `CHANGELOG.md`. Commit and push.
3. Build, install the result and open it.
4. `git tag vX.Y.Z`, push the tag, then `gh release create vX.Y.Z FILES --title "LearnCraft X.Y.Z" --notes-file NOTES`.

**Before the first Android release**, make a signing key that stays outside the repository. `android/app/build.gradle.kts` still signs with the debug key, and an app published with that one cannot be updated from another computer.

Never replace the files of a version that is out; raise the version.
