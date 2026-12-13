# Plugins

Back to [docs](README.md) · Concepts: [CONCEPTS.md](CONCEPTS.md#plugins)

Code: `lc_plugin.dart` (contract), `lc_plugins.dart` (registry, CER, Feynman), `lc_plugin_def.dart` (JSON definition), `lc_plugin_form.dart` (`LcFormPlugin`), `lc_plugins_view.dart` (Plugins page), `plugins/` (HTML, plot, spell, hear, voice), `lc_ai_mate.dart` (AI mate).

## Built-in plugins (`lcPluginRegistry`)

| id | Class | Block storage |
|---|---|---|
| `cer` | `LcCerPlugin` | own type `LcBlockType.cer`, `fields` claim/evidence/reasoning |
| `feynman` | `LcFeynmanPlugin` | own type `LcBlockType.feynman`, `fields` topic/explain |
| `plot` | `LcPlotPlugin` (`plugins/lc_plugin_plot.dart`) | plugin block; functions of x and points, drawn natively |
| `html` | `LcHtmlPlugin` (`plugins/lc_plugin_html.dart`) | plugin block; HTML/CSS/JS written to `plugins/html/<lcSafeFileName(blockId)>.html`, shown in WebView2 on Windows (`lcCanPreviewWeb`) or opened in the browser elsewhere |
| `spell` | `LcSpellPlugin` | plugin block; `word :: meaning` list + practice |
| `hear` | `LcHearPlugin` (`plugins/lc_plugin_hear.dart`) | a *Hear* tab in the page side panel (`LcHearPanel`, also read-only) and a plugin block; words in `text` (one per line), `fields` lang/accent/height. Plays the YouGlish widget in WebView2 on Windows, served from the virtual host `https://learncraft-hear.local/` (a temp folder) because YouTube will not play in a `file:` page; other platforms open youglish.com. The widget is free for non-commercial educational use; commercial or mobile-app use needs YouGlish's permission. |
| `voice` | `LcVoicePlugin` | plugin block; one recording in `file` (the vault's `files/`) |
| `aimate` | `LcAiMatePlugin` | adds a tab, no blocks ([AI.md](AI.md)) |

## Contract (`LcPlugin`)

- `id` never changes (saved in pages and spaces); lowercase.
- `commands(LcText)` → `/` entries (`LcPluginCommand`).
- `block(context, LcPluginBlockContext)` renders a plugin block; must work with `ctx.readOnly` and on every platform (no `dart:io` in plugin code that runs on the web).
- `plain(LcBlock)` → words for search, PDF and AI export.
- `definition` → JSON description shown on the Plugins page.
- Keep heavy work lazy (build only when on screen).

A plugin block is `LcBlock(type: LcBlockType.plugin, style: <plugin id>, text, fields, file)`: saving, backup, export and search need nothing new.

## State

| Setting | Where | Effect |
|---|---|---|
| App-wide off | `LcSettings.pluginsOff` (`setPluginEnabled`) | hidden from every space's `/` menu |
| Removed built-in | `LcSettings.pluginsRemoved` (`deletePlugin`, `restoreBuiltInPlugins`) | not listed; restorable |
| Per space | `LcTrack.plugins` | only enabled plugins in this list contribute commands (`lcPluginsFor`) |
| Usage | `LcController.pluginUsage()` | pages using each plugin in the vault (cached 30 s) |

Turning off or deleting only hides commands; existing blocks keep rendering (or show as text if the plugin is gone) and come back when the id returns.

## JSON plugins (`LcPluginDefinition`)

Stored in the vault as `plugins/<id>.json` (records of kind `lcplugin`, id `plg:<id>`); travel in `plugins.json` inside packages (imported only when the id is new and valid). Rendered by `LcFormPlugin`: each block is a form; values go to the block's `fields` (`_b` = which of the plugin's blocks).

Example (synthetic):

```json
{
  "id": "vocab",
  "name": "Vocabulary",
  "icon": "translate",
  "category": "language",
  "blocks": [
    {
      "id": "word",
      "label": "Vocabulary word",
      "summary": "{word}: {meaning}",
      "fields": [
        {"key": "word", "label": "Word", "type": "text", "required": true},
        {"key": "meaning", "label": "Meaning", "type": "longtext"}
      ]
    }
  ]
}
```

Validation (`problems()`): id matches `^[a-z][a-z0-9-]{1,39}$` and is not taken (built-in ids cannot be reused — `lcAllPlugins` ignores a definition with a built-in id); `name` present; at least one block; each block has a unique `id`, a `label`, ≥ 1 field; field keys match `^[a-z][a-z0-9_]*$` and are unique; `choice` needs `options`. Field types: `LcFieldType` (`text`, `longtext`, `number`, `choice`, `toggle`, `date`, `url`, `code`, `math`, `rating`). `url` fields open through `lcOpenWeb` (http/https/mailto only). Categories: `LcPluginDefinition.categories`.

## Writing a built-in plugin

1. Create `lib/features/learncraft/plugins/lc_plugin_<id>.dart` with a class that extends `LcPlugin`.
2. Register it in `lcPluginRegistry` (`lc_plugins.dart`).
3. Add tests next to `test/learncraft_plugin_defs_test.dart`: its commands, its block in read-only mode, and `plain()`.
4. Describe it in [CONCEPTS.md](CONCEPTS.md#built-in-plugins).
