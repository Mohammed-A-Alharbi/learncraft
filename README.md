<p align="center">
  <img src="assets/brand/logo_256.png" width="96" height="96" alt="LearnCraft logo">
</p>

<h1 align="center">LearnCraft</h1>

<p align="center">
  A calm place to learn: spaces, modules and linked pages, kept as plain files in a folder you choose.
</p>

<p align="center">
  <a href="#install">Install</a> ·
  <a href="docs/CONCEPTS.md">Concepts</a> ·
  <a href="docs/SETUP.md">Build from source</a> ·
  <a href="docs/ROADMAP.md">Roadmap</a> ·
  <a href="CONTRIBUTING.md">Contribute</a>
</p>

<p align="center">
  <img src="docs/screenshots/desktop-light-page.png" alt="A LearnCraft page with headings, a linked page, a formula, code and a callout" width="860">
</p>

## Why LearnCraft

- **Your files, your folder.** Everything you write lives in a *vault*: an ordinary folder of readable JSON files. Back it up, put it in OneDrive, Dropbox, iCloud Drive or Syncthing, or keep it under git. No account, no server, no lock-in.
- **Built for learning, not just notes.** Organise a course or a book as a *space* of *modules* and *pages*. Rate how well you know each page, keep *open questions*, attach *sources* (PDFs, links, videos, files) and highlight them.
- **Linked thinking.** Link pages with `[[Page title]]`, tag with `#tags`, see backlinks beside every page and the whole web of ideas in the graph.
- **A block editor that stays out of the way.** Headings, lists, callouts, tables, LaTeX math, code with highlighting, images, files, voice notes. Type `/` for everything, or use Markdown shortcuts.
- **Canvas.** An endless board in any space for drawing, shapes, sticky notes, text and arrows, with your pages placed on it as cards. Arrows stay tied to what they connect; paste or drop pictures; copy items between canvases; undo, pan and zoom.
- **A Library you can sort.** See every space and page as cards or as a table with a Type column. Sort, hide and add columns, drag headers to reorder them and drag their edges to resize.
- **A sidebar that stays tidy.** A folding tree of spaces, modules, pages, sources and questions, with *Collapse all*. Group spaces by status (Planned, Active, Paused, Done, Archived), headings, dividers and tags; drag pages and spaces to move them; give each space one of about 2,000 icons.
- **Themes that read well.** Four built-in themes (Light, Soft light, Soft dark, Dark) with strong text contrast, or your own from a short JSON file that is checked for contrast.
- **Plugins.** Add block types for your subject (claim-evidence-reasoning, Feynman explanations, function plots, vocabulary drills, interactive HTML, *Hear it said* for hearing words spoken in real video clips), or describe your own in JSON with no code.
- **Works everywhere.** Windows, macOS, Linux, Android, iPad and iPhone, and the web. Right-click, long-press and the keyboard all do what you expect.
- **Right to left.** Arabic pages render right-to-left; the interface is available in English and Arabic.

<table>
  <tr>
    <td><img src="docs/screenshots/desktop-light-canvas.png" alt="A canvas with page cards tied by arrows, a sticky note and a shape"></td>
    <td><img src="docs/screenshots/desktop-light-library-table.png" alt="The Library as a table of spaces and pages with Type, Space, Status and Tags columns"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/desktop-light-space.png" alt="A space with modules and pages"></td>
    <td><img src="docs/screenshots/desktop-dark-canvas.png" alt="The canvas in the dark theme"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/desktop-light-sources.png" alt="A space's sources: a course link, a book and a PDF"></td>
    <td><img src="docs/screenshots/desktop-light-space-icon.png" alt="Choosing an icon for a space"></td>
  </tr>
  <tr>
    <td><img src="docs/screenshots/tablet-page.png" alt="LearnCraft on a tablet"></td>
    <td align="center"><img src="docs/screenshots/phone-space.png" alt="LearnCraft on a phone" width="260"></td>
  </tr>
</table>

More screenshots are in [docs/screenshots](docs/screenshots). They are rendered by a test with the app's real fonts (`LC_SHOTS=1 flutter test test/screens --update-goldens`), so they always match the current build.

## Install

Release builds are attached to each [GitHub release](../../releases). To run from source:

```sh
git clone https://github.com/Mohammed-A-Alharbi/learncraft.git
cd learncraft
flutter pub get
flutter run -d windows   # or macos, linux, chrome, an Android device, an iPad
```

You need Flutter 3.47 (Dart 3.13); CI uses 3.47.8. Flutter 3.50 deprecates `material.dart`, so its analyzer reports warnings until the app moves to `material_ui`. Platform setup, release builds and signing are in [docs/SETUP.md](docs/SETUP.md).

## How your data is stored

When LearnCraft starts it asks for a vault:

| Platform | Where a vault can live |
|---|---|
| Windows, macOS, Linux | Any folder. New vaults go to `Documents/LearnCraft/<name>`. |
| Android | The app's folder on shared storage, or a folder you pick. |
| iPad, iPhone | The app's Documents folder, visible in the Files app. |
| Web (Chrome, Edge) | A real folder on your computer, through the browser's folder access. |
| Web (other browsers) | The browser's own storage. Export a backup to move it. |

One file per space, module, page, card and question, so a sync tool only moves what changed. The full layout is in [docs/VAULT.md](docs/VAULT.md). Built-in sync to a server of your choice is planned; see the [roadmap](docs/ROADMAP.md).

## Documentation

| | |
|---|---|
| [Concepts](docs/CONCEPTS.md) | Every part of the app (vaults, spaces, pages, blocks, plugins, components) and what it does |
| [Vault format](docs/VAULT.md) | The files on disk, so other tools can read and write them |
| [Design](docs/DESIGN.md) | Design principles, themes, components, icons, and how mouse, touch and keyboard work |
| [Plugins](docs/PLUGINS.md) | Built-in plugins and writing your own in JSON |
| [AI helpers](docs/AI.md) | Optional helpers that run a local Claude Code install (Windows) |
| [Setup and builds](docs/SETUP.md) | Developing, testing and releasing on every platform |
| [Architecture](docs/ARCHITECTURE.md) | A map of the code |
| [Roadmap](docs/ROADMAP.md) | What comes next, including sync |

## Contributing

Bug reports, ideas and pull requests are welcome. Read [CONTRIBUTING.md](CONTRIBUTING.md) first, and please follow the [code of conduct](CODE_OF_CONDUCT.md). Security issues: see [SECURITY.md](SECURITY.md).

## Contributors

| | |
|---|---|
| [**Mohammed Alharbi**](https://github.com/Mohammed-A-Alharbi) | Author and maintainer |
| [**Claude Code**](https://claude.com/claude-code) (Anthropic) | Contributor: built much of the app, its tests and its docs, pair-programming with the author |

Commits made with Claude Code carry a `Co-Authored-By: Claude` line, so GitHub lists Claude among the repository's contributors.

## License

[MIT](LICENSE). Bundled fonts are under the SIL Open Font License (see `assets/fonts/*-OFL.txt`). Space icons are [Lucide](https://lucide.dev) (ISC, see `assets/fonts/Lucide-LICENSE.txt`).
