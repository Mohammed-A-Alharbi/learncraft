# AI helpers: AI mate and AI Companion

Back to [docs](README.md) · Package format: [AI_PACKAGES.md](AI_PACKAGES.md)

Both features are optional. They run a locally installed **[Claude Code](https://docs.claude.com/en/docs/claude-code)** CLI on a Windows computer, using your own Claude Code sign-in. LearnCraft has no API key and calls no AI service itself. Neither feature exists on Android, iOS or the web, or for a vault kept in browser storage.

## Launching Claude Code (`lc_io_native.dart`)

`LcIo.runClaude(dir, prompt, {addDirs, tools, extra, only})` → `runClaude`:

- Finds `claude.exe`, then `claude.cmd`, in `PATH`, `%USERPROFILE%\.local\bin`, `%APPDATA%\npm` (`_claudeExe`, no shell). Not found or not Windows → returns `null`.
- Starts `Process.start(exe, args, workingDirectory: dir, mode: ProcessStartMode.detachedWithStdio)` (no console window; `runInShell` only for `.cmd`). stdin is closed; stdout is read as stream-json lines; the last 30 stderr lines are kept.
- Arguments:

```
-p <prompt> --output-format stream-json --verbose
--permission-mode default                       (acceptEdits when `only` is null; no caller does that today)
--tools <only joined by ,> --strict-mcp-config --setting-sources project     (locked mode, when `only` given)
--allowedTools <tools...>                       (scoped allow rules)
--add-dir <dir>...  <extra...>
```

- Detached processes give no exit code: end of stdout completes `exitCode` with 0; `stop()` kills and completes with -1.
- `LcIo.launchClaude` (opens a visible terminal) still exists but has no caller in `lib/`.

Locked mode means: only the listed built-in tools exist, nothing outside the working folder is granted (in `-p` mode anything not allowed is refused), no MCP servers (`--strict-mcp-config` with none given), and user/global settings are not loaded (`--setting-sources project`).

## AI Companion (`lc_companion.dart`, `lc_companion_jobs.dart`)

| Item | Value |
|---|---|
| Working folder | `<vault>\.learncraft\companion\` |
| Tools (`lcCompanionTools`) | `Read, Write, Edit, MultiEdit, WebSearch, WebFetch, TodoWrite` — no Bash, no MCP |
| Allow rules (`lcCompanionRules(work)`) | `Read(./**)`, `Write(./out/<slug>/**)`, `Edit(./out/<slug>/**)`, `MultiEdit(./out/<slug>/**)`, `WebSearch`, `WebFetch`, `TodoWrite` |
| Before each run | `companion\.claude` deleted (`lcPrepareCompanion`), so planted hooks/permissions never load |
| Inputs written | `CLAUDE.md` (`lcCompanionGuide`, lists enabled plugins), `requests\<slug>.md` (`LcCompanionRequest.markdown`); when adding into a space, `context\<space>\` = `lcExport(track:, forAi: true)` + `INDEX.md` |
| Output | `out\<slug>\` (`slug = lcSlug(topic)-<yyyyMMddHHmm>`) |
| After the run | `LcIo.moveFolder(out\<slug>, inbox\<slug>)` (refuses to overwrite; copy+delete across drives), context folder deleted, job state set |
| Progress | `LcCompanionJob.read` parses `system/init` (session id), `assistant` text and tool uses (Write/Edit/Read/WebSearch/WebFetch), `result`. Without a result event: done if it wrote files, otherwise failed with stderr. Jobs list (`lcCompanionJobs`) is memory only, kept 6 h |
| Inbox | `_InboxView` polls every 6 s; a package whose job is still running is hidden; add/decline deletes the item and `requests\<name>.md` |

"Copy command" (`launch: false`) prepares the same folder but writes the request's output path as `inbox\<slug>` and copies `cd "<folder>"` / `claude "<prompt>"` to the clipboard. That session runs with the user's own Claude Code settings and permissions; LearnCraft does not lock it.

What the Companion may read: everything under `companion\` (`Read(./**)`), which includes `requests\`, `context\`, and `mate\` (AI mate chats and any in-progress mate work copies). It may write only `out\<slug>\`.

## AI mate (`lc_ai_mate.dart`)

| Item | Value |
|---|---|
| Plugin | `LcAiMatePlugin` (id `aimate`), adds a tab beside pages in spaces where it is on |
| Folder | `<root>\companion\mate\<pageId>\` — `chat.json` kept; `work\` rebuilt for each question and deleted after |
| What goes into `work\` (`lcMateWorkspace`) | `RULES.md` (`lcMateRules`); if access "page": `page.md` (page as Markdown) + `assets\` copies of its files; if "space": `space\INDEX.md` + every page of the space as Markdown (no images); attached files in `attached\` |
| Access (`LcMateAccess`, prefs `lc.mate.page` default on, `lc.mate.space` off, `lc.mate.edit2` off) | `canEdit` requires page access |
| Tools | `Read`, `Edit` (only when `canEdit`), `WebSearch`, `WebFetch` |
| Allow rules | `Read(./**)`, `Edit(./page.md)` (only when `canEdit`), `WebSearch`, `WebFetch` |
| Conversation | `--resume <session>`; a change of access (`scope` key) starts a new session so nothing seen before leaks into a narrower one |
| Applying edits | after the run, if `page.md` changed: `lcMateMerge` maps Markdown back to blocks (unchanged blocks keep ids, files, plugin data). If the page changed while it worked, the edit waits (`edit = 'waiting'`, `pending`) for the user to choose |
| Not installed | reply: "Claude Code isn't installed on this computer (or not on PATH). Install it …" |

`.claude` inside `work\` is removed because the whole `work\` folder is deleted before each question.

## Data written by AI features

Chats and the inbox live in the vault under `.learncraft/`, so they travel with it; `out\`, `context\` and `requests\` are temporary.

## Unverified

- Whether Claude Code also loads `CLAUDE.md` or `.claude` files from parent folders of the working directory (e.g. `companion\CLAUDE.md` for AI mate runs in `companion\mate\<id>\work\`). Evidence missing: Claude Code's project-root/memory lookup rules for a non-git folder were not checked here.
- Exact behaviour when Claude Code is installed but not signed in, or offline: the job fails with Claude Code's own stderr/result text.
