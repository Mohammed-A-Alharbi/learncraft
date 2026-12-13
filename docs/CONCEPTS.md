# Concepts

Every part of LearnCraft, what it is for, and where it lives on disk and in the code. Terms in **bold** are defined in this page.

- [Your data](#your-data): vault, space, module, page, block, file
- [Linking and finding](#linking-and-finding): links, backlinks, tags, search, graph
- [Learning tools](#learning-tools): confidence, open questions, sources, highlights, progress
- [Plugins](#plugins): what a plugin is, plugin blocks, built-in plugins, JSON plugins
- [Moving data](#moving-data): packages, backups, inbox, imports
- [AI helpers](#ai-helpers): AI mate, AI Companion
- [The interface](#the-interface): sidebar, top bar, views, themes, context menus
- [Components](#components): the building blocks of the interface
- [Paused features](#paused-features)

## Your data

### Vault

A folder that holds everything you write: one JSON file per item, plus attached files. It is the only place LearnCraft stores your work. You can have several vaults (say, *University* and *Languages*) and switch between them from **Settings → Your vault → Switch vault** or with `Ctrl+\`.

When you create a vault you name it and choose where it goes: type a folder path or press **Browse…** (desktop and Android; LearnCraft remembers the last place). A vault is recognised by its `learncraft.json` marker file. Opening an empty folder turns it into a vault; opening a folder that already has the marker opens it. Put a vault in any sync tool to have it on several computers. The layout is in [VAULT.md](VAULT.md).

Code: `lib/vault/` (`VaultManager`, `VaultFs` and its folder, browser and memory implementations).

### Space

What you are learning: a course, a certificate, a learning path or a curiosity. A space has a name, an optional provider (for example *Coursera*), a status (*planned*, *active*, *paused*, *done*, *archived*), an optional target date, tags, an icon, and the plugins it uses. The library groups spaces by status.

The **icon** comes from a library of about 2,000 line icons (Lucide). Pick it in *Edit space* or from the space's menu (*Change icon…*): type a word such as *math*, *curve* or *music*, or tap a topic. It shows in the sidebar, the space header and lists; without one, the space shows its kind's icon. The library is built by `tool/icons/build_space_icons.py` and lives in `assets/icons/space_icons.json` with the font `assets/fonts/Lucide.ttf`.

In code a space is a **track** (`LcTrack`, `lc_models.dart`). File: `spaces/<id>.json`.

### Module

A chapter of a space (*Week 1 · Linear regression*). Modules order the pages of a space and can be marked done; the space's progress bar counts done modules. Drag pages between modules, or out of them into *Other pages*.

`LcModule`. File: `modules/<id>.json`.

### Page

A note. A page has a title (unique in the vault, so `[[links]]` find it), a language (left-to-right or right-to-left), tags, a **confidence** rating, and content made of **blocks**. Its metadata and its content are stored apart so lists stay fast:

- `pages/<id>.json`: title, space, module, tags, confidence, word count, dates.
- `content/<id>.json`: the blocks.

`LcPage`, `LcPageDoc`.

### Canvas

An endless board in a space, for drawing and for laying out pages: make one with **Canvas** on a space's page (next to *Page*) or *New canvas here* in a space's right-click menu. A canvas is a kind of page (`LcPage.kind == 'canvas'`), so it sits in modules, the sidebar tree, the Library table (*Type: Canvas*), search and backups like any page.

- **Tools** (the bar at the top; keys in brackets): select (V), move the view (H), draw (P), rectangle (R), ellipse (O), diamond (D), arrow (A), line (L), text (T), note (N), eraser (E), and **page card** (G).
- **Pages on the canvas:** drag pages from the sidebar onto it, or press G and pick one (or type a new title to make one). A card shows the page's title, space and first lines; double-click it to open the page. Its confidence shows as a dot.
- **Linking:** draw an arrow from one thing to another and it stays tied to both as they move. A canvas links to every page card on it and to `[[links]]` in its text, so those pages list the canvas under *Linked here*. `#tags` in its text tag it.
- **Moving around:** scroll or drag with two fingers to pan, Ctrl+scroll or pinch to zoom, hold Space or use the middle button to drag the view. *Show everything* (Shift+1) fits the drawing.
- **Editing:** double-click an empty spot to write, double-click a note or shape to edit its text. Drag a corner to resize (Shift keeps proportions), drag an arrow's end onto something to tie it. Ctrl+Z / Ctrl+Y undo and redo, Ctrl+D duplicates, Ctrl+A selects all, Delete removes, the arrow keys nudge (Shift for more). Right-click for more.
- **Pictures:** Ctrl+V pastes a copied picture (or picture files copied in the file manager), or drag picture files onto the canvas; a notice shows while they are added. Pictures are stored once in the vault's `files/` and resize keeping their shape.
- **Copy and paste:** Ctrl+C, Ctrl+X and Ctrl+V copy, cut and paste anything selected, also into another canvas (arrows between copied things stay tied). Copying text also puts it on the clipboard for pages and other apps; pasting plain text makes a text item.
- **Colours** are names (*ink*, *red*, *blue*…) that each theme draws in its own readable shade, so a drawing works in light and dark.

The drawing is stored in the page's content file under `canvas` (see [VAULT.md](VAULT.md#page-content)). `LcCanvasView`, `CvEl` in `lc_canvas.dart`.

### Block

One piece of a page: a paragraph, a heading, a list item, a quote, a callout (*note*, *definition*, *example*, *warning*, *question*), code, a LaTeX formula, a table, a divider, an image, a file, a PDF, or a **plugin block**. Blocks can be indented under each other and folded.

Type `/` in a page for every block type, or use Markdown shortcuts (`# `, `- `, `1. `, `> `, ```` ``` ````, `$$`). `LcBlock`, `LcBlockType`; editor in `lc_editor.dart`.

### File

An image, PDF, recording or attachment. Files are stored once by content in `files/<sha256>.<ext>`, so the same picture used on ten pages takes the space of one. Files no page uses any more are removed.

## Linking and finding

### Link and backlink

`[[Page title]]` links to a page; if it does not exist yet, clicking the link creates it. Every page shows, beside it, the pages that link to it (**Linked here**). Renaming a page rewrites every link to it.

### Tag

`#word` anywhere in a page tags it; tags can also be added by hand under the title. The **Tags** view lists pages by tag.

### Search

`Ctrl+K` (or the search button) finds spaces and pages by title, and pages by their text, with a snippet. Pressing Enter on a result opens it and highlights the words on the page.

### Graph

A map of pages and their links. Drag to move around, scroll or pinch to zoom, click a page to open it. A space has its own graph.

## Learning tools

### Confidence

How well you know a page: *weak*, *so-so* or *confident*. Set it under the page title or from the page's context menu. The library counts weak and confident pages, and **Progress** shows them per space.

### Open question

Something you do not understand yet. Ask it from a page or a space; answer it later, optionally with a page that explains it. Open questions show on the home screen and in **Open questions**.

`LcQuestion`, file `questions/<id>.json`.

### Source

What you learn from: a link, a video, an article, a book or a file (PDF, slides, image…). A source belongs to a space and has a **type**, a **title**, an optional **description** (what it is, which chapters matter), a **link** and an attached **file**: a link and a file can go together. An attached file is copied into the vault, so it travels with it.

Add one with **+ Source** in the space; the title is suggested from the link or the file name. On desktop, drop files onto the Sources section to add each as a source, or onto *Attach a file* in the editor. Clicking a source opens its file (a PDF opens inside LearnCraft, where you can highlight and annotate it; other files open in their app) or else its link. Right-click or long-press for *Open the link*, *Copy the link*, *Edit* and *Delete*. Replacing or removing a file deletes the old copy from the vault once nothing uses it.

`LcSource`, file `sources/<id>.json`; annotations in `annotations/`.

### Highlight

A marked passage in a page or a PDF, with an optional note. Highlights can be quoted into a notes page.

### Progress

Pages written, modules done, confidence per space, and time spent studying (`study/`).

## Plugins

### Plugin

A switchable extra that adds new kinds of blocks to the `/` menu, or a new tab beside pages. Plugins are switched on for the whole app on the **Plugins** page, then added to the spaces that need them (*space → Plugins*). Switching a plugin off hides it from the `/` menu; blocks already written with it stay.

### Plugin block

A block that belongs to a plugin. It stores its plugin's id and its values in the page like any other block, so saving, search, export and backup need nothing special. If its plugin is gone, the block shows its text.

### Built-in plugins

| Plugin | What it adds |
|---|---|
| Claim, evidence, reasoning | A three-part block for arguing from evidence. |
| Feynman | Explain a topic in plain words, to find what you do not understand. |
| Plot | Functions of *x* and points, drawn as a graph. |
| HTML | A small HTML, CSS and JavaScript program, shown live in the page (Windows) or opened in the browser. |
| Spelling | A `word :: meaning` list with a practice mode. |
| Hear it said | A **Hear** tab beside Questions on every page of the space (type a word, hear it; the page's Hear words and your recent ones are a tap away; add a word to the page), plus a `/hear` block of words or phrases you tap to hear real people say them in YouTube clips, with captions, replay and speed (YouGlish widget; needs internet; plays in the page on Windows, opens youglish.com elsewhere). |
| Voice note | A recording, kept as a file in the vault. |
| AI mate | A chat about the page, beside it (see [AI helpers](#ai-helpers)). |

### JSON plugin

A plugin you describe in JSON, with no code: a name, an icon and one or more block forms made of fields (text, long text, number, choice, toggle, date, link, code, math, rating). Create one on the **Plugins** page, import it from a file, or share it inside a space package. Format: [PLUGINS.md](PLUGINS.md).

## Moving data

### Package

A zip (or folder) holding one space or a whole library, with its pages, files and plugins. **Export** makes one; **Import a space** reads one. Importing never overwrites: everything gets a new id, and clashing titles get a number.

### Backup

A package of the whole vault, written as `LearnCraft-backup-<date>.zip`. On desktop, LearnCraft can write one automatically to a folder you choose. Because a vault is just a folder, copying the folder is a backup too.

### Inbox

`.learncraft/inbox/` in the vault. Packages dropped there (by the AI Companion, or by you) show up under **AI Companion → Ready for you**, to add as a new space or into an existing one.

### Imports

LearnCraft can import its own packages (exported spaces) and backups (`.zip`).

## AI helpers

Both are optional and run a [Claude Code](https://docs.claude.com/en/docs/claude-code) install on your Windows computer; LearnCraft itself calls no AI service and holds no keys. Details and the safety limits they run under: [AI.md](AI.md).

### AI mate

A chat about the page you are on, in a tab beside it. Its conversations are saved in the vault under `.learncraft/companion/mate/`.

### AI Companion

Describe a topic (level, language, number of modules and pages, sources to use). The companion builds a package of pages and delivers it to the **inbox** for you to review. AI-written pages stay marked ✦ until you approve each one.

## The interface

### Sidebar

The vault's places (Library, Open questions, Graph, Progress, Plugins, AI Companion, Settings), then your spaces with their modules and pages as a tree, and pages you pinned. Drag pages onto a module, a space, another page (to sit above it) or *Loose pages*; drag a space onto a status (Planned, Active, Paused, Done, Archived; they appear while you drag), a status group or another space. Dropping a space or a heading on another space puts it just above, and switches the sort to *Your order*. Right-click a space for *Move up* and *Move down* (keyboard: the menu key or Shift+F10).

**The tree** folds like a file tree: the arrow beside a space unfolds it without opening it, showing its modules (each unfolds to its pages), its other pages, and folders for its *Sources* and *Open questions* (plus *AI chats* when the space has AI mate). Opening a space or a page unfolds the way to it. **Collapse all** (next to *Spaces*) folds every space, module and folder. What is unfolded is remembered on this device (`LcSidePrefs.open`).

**The places at the top** (Library, Graph…) drag into any order; right-click one for *Move up*, *Move down* or *Hide from the sidebar*. Bring hidden ones back, or reset the order, from the sidebar settings (the sliders button).

**Headings and dividers** organise the spaces in a status group: add them with **+** next to *Spaces*, from a group's right-click menu, or with *Add a heading above* / *Add a divider above* on a space. They drag like spaces and have their own menu (rename, turn into a divider or heading, move, delete). They are saved in the vault under `sidebar/` (`LcSideMark`) and share one order with the spaces; they show only when the sort is *Your order*.

**Tags** group spaces across statuses ("Exams", "Weekend"). A space can have any number; set them in *Edit space*, with *Tags…* in a space's right-click menu, or by dropping a space on a tag in the sidebar. Below the status groups, the **Tags** section lists one folded group per tag and *No tag* for spaces without one. **+** next to *Tags* makes a new tag and picks its spaces; right-click a tag to choose its spaces, rename it (merging with an existing tag of that name) or delete it (the spaces stay). Space tags are saved on the space (`LcTrack.tags`) and join the app's tag suggestions.

On touch, long press to lift. Drag its edge to resize it; collapse it with `«`. On phones it becomes a row of tabs.

### Top bar

Back (or **Switch vault** on the home screen), the current space, search, text size, the page's language, the theme, focus mode, and new page.

### Views

| View | Shows |
|---|---|
| Library | Your spaces as cards by status, or a **table** of every space and page (switch at the top right of *Spaces*); open questions, recent pages |
| Space | The space's modules, pages, sources and questions |
| Page | The editor, with connections and questions beside it |
| Open questions | Every question, open and answered |
| Graph | Pages and links |
| Progress | Confidence, modules done, study time |
| Plugins | Every plugin, on or off, and your own |
| AI Companion | Requests, running builds and the inbox |
| Settings & backup | Vault, language, text, themes, imports, backups |

### Library table

Every space and page as rows of a table (`LcLibraryTable`, `lc_library_table.dart`). *Type* says *Space* or *Page*; other columns: Space, Module, Status, Kind, Provider, Tags, Pages, Progress, Confidence, Words, Target date, Last edited, Created. Filter with *All*, *Spaces* or *Pages*. Click a header to sort (again for descending), drag a header onto another to move it, drag a header's right edge to resize (double-click it for the default width), right-click a header to sort or hide it, and **+** at the end adds a hidden column back or resets them. Click a row to open it; right-click for its menu. Columns, widths, sort and filter are kept on this device.

### Theme

The look of the whole app, chosen in *Settings → Look*: Light, Soft light, Soft dark or Dark, or a theme of your own written as JSON (the **+** tile; *Copy for AI* gives the rules to an AI). Every theme keeps text clearly readable. See [DESIGN.md](DESIGN.md#themes).

### Context menu

The menu of an item: a space, a page, a module, a table cell. Every device opens it its usual way:

| Device | Opens the menu |
|---|---|
| Mouse or trackpad | Right-click; the menu opens at the pointer |
| Touch screen | Long press; the menu slides up as a sheet with large rows |
| Keyboard | Focus the item (Tab), then the menu key or `Shift+F10` |

## Components

The interface is built from a small set of components in `lib/ui/design/`. Use them instead of styling widgets by hand, so every screen looks and behaves the same.

| Component | What it is | Use it for |
|---|---|---|
| `Palette` | The colours of the current theme: `ink`, `bg`, `surface`, `mute`, `line`, `field`, an accent, and meaning colours (red for errors and deletes, green for success, amber for warnings). Read it with `context.palette`. | Every colour on screen |
| `K` | Spacing, corner radii, motion timings, breakpoints | Every size and duration |
| `LcIcons` | LearnCraft's own icon set, as an icon font (`Icon(LcIcons.search)`) | Icons; fall back to Material icons only when there is no match |
| `HScroll` | Sideways scrolling for content wider than its column, with a scrollbar you can grab; Shift + wheel, a trackpad or a finger scroll it too | Tables, code, maths, plugin output |
| `Pressable` | Makes anything clickable: hover tint, pressed tint, pointer cursor, focus ring, Enter and Space to activate, right-click and long press for its menu | Any custom tappable surface |
| `Soft` | A card: `surface` colour, hairline border, small radius | Grouping content |
| `SoftPill` | A small chip, outlined when off and filled with ink when on | Filters, choices, short actions |
| `RoundIcon` | A ghost icon button that tints on hover | Toolbar and header actions |
| `GradientChip` | An icon on a faint tint of a colour | The icon of a space, a session, a status |
| `PrimaryButton` | The one main action of a sheet or screen | Save, Create, Import |
| `SectionLabel` | A muted heading over a list | Section titles |
| `EmptyState` | An icon and one line saying what goes here | Empty lists |
| `ContextMenuRegion` | Gives a widget a context menu on mouse, touch and keyboard | Any item with actions |
| `showContextMenu` | Shows a menu at the pointer, or as a sheet on touch | Building a context menu |
| `showSoftSheet` / `lcSheet` | A sheet that slides up (phones) or a dialog (wide screens) | Editors and pickers |
| `confirmSoft` / `lcConfirm` | Asks before something that cannot be undone | Deletes |
| `Dewdrop` / `lcSay` | A short message that appears and fades | "Saved", "Link copied", errors |

## Paused features

Some features exist in the code but are switched off in `lib/features/learncraft/lc_features.dart`, so turning one back on restores it with its data:

- **Flashcards and spaced repetition**: cards made from pages, reviews scheduled with FSRS, image occlusion.
- **Study schedule**: lectures and study sessions with reminders.
