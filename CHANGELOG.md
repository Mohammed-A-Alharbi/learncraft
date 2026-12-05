# Changelog

All notable changes are listed here. The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and versions follow [Semantic Versioning](https://semver.org/).

## [Unreleased]

### Added

- Choose where a new vault is created: type a folder path or browse for one.
- Sidebar drag and drop: move pages between modules and spaces and reorder them; drag spaces to Planned, Active, Paused, Done or Archived.
- Space groups in the sidebar all fold, Active included (open by default; the others start folded).
- Wide tables, code, maths and plugin output scroll sideways with a visible scrollbar; tables keep usable column widths instead of squeezing.
- Space icons: pick one of about 2,000 icons for each space, with search ("math", "curve", "music"…) and topic shortcuts. Shown in the sidebar, the space header and lists.
- Sources have a description, can hold a link and a file together, and their type and file can be changed later. Drop files onto a space's Sources to add them; right-click for open, copy link, edit and delete. Image files show a thumbnail.
- Sidebar headings and dividers to group spaces; reorder spaces by dragging one onto another or with *Move up* / *Move down*.
- Space tags: a Tags section in the sidebar below the statuses, with new, rename, delete and choose-spaces; tags in the space editor and menu; drop a space on a tag to tag it.

### Changed

- Selected text uses a clearer accent highlight.
- Text on coloured fills (selected chips, accent buttons, badges) always contrasts with its fill, in every theme; a test checks every theme.

### Removed

- The importer for backups of the app LearnCraft came from, and leftover phone-copy code.

## [1.0.0] - 2026-12-05

First standalone release.

### Added

- Vaults: everything is stored as plain JSON files in a folder you choose, on Windows, macOS, Linux, Android, iPad and iPhone, and on the web (a real folder in Chrome and Edge, browser storage elsewhere). Several vaults, recent vaults, and live reload of changes made outside the app.
- Spaces, modules and pages with a block editor: headings, lists, callouts, tables, LaTeX math, code, images, files, PDFs.
- `[[Links]]`, backlinks, `#tags`, search (`Ctrl+K`) and a graph of pages.
- Confidence ratings, open questions, sources with PDF highlights, progress.
- Plugins: claim-evidence-reasoning, Feynman, plot, HTML, spelling, voice notes, AI mate; JSON plugins without code.
- Optional AI helpers that run a local Claude Code install (Windows).
- Eleven themes and a calm default theme that follows the system's light or dark mode; a theme per space.
- LearnCraft's own icon set and logo.
- Context menus everywhere: right-click, long press, or the menu key and `Shift+F10`.
- Import of LearnCraft packages and backups.
