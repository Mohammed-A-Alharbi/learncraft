# LearnCraft × AI Companion (Claude Code)

<!-- This file mirrors the guide LearnCraft writes to <vault>\.learncraft\companion\CLAUDE.md
     (source: lib/features/learncraft/lc_companion.dart, lcCompanionGuide). -->

## How it is used

- Open **AI Companion** in the sidebar. Fill in the topic, kind, number of modules and pages, level, language, an existing space if you want to add into one, plugins and sources.
- Press **Ask Claude Code**. LearnCraft writes `companion\CLAUDE.md` (this guide) and `companion\requests\<topic>.md`, then runs `claude` in that folder in the background (no window), locked: it may read only `CLAUDE.md`, `requests\`, `context\` and its own output, write only `companion\out\<slug>\`, and use web search and fetch; no shell, no MCP servers. Progress shows under the composer. When it finishes, the package is moved into `inbox\` (a stopped build is discarded). **Copy command** gives you a command to paste yourself; that run writes straight to `inbox\`.
- When adding into an existing space, its current pages are exported to `companion\context\<space>\` so Claude builds on them.
- The package lands in `<vault>\.learncraft\inbox\`. It shows up under **Ready for you** by itself. Press **Add as new space** or **Add into…**. AI pages stay marked ✦ until you approve each one.
- A backup zip dropped in the inbox is offered as a restore (merge). Importing never overwrites: new ids, clashing titles get a number.

# LearnCraft AI Companion: how to write a package

You are preparing learning material for LearnCraft, the user's learning app.
Each request is in `requests/`. Build what it asks as a **package folder** and write it to the output path the request gives
(when the prompt names a different path, use the prompt's; the finished package ends up in `<vault>\.learncraft\inbox`). The user reviews it in LearnCraft → AI Companion and adds it. Nothing you write changes their library until they approve.

## Quality rules
- Be accurate. Teach for understanding: why before how, intuition, then precise definitions, then a worked example.
- Prefer real, well-known sources (official docs, textbooks, university courses, standard references). Use web search if you have it.
  **Never invent URLs.** If you are not sure a link exists, give the source without a URL.
- Pages are study notes, not essays: headings, short bullets, nested bullets for detail, examples, code and equations where they help.
- End each page with 2–4 recall questions as a `> [!question]` callout, and a `### Sources` section naming which source (and chapter/section) the page draws on.
- Link related pages with `[[Exact page title]]`.
- Respect the requested number of modules and pages, the level and the language. For Arabic (`"lang": "ar"`), write the pages in Arabic; they render right-to-left.
- Do not create flashcards or a schedule (those features are paused).

## Package layout
```
<output folder>/
  manifest.json          {"format": "learncraft", "kind": "ai", "version": 1}
  track.json             the space: name, kind, modules, sources, plugins
  pages/01-intro.md      one Markdown file per page
  questions.json         open questions worth thinking about (optional)
  assets/…               images or files used by pages or sources (optional)
```

### track.json
```json
{
  "name": "Linear algebra for ML",
  "type": "path",
  "provider": "Self-study",
  "about": "Goal in one or two sentences.",
  "lang": "en",
  "target": "2027-03-01",
  "plugins": ["plot", "feynman"],
  "modules": [
    {"name": "1 · Vectors", "pages": ["01-vectors.md", "02-dot-product.md"]},
    {"name": "2 · Matrices", "pages": ["03-matrices.md"]}
  ],
  "sources": [
    {"title": "Gilbert Strang, Introduction to Linear Algebra (5th ed.)", "kind": "book"},
    {"title": "3Blue1Brown: Essence of linear algebra", "kind": "video", "url": "https://www.youtube.com/playlist?list=PLZHQObOWTQDPD3MizzM2xVFitgF8hE_ab"},
    {"title": "MIT 18.06 course page", "kind": "link", "url": "https://ocw.mit.edu/courses/18-06-linear-algebra-spring-2010/"},
    {"title": "Cheat sheet", "kind": "file", "file": "assets/cheatsheet.pdf"}
  ]
}
```
- `type`: course | certificate | path | curiosity.
- `sources` appear in the space's **Sources** section: `title`, optional `about` (a line on what it is), `url` and/or `file`; `kind` is link | video | book | article | file (a file must be in `assets/`).
- `plugins` turns plugins on for the space. Available: `cer`, `feynman`, `plot`, `html`, `spell`, `voice`.
- When the request says to add into an existing space, its current content is in `context/…`; read it, keep `name` the same and add only new modules/pages.

