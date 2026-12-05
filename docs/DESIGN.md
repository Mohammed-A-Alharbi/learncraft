# Design

LearnCraft should feel like a quiet sheet of paper that happens to be very capable. Code: `lib/ui/design/` (tokens, palette, components) and `lib/features/learncraft/lc_theme.dart` (themes).

## Principles

1. **Content first.** Pages, titles and your words carry the colour and weight. Chrome (sidebars, buttons, borders) stays muted until you need it.
2. **Flat and calm.** Solid colours, hairline borders, small corners. No gradients, glows or large shadows. Menus and dialogs get one soft shadow, because they float above the page.
3. **One accent.** Each theme has one accent colour for focus, links and the current item. Red, green and amber only ever mean *delete or error*, *done* and *careful*.
4. **Every input is first-class.** Mouse, touch, pen and keyboard reach every action the way that device expects (see [Interaction](#interaction)).
5. **Fits any screen.** The same screens work from a 360 px phone to a 4K monitor; layouts change at 600 and 1024 px.
6. **Both directions.** Every layout is written with start and end, not left and right, so Arabic pages and the Arabic interface mirror correctly.

## Tokens

| Token | Value | Use |
|---|---|---|
| Spacing | 6, 12, 14, 18, 22, 26, 32, 40 | Gaps and padding (`K.s6` … `K.s40`) |
| Radius | 6 chips · 8 buttons, fields, rows · 10 cards · 14 sheets | `K.rChip`, `K.rButton`, `K.rInput`, `K.rTile`, `K.rCard`, `K.rSheet` |
| Border | 1 px `line` | `K.hairline(palette)` |
| Motion | 120 ms press · 280 ms state · 450 ms screen, ease-out | `K.press`, `K.state`, `K.screen` |
| Text | Inter (interface and pages), Lora (serif option), Noto Naskh Arabic (Arabic, by default) | Fonts are bundled; others can be picked in Settings |
| Breakpoints | < 600 compact · 600–1023 medium · ≥ 1024 expanded | `context.bp` |

## Colour

A `Palette` has six neutral tokens and colour pairs:

| Token | Role |
|---|---|
| `bg` | The page behind everything |
| `surface` | Cards, sheets, menus |
| `field` | Inputs, selected rows, quiet fills |
| `line` | Borders and dividers |
| `ink` | Text and primary buttons |
| `mute` | Secondary text and icons |
| `g2` (accent) | Focus, links, the current item |
| `g1` red, `g4` green, `g5` amber | Meaning only: delete and errors, done, careful |

Every palette is checked when it is built: `ink` keeps a 4.5:1 contrast with `bg` and `surface`, `mute` keeps 3:1, and accent fills keep 3:1 with white text. A palette that misses is corrected, never rejected.

## Themes

The app's default look is **warm paper** in light mode (`#FBFAF7` background, `#26241F` ink) and **graphite** in dark mode (`#191918`, `#ECE9E3`), both with a coral accent. It follows the system's light or dark setting.

A space can pick a fixed theme of its own:

| Theme | Mood | Background | Ink | Accent |
|---|---|---|---|---|
| Paper | Monochrome print | `#F7F5F1` | `#111111` | `#3D3D3D` |
| Linen | Warm newsprint | `#F3EFE6` | `#1A1A1A` | `#2B2B2B` |
| Sunrise | Sunlit orange | `#FFF4E0` | `#3A1A0A` | `#EF6F26` |
| Tide | Cream, red and navy | `#F3ECE0` | `#1A2440` | `#E2452F` |
| Studio | Print-shop blue and pink | `#F6F1E7` | `#1F2340` | `#3A5BFF` |
| Sky | Clean cyan | `#F7FAFF` | `#0B2A5C` | `#0B7FB0` |
| Sage | Soft green-grey | `#EEF0E6` | `#1F3328` | `#5C8A6B` |
| Fern | Fresh green | `#EEF3E4` | `#16341F` | `#2F7A44` |
| Graphite | Neutral dark | `#1A1A1A` | `#ECE9E3` | `#6E6A64` |
| Midnight | Deep blue night | `#08090C` | `#E4F6FF` | `#1F3FFF` |
| Ember | Warm dark | `#120806` | `#FFE1B8` | `#D9481A` |

To add a theme, add an `LcTheme` to `lcThemes` in `lc_theme.dart`. Keep ids stable: spaces store them.

## Components

See [CONCEPTS.md → Components](CONCEPTS.md#components) for the list. Rules of thumb:

- Lists are rows on the page, not cards in a grid; a card (`Soft`) groups things that belong together.
- One `PrimaryButton` per screen at most. Other actions are `TextButton`, `SoftPill` or `RoundIcon`.
- Destructive actions are red, sit last in a menu after a divider, and ask before acting (`lcConfirm`).
- Empty lists say what goes there and how to add it (`EmptyState`).
- Messages are short and say what happened: "Link copied", not "Success!".

## Interaction

The same action is always reachable from every kind of input.

| Action | Mouse and trackpad | Touch | Keyboard |
|---|---|---|---|
| Open an item | Click | Tap | Tab to it, Enter or Space |
| Item menu | Right-click: a compact menu at the pointer | Long press: a sheet with large rows (in the sidebar: long press and release without moving) | Menu key or `Shift+F10` |
| Hover feedback | A light tint and a pointer cursor | None (no hover on touch) | A focus ring in the accent colour |
| Reorder pages and modules | Drag | Drag | — |
| Move a page in the sidebar (to a module, a space, above another page, or *Loose pages*) | Drag it | Long press, then drag | Page menu |
| Change a space's status in the sidebar | Drag it onto a status (they appear while dragging), a status group, or another space | Long press, then drag | Space menu › Move to |
| Resize the sidebar or a panel | Drag its edge; double-click resets | Drag its edge | — |
| Find anything | Search button | Search button | `Ctrl+K` |
| Go back | Back button | Back button, back gesture | `Alt+←` |
| Zoom the graph | Scroll | Pinch | — |

Touch targets are at least 44 × 44 px, menu rows on touch 52 px. Pressing gives a light haptic tick on phones.

Keyboard shortcuts (the full list opens with `Ctrl+Space`; on macOS they use `Control` for now):

| Group | Shortcuts |
|---|---|
| Go | `Ctrl+K` search · `Ctrl+N` new page · `Alt+←`/`Alt+→` back and forward · `F11` focus mode · `Ctrl+=`/`Ctrl+-`/`Ctrl+0` text size · `Ctrl+\` switch vault |
| Format | `Ctrl+B` bold · `Ctrl+I` italic · `Ctrl+U` underline · `Ctrl+Shift+X` strikethrough · `Ctrl+H` highlight · `Ctrl+M` inline code · `Ctrl+L` web link · `Ctrl+Shift+L` page link |
| Blocks | `Ctrl+Alt+1…3` headings · `Ctrl+Alt+0` text · `Ctrl+Shift+8` bullets · `Ctrl+Shift+7` numbers · `Ctrl+E` equation · ``Ctrl+` `` code · `Ctrl+Alt+T` table |
| Page | `Ctrl+Z` undo · `Ctrl+Y` redo · `Ctrl+Shift+R` recall first · `Ctrl+Shift+\` toolbar |

Shortcuts are defined in one place, `lcKeyDefs` in `lib/features/learncraft/lc_keys.dart`.

## Icons

LearnCraft has its own icon set: 69 icons on a 24 px grid, 1.65 px strokes with round caps and joins. The SVG sources are in `assets/icons/`. They are compiled into an icon font so they work anywhere Flutter takes an `IconData`:

```dart
Icon(LcIcons.search)
IconButton(icon: const Icon(LcIcons.add), onPressed: …)
```

After adding or changing an SVG, rebuild the font and the `LcIcons` class:

```sh
pip install fonttools picosvg skia-pathops
python tool/icons/build_icon_font.py
```

New icons: draw on the 24 × 24 grid with strokes only (no fills, except small dots), stroke width 1.65, round caps and joins; add an entry to `tool/icons/icons.json`. Material icons fill the gaps where the set has no match.

## Brand

| Asset | File |
|---|---|
| Logo (vector) | `assets/brand/logo.svg` |
| Mark without background | `assets/brand/mark.svg`, `mark.png` |
| App icon | `assets/brand/app_icon.png` (1024 px), `app_icon_ios.png` (square, opaque), `app_icon_foreground.png` (Android adaptive) |
| Favicon | `assets/brand/favicon.png`, `favicon.ico` |

Colours: plum `#241329`, cream `#FFF2EB`, coral `#FF9479`. The PNGs are rendered from the same shapes by `tool/brand/render_brand.py`; platform icons are generated from them with `dart run flutter_launcher_icons`.
