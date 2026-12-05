# Setup and builds

## Requirements

| Tool | Version | For |
|---|---|---|
| [Flutter](https://docs.flutter.dev/get-started/install) | 3.47 or newer (Dart 3.13) | everything |
| Visual Studio 2022 with *Desktop development with C++* | 17.x | Windows builds |
| Android Studio or the Android SDK command-line tools, JDK 17 | current | Android builds |
| Xcode | 16 or newer, on a Mac | iPad, iPhone and macOS builds |
| Chrome or Edge | recent | web development |
| Python 3 | 3.10+ | only to rebuild icons or brand images |

Check your setup with `flutter doctor`.

## Run

```sh
flutter pub get
flutter run -d windows        # or: macos, linux, chrome, edge
flutter run -d <device id>    # an Android phone or tablet, an iPad (flutter devices lists them)
```

The first screen asks for a vault. For development, create a throwaway vault such as `Documents/LearnCraft/Dev`.

## Test

```sh
flutter analyze
flutter test
```

The widget tests drive the whole app on simulated phones, tablets and laptops, in light and dark themes, in English and Arabic, and fail on any layout overflow.

Screenshots for the README are rendered by a test with the real fonts:

```sh
LC_SHOTS=1 flutter test test/screens --update-goldens     # writes docs/screenshots/*.png
```

(PowerShell: `$env:LC_SHOTS=1; flutter test test/screens --update-goldens`.)

## Release builds

### Windows

```sh
flutter build windows --release
```

The app is in `build/windows/x64/runner/Release/`: ship the whole folder (`LearnCraft.exe` needs the DLLs and `data/` beside it). For an installer, wrap that folder with Inno Setup or MSIX (`dart run msix:create` after adding the `msix` package).

### Web

```sh
flutter build web --release
```

Serve `build/web/` from any static host (GitHub Pages, Netlify, Cloudflare Pages). Folder vaults need Chrome or Edge on desktop and a secure origin (`https://` or `localhost`); other browsers keep vaults in browser storage. To host under a sub-path, add `--base-href /learncraft/`.

### Android

```sh
flutter build apk --release          # one APK for testing
flutter build appbundle --release    # for Google Play
```

Release signing: create a keystore, then add `android/key.properties` (never commit it):

```properties
storePassword=…
keyPassword=…
keyAlias=upload
storeFile=C:/path/to/upload-keystore.jks
```

and point `signingConfigs` in `android/app/build.gradle.kts` at it (see [Flutter's guide](https://docs.flutter.dev/deployment/android#sign-the-app)). Without it, release builds are signed with the debug key, which is fine for testing only.

The application id is `app.learncraft`. Change it in `android/app/build.gradle.kts` (and the `MainActivity.kt` package) if you publish a fork.

### iPad and iPhone

On a Mac:

```sh
flutter build ipa --release
```

Open `ios/Runner.xcworkspace` once in Xcode to pick your team for signing. The bundle id is `app.learncraft`. The app supports every iPad orientation and split view; vaults live in the app's Documents folder, which the Files app shows under *On My iPad → LearnCraft* (`UIFileSharingEnabled`, `LSSupportsOpeningDocumentsInPlace`).

### macOS and Linux

```sh
flutter build macos --release
flutter build linux --release
```

Both are built and tested less often than Windows; reports are welcome.

## Icons and brand images

Platform app icons are generated from `assets/brand/`:

```sh
python tool/brand/render_brand.py    # only after changing the logo shapes
dart run flutter_launcher_icons
```

The interface icon font is built from `assets/icons/*.svg`; see [DESIGN.md → Icons](DESIGN.md#icons).

## Project layout

```text
lib/
  main.dart, app.dart        start-up, vault gate
  vault/                     vault folders: picking, opening, file access per platform
  core/                      records (WorkspaceController), settings, shared models
  features/learncraft/       the app: screens, editor, plugins, import and export
  features/import/           importers from other apps
  ui/design/                 design system: palette, tokens, components, context menus
  ui/icons/                  LcIcons (generated)
assets/
  brand/                     logo and app icons
  icons/                     SVG sources of the icon set
  fonts/                     bundled fonts (OFL) and the icon font
test/                        unit and widget tests; test/support has the shared harness
tool/                        icon-font and brand-image scripts
docs/                        these documents
```

More on the code: [ARCHITECTURE.md](ARCHITECTURE.md).
