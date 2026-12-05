# Architecture

A map of the code for contributors. Names in `code` are classes, functions or files you can search for.

## Start-up

`main.dart` loads preferences and fonts, creates a `VaultManager` and reopens the last vault. `app.dart` builds `LearnCraftApp`: a `PaletteHost` (animated theme), then `VaultGate`, which shows the vault chooser (`VaultScreen`) until a vault is open and then a `_VaultSession` with the app (`LcScreen`).

## Layers

```text
 Screens (lib/features/learncraft/lc_*_view.dart, lc_screen.dart, lc_sidebar.dart)
        │ read: context.watch<WorkspaceController>() and the LcStoreX getters
        │ write: LcController
        ▼
 LcController ───────────────► LcLocal (page content, files, annotations)
        │                         └── LcVaultLocal → VaultFs
        ▼
 WorkspaceController (records: spaces, modules, pages, questions…)
        └── VaultFs: IoVaultFs (folder) · WebFolderVaultFs (browser folder) · WebStorageVaultFs (IndexedDB) · MemoryVaultFs (tests)
```

- **Records** are small JSON objects (`SyncRecord`: id, kind, data). `WorkspaceController` keeps all of them in memory, saves changes through a queue (memory first, then disk, so the interface never waits on the disk) and reloads files changed by other programs (`externalChanges`).
- **Typed views** of the records (`w.lcTracks`, `w.lcPages`, `w.lcPage(id)`…) are extension getters in `lc_store.dart`, cached per `revision`.
- **Page content** is larger and loaded on demand: `LcController.doc(pageId)` reads `content/<id>.json` through `LcLocal`, and saves are debounced per page (`flush`).
- **Platform code** is split with conditional imports, so `dart:io` never reaches the web build: `vault_platform.dart` → `_io` / `_web`, `lc_io.dart` → `_native` / `_stub`, `lc_fullscreen.dart` → `_native` / `_stub`.

## Where to look

| Task | Code |
|---|---|
| Vaults: choose, create, open, remember, folder access per platform | `lib/vault/` (`VaultManager`, `VaultPlatform`, `VaultRef`, `VaultFs`) |
| Records on disk, folder watching, saving | `lib/core/workspace_controller.dart` |
| Models and their JSON | `lc_models.dart` |
| Typed reads of records | `lc_store.dart` (`LcStoreX`) |
| Every write (spaces, modules, pages, files, cleanup) | `lc_controller.dart` (`LcController`) |
| Page content, files, annotations in the vault | `lc_local.dart`, `lc_local_vault.dart` (`lc_local_memory.dart` for tests) |
| Navigation and views (`LcLoc` kinds), top bar, settings | `lc_screen.dart` |
| Sidebar, pins, resizing | `lc_sidebar.dart` |
| Space view, modules, page rows, drag and drop | `lc_track_view.dart` |
| Page view: header, toolbar, side panel | `lc_page_view.dart` |
| Block editor, `/` menu, Markdown shortcuts | `lc_editor.dart`, `lc_editing.dart`, `lc_table.dart` |
| Inline markup (`[[links]]`, `#tags`, `**bold**`…) | `lc_markup.dart` |
| Context menus of spaces and pages | `lc_menus.dart` (uses `ContextMenuRegion` / `showContextMenu` from the design system) |
| Keyboard shortcuts | `lc_keys.dart` (`lcKeyDefs`) |
| Undo and redo | `lc_history.dart` |
| Search and find on page | `lc_find.dart`, `lib/core/search_text.dart` |
| Graph | `lc_graph.dart` |
| PDF viewing and export | `lc_pdf_view.dart`, `lc_pdf_export.dart` |
| Export, import, backups | `lc_package.dart` (`lcExport`, `lcImport`, `lcZip`) |
| Importing other apps' backups | `lib/features/import/` |
| Plugins | `lc_plugin.dart`, `lc_plugins.dart`, `lc_plugin_def.dart`, `lc_plugin_form.dart`, `lc_plugins_view.dart`, `plugins/` ([PLUGINS.md](PLUGINS.md)) |
| AI mate and AI Companion | `lc_ai_mate.dart`, `lc_companion.dart`, `lc_companion_jobs.dart`, `lc_io_native.dart` ([AI.md](AI.md)) |
| Themes | `lc_theme.dart`, `lib/ui/design/palette.dart` ([DESIGN.md](DESIGN.md)) |
| Interface text and Arabic translation | `lc_text.dart`, `lc_text_ar.dart` |
| Paused features | `lc_features.dart` |

## Conventions

- Colours come from `context.palette`, sizes from `K`, icons from `LcIcons` (see [DESIGN.md](DESIGN.md)).
- Interface strings go through `LcText` (`t('…')`) so they can be translated; add the Arabic in `lc_text_ar.dart`.
- Write with `start`/`end` (`EdgeInsetsDirectional`, `AlignmentDirectional`), never left/right.
- Anything with actions gets a context menu (`ContextMenuRegion`), reachable by mouse, touch and keyboard.
- New record kinds get a folder in `WorkspaceController.kindFolders`; never rename an existing folder.
- Keep files under `lib/` free of `dart:io` unless they are behind a conditional import.

## Tests

| File | Covers |
|---|---|
| `test/learncraft_test.dart` | Controller, models, markup, packages, files, on a real temporary vault |
| `test/learncraft_spaces_test.dart` | Spaces, modules, AI Companion requests |
| `test/learncraft_plugin_defs_test.dart` | Plugins, deleting spaces |
| `test/learncraft_ui_test.dart` | The whole app on laptops, half-screen windows, phones; every view; layout overflow |
| `test/context_menu_test.dart` | Context menus by mouse, touch and keyboard |
| `test/security_test.dart` | Path safety, imports of untrusted files, links |
| `test/search_test.dart` | Search text normalisation (Arabic included) |
| `test/screens/` | Screenshots (skipped unless `LC_SHOTS` is set) |
