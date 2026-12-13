# Vault format

A vault is a folder of UTF-8 JSON files, pretty-printed with sorted keys so they diff well under git. This page describes version 1 of the format. Code: `lib/vault/` and `lib/core/workspace_controller.dart`.

## Layout

```text
My vault/
├── learncraft.json          the vault marker
├── spaces/                  one file per space
├── modules/                 one file per module
├── pages/                   page metadata (title, space, tags, confidence…)
├── content/                 page content (the blocks), one file per page
├── questions/               open questions
├── sources/                 PDFs, links, books and videos you learn from
├── plugins/                 your JSON plugins
├── settings/                vault settings (default theme, plugins switched off…)
├── study/                   study time per day
├── tags/                    tags created by hand
├── cards/  schedule/        paused features (flashcards, study schedule)
├── records/                 anything of a kind this version does not know
├── annotations/             highlights and notes on pages and PDFs
├── recalls/                 recall practice per page
├── files/                   attachments, named <sha256>.<ext>
├── exports/                 exports you asked for (safe to delete)
└── .learncraft/             the app's working files (safe to delete when the app is closed)
    ├── inbox/               packages waiting to be added
    ├── companion/           AI Companion requests and AI mate chats
    └── plugins/html/        HTML plugin blocks rendered to files
```

## The marker

```json
{
  "created": "2026-12-05T18:00:00.000Z",
  "format": "learncraft-vault",
  "name": "University",
  "version": 1
}
```

LearnCraft refuses to open a vault whose `version` is newer than it understands, rather than damage it.

## Records

Every item is one file named after its id: `pages/0b6c…e1.json`. Characters that are not safe in file names on every platform are written as `%HH`. The full id is always inside the file:

```json
{
  "data": {
    "confidence": 2,
    "created": "2026-12-05T18:02:11.000Z",
    "lang": "en",
    "module": "4f1d…",
    "tags": ["optimization"],
    "title": "Gradient descent",
    "track": "9a20…",
    "updated": "2026-12-05T18:40:03.000Z",
    "words": 46
  },
  "id": "page:0b6c…e1",
  "kind": "lcpage"
}
```

Deleting an item deletes its file. The fields of each kind are the `toJson` of its model in `lib/features/learncraft/lc_models.dart`. Readers must ignore fields they do not know; new versions only add fields.

## Page content

`content/<page id>.json` holds the blocks of a page, in order:

```json
{
  "blocks": [
    {"id": "b1", "type": "heading", "style": "2", "text": "Idea"},
    {"id": "b2", "type": "text", "text": "Move against the {{gradient}} of the [[Loss function]] #optimization"},
    {"id": "b3", "type": "math", "text": "\theta := \theta - \alpha \nabla J(\theta)"},
    {"id": "b4", "type": "code", "style": "python", "text": "w -= lr * grad(w)"}
  ],
  "page": "0b6c…e1"
}
```

A canvas page (`"pkind": "canvas"` in its record) keeps its drawing in the same file under `canvas`: `{"v": 1, "els": [...]}`. Each element has an `id`, a kind `k` (`pen`, `rect`, `ellipse`, `diamond`, `line`, `arrow`, `text`, `note`, `page`, `image`), a box (`x`, `y`, `w`, `h`) or points (`pts`: x, y, x, y…), a colour name `c`, and optionally a fill `f`, line width `s`, `text`, font `size`, the `page` id of a page card, the `file` of a picture (like a block's), and `from` / `to`: the ids of the elements a line or arrow is tied to.

Inline marks inside `text` use a small Markdown-like syntax, documented at the top of `lib/features/learncraft/lc_markup.dart`: `**bold**`, `*italic*`, `==highlight==`, `` `code` ``, `[[Page]]`, `[label](https://…)`, `#tag`, `{{cloze}}` and `$math$`.

## Files

Attachments are stored once by content: `files/<sha256 of the bytes>.<ext>`. Blocks refer to them by hash, name, size and type. A file that no page, source or card refers to any more is deleted.

## Editing a vault outside LearnCraft

You can add, change and delete files while LearnCraft is open on Windows and macOS: it watches the folder and reloads what changed. On other platforms, use **Settings → Your vault → Reload**. Writes are atomic (a temporary `.part` file, then a rename), so a sync tool never sees half a file.

When two copies of a vault were edited apart (on two computers without a sync tool running), merge them at the file level: each item is its own file, so most changes never touch the same file.