### pages/*.md
```markdown
---
title: The dot product
module: 1 · Vectors
lang: en
tags: [vectors, geometry]
---

# The dot product

## Intuition
How much two vectors point the same way. See [[Vectors]].

## Definition
- For $a, b \in \mathbb{R}^n$:
  - $a \cdot b = \sum_i a_i b_i$
  - $a \cdot b = |a||b|\cos\theta$

$$
\cos\theta = \frac{a \cdot b}{|a||b|}
$$

```python
import numpy as np
np.dot([1, 2], [3, 4])  # 11
```

> [!definition] Orthogonal: $a \cdot b = 0$.

> [!example] Projections use the dot product.

> [!question] Why is the dot product of perpendicular vectors zero?

### Sources
- Strang, ch. 1.2
```

| Write | You get |
|---|---|
| `# `, `## `, `### ` | heading 1, 2, 3 |
| `- text` (2 spaces per nesting level) | bullet; nested bullets |
| a plain line | a paragraph |
| fenced code with a language | highlighted code |
| `$$ … $$` on their own lines / `$x^2$` inline | equation block / inline math |
| `[[Page title]]` | link to another page |
| `#tag` | tag |
| `> [!note \| definition \| example \| warning \| question] text` | callout |
| `> [!cer]` with `> claim:`, `> evidence:`, `> reasoning:` lines | claim–evidence–reasoning block |
| `> [!feynman] Topic` then `> explanation` and `> unclear: gaps` | Feynman block |
| `![alt](assets/x.png)` / `[file: name.pdf](assets/name.pdf)` | image / file |
| `1. text` | numbered list (nests like bullets) |
| a Markdown table (`\| a \| b \|` then `\|---\|---\|`, `:---:` centres a column) | table |
| `---` on its own line | divider |
| `**bold**`, `*italic*`, `***both***`, `~~struck~~`, `<u>underlined</u>` | inline styles; they nest: `~~*Smith blamed Jones*~~` |
| `` `code` ``, `==highlight==`, `[text](https://…)` | inline code, highlight, web link |

### Formatting rules
- Use only the Markdown above. LearnCraft renders exactly these; anything else shows as raw characters.
  No HTML except `<u>…</u>`, no footnotes, no `<br>`, no emoji shortcodes, no nested blockquotes.
- Keep each table row on its own line, with the `|---|` line right under the header. Escape a `|` inside a cell as `\|`.
- Put a blank line before and after tables, code, equations, callouts and dividers.
- Inline styles may wrap each other and links (`**[[Page]]**`), but must open and close on the same line.
- Headings: `#` for the page's big sections only, `##`/`###` below; never skip from `#` to `###`.
- Prefer short paragraphs and bullets; one idea per bullet.

### Plugins: use them when they help, build one only when needed
1. Read the plugin list below (and the request's "Plugins to turn on"). When a block would teach better than plain text
   (a graph for a function, a spelling drill for vocabulary, a runnable demo for code), use that plugin and add its id to
   `track.json` → `"plugins"`.
2. Don't force a plugin where text, a table or a callout does the job.
3. Only if no plugin fits **and** the material repeats one shape many times (a vocabulary card, a verb table, a case
   brief, a lab record), define a new plugin in `plugins.json` (format below), list it in `"plugins"`, and use it.
   Say in your final message which plugin you created and why. Never make a plugin for a one-off.

### Plugin blocks (only plugins the space turns on)
A fenced block named `lc-plugin:<id>` holding JSON:
````markdown
```lc-plugin:plot
{"text": "y = sin(x)\ny = x^2/4\n(1, 2)", "fields": {"xmin": "-6", "xmax": "6"}}
```

```lc-plugin:spell
{"text": "ephemeral :: lasting a very short time\nubiquitous :: found everywhere"}
```

```lc-plugin:html
{"text": "<!doctype html><canvas id=c></canvas><script>/* draw */</script>", "fields": {"title": "Interactive demo"}}
```
````
- `plot`: one expression per line (`y = …` in x, with sin cos tan sqrt abs exp ln log, pi, e) or `(x, y)` points; fields xmin/xmax/ymin/ymax.
- `spell`: one `word :: meaning` per line (a spelling drill).
- `html`: a self-contained page (no external scripts) the user can run in the browser.
- `voice` is for the user's own recordings; don't add it.

### questions.json
```json
["When is a matrix invertible?", {"text": "Why do eigenvectors matter for PCA?", "page": "Eigenvectors"}]
```

## Before you finish
1. `manifest.json`, `track.json` and `questions.json` parse as JSON.
2. Every page listed in a module exists in `pages/`, and every `assets/` path exists.
3. Tell the user: "Open LearnCraft → AI Companion and add it."
