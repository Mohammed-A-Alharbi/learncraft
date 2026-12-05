# Contributing to LearnCraft

Thanks for helping. Small fixes go straight to a pull request; for larger changes, open an issue first so we can agree on the approach.

## Getting started

1. Install Flutter (see [docs/SETUP.md](docs/SETUP.md)) and run `flutter doctor`.
2. Fork and clone the repository, then `flutter pub get`.
3. Run the app on the platform you are working on: `flutter run -d windows` (or `chrome`, `macos`, a device).
4. Read [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) for a map of the code, and [docs/DESIGN.md](docs/DESIGN.md) before touching the interface.

## Before you open a pull request

```sh
dart format lib test -l 200
flutter analyze        # must report no issues
flutter test           # must pass
```

- Add or update tests for what you change. Interface changes should keep `test/learncraft_ui_test.dart` free of layout overflows on phones.
- Check the interface works with a mouse, with touch and with the keyboard, in a light and a dark theme, and in Arabic (right to left).
- New interface text goes through `t('…')`; add the Arabic in `lc_text_ar.dart` if you can, or say in the pull request that it is missing.
- Keep the vault format backward compatible: add fields, never rename or remove them (see [docs/VAULT.md](docs/VAULT.md)).
- If your change alters a screen shown in the README, refresh the screenshots: `LC_SHOTS=1 flutter test test/screens --update-goldens`.

## Commit messages

Short imperative summary (`Add Sky theme`, `Fix overflow in plugin header on small phones`), then a blank line and the why, if it is not obvious.

## Reporting bugs

Use the [bug report form](../../issues/new?template=bug_report.yml). Include your platform, the LearnCraft version (Settings) and the steps to reproduce. Never attach a vault with private notes; make a small test vault instead.

## Licence

By contributing you agree that your contributions are licensed under the [MIT License](LICENSE).
