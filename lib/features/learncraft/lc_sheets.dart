import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/entry.dart';
import '../../core/recurrence.dart';
import '../../core/reminder_offset.dart';
import '../../core/settings.dart';
import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_controller.dart';
import 'lc_markup.dart';
import 'lc_models.dart';
import 'lc_page_view.dart' show LcTagEditor;
import 'lc_plugins_view.dart' show LcSpacePlugins;
import 'lc_space_icon.dart';
import 'lc_store.dart';
import 'lc_text.dart';
import 'lc_theme.dart';

/// Opens a sheet carrying LearnCraft's providers and the interface
/// direction (sheets live in their own route).
Future<T?> lcSheet<T>(BuildContext context, WidgetBuilder builder, {double maxWidth = 560, String? theme}) {
  final t = LcText.read(context);
  final workspace = context.read<WorkspaceController>();
  final settings = context.read<AppSettings>();
  final lc = context.read<LcController>();
  // Sheets match LearnCraft's theme (or the space's), not the app's.
  final look = theme ?? LcThemed.maybeOf(context) ?? workspace.lcSettings.theme;
  return showSoftSheet<T>(
    palette: lcThemeById(look).palette,
    context,
    (sheet) => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: workspace),
        ChangeNotifierProvider.value(value: settings),
        ChangeNotifierProvider.value(value: lc),
      ],
      child: Directionality(
        textDirection: t.direction,
        // Builders get a context below the providers and the theme, so
        // `context.read<LcController>()` inside a sheet works.
        child: look == 'app'
            ? Builder(builder: builder)
            : LcThemed(
                theme: look,
                child: Builder(builder: builder),
              ),
      ),
    ),
    maxWidth: maxWidth,
  );
}

/// A short message, in LearnCraft's theme (the space's, or the default).
void lcSay(BuildContext context, String message, {bool error = false}) {
  Palette? palette;
  try {
    final look = LcThemed.maybeOf(context) ?? context.read<WorkspaceController>().lcSettings.theme;
    palette = lcThemeById(look).palette;
  } catch (_) {}
  Dewdrop.show(context, kind: error ? DewKind.error : DewKind.success, icon: error ? LcIcons.error : Icons.check_rounded, semantics: message, palette: palette);
}

/// [confirmSoft] painted in LearnCraft's theme.
Future<bool> lcConfirm(BuildContext context, {required IconData icon, required String label, String? title, String? message, String? confirmLabel, String cancelLabel = 'Cancel', bool? destructive}) {
  final look = LcThemed.maybeOf(context) ?? context.read<WorkspaceController>().lcSettings.theme;
  return confirmSoft(
    context,
    icon: icon,
    label: label,
    title: title,
    message: message,
    confirmLabel: confirmLabel,
    cancelLabel: cancelLabel,
    destructive: destructive,
    palette: lcThemeById(look).palette,
    wrap: look == 'app' ? null : (child) => LcThemed(theme: look, child: child),
  );
}

/// Runs [action]; shows its error in words when it fails.
Future<bool> lcRun(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (e) {
    if (context.mounted) {
      final w = context.read<WorkspaceController>();
      lcSay(context, e is LcException ? e.message : (w.error ?? '$e'), error: true);
    }
    return false;
  }
}

/// A sheet's frame: heading, scrolling body, primary button.
class LcSheetFrame extends StatelessWidget {
  const LcSheetFrame({super.key, required this.title, required this.children, this.action, this.icon, this.enterSaves = true});
  final String title;
  final IconData? icon;
  final List<Widget> children;
  final Widget? action;

  /// In any field: Enter saves (the sheet's main button), Shift+Enter adds a
  /// new line, Tab goes to the next field.
  final bool enterSaves;

  @override
  Widget build(BuildContext context) {
    final save = action is PrimaryButton ? (action! as PrimaryButton).onTap : null;
    final body = _body(context);
    if (!enterSaves || save == null) return body;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, e) {
        if (e is! KeyDownEvent) return KeyEventResult.ignored;
        final enter = e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter;
        if (!enter || HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
        save();
        return KeyEventResult.handled;
      },
      child: body,
    );
  }

  Widget _body(BuildContext context) {
    final p = context.palette;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(K.s14 + 8, K.s12, K.s14 + 8, K.s22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (icon != null) ...[GradientChip(icon: icon!, gradient: p.gradients[1], size: 40), const SizedBox(width: K.s12)],
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink),
                  ),
                ),
              ],
            ),
            const SizedBox(height: K.s18),
            ...children,
            if (action != null) ...[const SizedBox(height: K.s22), Center(child: action!)],
          ],
        ),
      ),
    );
  }
}

InputDecoration lcInput(String label, {IconData? icon, String? hint}) => InputDecoration(labelText: label, hintText: hint, prefixIcon: icon == null ? null : Icon(icon));

/// One-line text prompt ("Module name"). Null when cancelled.
Future<String?> lcPrompt(BuildContext context, {required String title, required String label, String initial = '', IconData icon = LcIcons.edit, int maxLines = 1}) =>
    lcSheet<String>(context, (context) => _Prompt(title: title, label: label, initial: initial, icon: icon, maxLines: maxLines));

class _Prompt extends StatefulWidget {
  const _Prompt({required this.title, required this.label, required this.initial, required this.icon, required this.maxLines});
  final String title, label, initial;
  final IconData icon;
  final int maxLines;
  @override
  State<_Prompt> createState() => _PromptState();
}

class _PromptState extends State<_Prompt> {
  late final _c = TextEditingController(text: widget.initial);
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _done() {
    if (_c.text.trim().isEmpty) return;
    Navigator.pop(context, _c.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    return LcSheetFrame(
      title: widget.title,
      icon: widget.icon,
      action: PrimaryButton(icon: Icons.check_rounded, tooltip: t('Save'), label: t('Save'), onTap: _done),
      children: [TextField(controller: _c, autofocus: true, maxLines: widget.maxLines, minLines: 1, decoration: lcInput(widget.label), onSubmitted: (_) => _done())],
    );
  }
}

String lcTypeName(LcText t, LcTrackType type) => switch (type) {
  LcTrackType.course => t('Course'),
  LcTrackType.certificate => t('Certificate'),
  LcTrackType.path => t('Learning path'),
  LcTrackType.curiosity => t('Curiosity'),
};

IconData lcTypeIcon(LcTrackType type) => switch (type) {
  LcTrackType.course => LcIcons.course,
  LcTrackType.certificate => LcIcons.certificate,
  LcTrackType.path => LcIcons.track,
  LcTrackType.curiosity => Icons.explore_outlined,
};

String lcStatusName(LcText t, LcTrackStatus s) => switch (s) {
  LcTrackStatus.planned => t('Planned'),
  LcTrackStatus.active => t('Active'),
  LcTrackStatus.paused => t('Paused'),
  LcTrackStatus.done => t('Done'),
  LcTrackStatus.archived => t('Archived'),
};

IconData lcStatusIcon(LcTrackStatus s) => switch (s) {
  LcTrackStatus.planned => Icons.event_note_outlined,
  LcTrackStatus.active => Icons.play_circle_outline_rounded,
  LcTrackStatus.paused => Icons.pause_circle_outline_rounded,
  LcTrackStatus.done => LcIcons.success,
  LcTrackStatus.archived => Icons.inventory_2_outlined,
};

/// Notebook groups in the library, in order. Active holds planned ones too.
const lcStatusGroups = [
  (LcTrackStatus.active, [LcTrackStatus.active, LcTrackStatus.planned]),
  (LcTrackStatus.paused, [LcTrackStatus.paused]),
  (LcTrackStatus.done, [LcTrackStatus.done]),
  (LcTrackStatus.archived, [LcTrackStatus.archived]),
];

// ---------------------------------------------------------------------------
// Track
// ---------------------------------------------------------------------------

Future<LcTrack?> lcEditTrack(BuildContext context, {LcTrack? track}) => lcSheet<LcTrack>(context, (_) => _TrackEditor(track: track));

class _TrackEditor extends StatefulWidget {
  const _TrackEditor({this.track});
  final LcTrack? track;
  @override
  State<_TrackEditor> createState() => _TrackEditorState();
}

class _TrackEditorState extends State<_TrackEditor> {
  late final _name = TextEditingController(text: widget.track?.name ?? '');
  late final _provider = TextEditingController(text: widget.track?.provider ?? '');
  late final _about = TextEditingController(text: widget.track?.about ?? '');
  late LcTrackType _type = widget.track?.type ?? LcTrackType.course;
  late LcTrackStatus _status = widget.track?.status ?? LcTrackStatus.active;
  late String _lang = widget.track?.lang ?? (LcText.read(context).ar ? 'ar' : 'en');
  // Themes are app-wide now (Settings); a space keeps any old value unused.
  late final String _theme = widget.track?.theme ?? '';
  late DateTime? _target = widget.track?.target;
  // No colour choice in the editor; a space keeps the tone it has (new: 1).
  late final int _tone = widget.track?.tone ?? 1;
  late List<String> _plugins = widget.track?.plugins ?? const [];
  late String _icon = widget.track?.icon ?? '';
  late List<String> _tags = widget.track?.tags ?? const [];
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _provider.dispose();
    _about.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = LcText.read(context);
    if (_name.text.trim().isEmpty) {
      lcSay(context, t('Give the space a name.'), error: true);
      return;
    }
    final lc = context.read<LcController>();
    setState(() => _busy = true);
    final old = widget.track;
    final track = old == null
        ? LcTrack(
            id: lcNewId(),
            name: _name.text.trim(),
            type: _type,
            status: _status,
            provider: _provider.text.trim(),
            about: _about.text.trim(),
            lang: _lang,
            target: _target,
            tone: _tone,
            theme: _theme,
            plugins: _plugins,
            icon: _icon,
            tags: _tags,
            created: lc.now,
            order: lc.workspace.lcTracks.length,
          )
        : old.copyWith(
            name: _name.text.trim(),
            type: _type,
            status: _status,
            provider: _provider.text.trim(),
            about: _about.text.trim(),
            lang: _lang,
            target: _target,
            clearTarget: _target == null,
            tone: _tone,
            theme: _theme,
            plugins: _plugins,
            icon: _icon,
            tags: _tags,
          );
    final ok = await lcRun(context, () => lc.saveTrack(track));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, track);
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    return LcSheetFrame(
      title: widget.track == null ? t('New space') : t('Edit space'),
      icon: lcTypeIcon(_type),
      action: PrimaryButton(icon: Icons.check_rounded, tooltip: t('Save'), label: t('Save'), busy: _busy, onTap: _save),
      children: [
        TextField(
          controller: _name,
          autofocus: widget.track == null,
          decoration: lcInput(t('Name'), icon: Icons.title_rounded, hint: t('e.g. Machine Learning, AWS Solutions Architect')),
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Icon')),
        Row(
          children: [
            LcSpaceBadge(
              track: LcTrack(id: '', name: '', type: _type, tone: _tone, icon: _icon),
              size: 44,
            ),
            const SizedBox(width: K.s12),
            OutlinedButton.icon(
              onPressed: () async {
                final picked = await lcPickSpaceIcon(context, current: _icon, tone: _tone);
                if (picked != null && mounted) setState(() => _icon = picked);
              },
              icon: const Icon(LcIcons.search, size: 16),
              label: Text(_icon.isEmpty ? t('Choose an icon…') : t('Change icon…')),
            ),
            if (_icon.isNotEmpty) ...[const SizedBox(width: K.s6), TextButton(onPressed: () => setState(() => _icon = ''), child: Text(t('Remove')))],
          ],
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Tags')),
        LcTagEditor(
          key: const ValueKey('space-tags'),
          tags: _tags,
          suggestions: lcTagSuggestions(context),
          openHint: t('Spaces tagged {t}'),
          onOpen: (_) {},
          onChanged: (v) => setState(() => _tags = lcCleanTags(v)),
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Kind')),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            for (final type in LcTrackType.values)
              SoftPill(label: lcTypeName(t, type), tooltip: lcTypeName(t, type), icon: lcTypeIcon(type), selected: _type == type, gradient: p.gradients[1], onTap: () => setState(() => _type = type)),
          ],
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _provider,
          decoration: lcInput(t('Provider (optional)'), icon: Icons.apartment_rounded, hint: t('University, Coursera, a book…')),
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _about,
          maxLines: 3,
          minLines: 1,
          decoration: lcInput(t('Goal (optional)'), icon: LcIcons.goal, hint: t('Why are you learning this?')),
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Status')),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            for (final s in LcTrackStatus.values)
              SoftPill(label: lcStatusName(t, s), tooltip: lcStatusName(t, s), selected: _status == s, gradient: p.gradients[1], onTap: () => setState(() => _status = s)),
          ],
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Plugins')),
        LcSpacePlugins(value: _plugins, onChanged: (v) => setState(() => _plugins = v)),
        const SizedBox(height: K.s14),
        SectionLabel(t('Target or exam date')),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            SoftPill(
              label: _target == null ? t('Pick a date') : t.date(_target!),
              tooltip: t('Target or exam date'),
              icon: Icons.event_outlined,
              selected: _target != null,
              gradient: p.gradients[1],
              onTap: () async {
                final d = await showDatePicker(context: context, initialDate: _target ?? DateTime.now().add(const Duration(days: 30)), firstDate: DateTime(2000), lastDate: DateTime(2100));
                if (d != null) setState(() => _target = d);
              },
            ),
            if (_target != null) SoftPill(label: t('No date'), tooltip: t('No date'), onTap: () => setState(() => _target = null)),
          ],
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Language of new pages')),
        Wrap(
          spacing: K.s6,
          children: [
            SoftPill(label: 'العربية', tooltip: 'Arabic', selected: _lang == 'ar', gradient: p.gradients[1], onTap: () => setState(() => _lang = 'ar')),
            SoftPill(label: 'English', tooltip: 'English', selected: _lang == 'en', gradient: p.gradients[1], onTap: () => setState(() => _lang = 'en')),
          ],
        ),
      ],
    );
  }
}

/// Theme swatches with names. [includeDefault] adds "LearnCraft default".
class LcThemePicker extends StatelessWidget {
  const LcThemePicker({super.key, required this.value, required this.onPick, this.includeDefault = false});
  final String value;
  final ValueChanged<String> onPick;
  final bool includeDefault;

  /// Saves your themes (JSON definitions) in the vault's settings.
  static Future<void> _saveThemes(BuildContext context, List<String> themes) async {
    final w = context.read<WorkspaceController>();
    lcSetCustomThemes(themes);
    await w.lcSaveSettings(w.lcSettings.copyWith(themes: themes));
  }

  /// Adds a theme from JSON, or edits [theme]; picks it when saved.
  Future<void> _edit(BuildContext context, [LcTheme? theme]) async {
    final json = await lcEditThemeJson(context, theme: theme);
    if (json == null || !context.mounted) return;
    final w = context.read<WorkspaceController>();
    final (made, _) = lcParseTheme(json);
    if (made == null) return;
    final list = [
      for (final d in w.lcSettings.themes)
        if (lcParseTheme(d).$1?.id != made.id && lcParseTheme(d).$1?.id != theme?.id) d,
      json,
    ];
    await _saveThemes(context, list);
    if (context.mounted) onPick(made.id);
  }

  Future<void> _menu(BuildContext context, LcTheme theme, Offset? at) async {
    final t = LcText.read(context);
    final choice = await showContextMenu(
      context,
      at: at,
      title: theme.name,
      items: [
        LcMenuItem('edit', t('Edit JSON…'), icon: LcIcons.edit),
        LcMenuItem('delete', t('Delete theme'), icon: LcIcons.delete, destructive: true),
      ],
    );
    if (!context.mounted) return;
    if (choice == 'edit') {
      await _edit(context, theme);
    } else if (choice == 'delete') {
      final w = context.read<WorkspaceController>();
      await _saveThemes(context, [
        for (final d in w.lcSettings.themes)
          if (lcParseTheme(d).$1?.id != theme.id) d,
      ]);
      if (value == theme.id && context.mounted) onPick('light');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final edit = context.read<LcController>().authoring;
    Widget tile({required String label, required bool selected, required VoidCallback onTap, required Widget preview, ValueChanged<Offset?>? onMenu}) => Tooltip(
      message: label,
      child: ContextMenuRegion(
        enabled: onMenu != null,
        onMenu: (at) => onMenu?.call(at),
        child: Pressable(
          label: label,
          selected: selected,
          radius: K.rInput,
          onTap: onTap,
          child: AnimatedContainer(
            duration: K.state,
            width: 104,
            padding: const EdgeInsets.all(K.s6),
            decoration: BoxDecoration(
              color: p.field,
              borderRadius: BorderRadius.circular(K.rInput),
              border: Border.all(color: selected ? p.gradients[1][1] : Colors.transparent, width: 2),
            ),
            child: Column(
              children: [
                SizedBox(height: 44, child: preview),
                const SizedBox(height: K.s6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: p.ink),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Widget swatch(Palette pal) => Container(
      decoration: BoxDecoration(
        color: pal.bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: pal.line),
      ),
      padding: const EdgeInsets.all(K.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            height: 6,
            width: 50,
            decoration: BoxDecoration(color: pal.ink, borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(height: 4),
          Container(
            height: 6,
            width: 34,
            decoration: BoxDecoration(color: pal.gradients[1][1], borderRadius: BorderRadius.circular(3)),
          ),
          const SizedBox(height: 4),
          Container(
            height: 6,
            width: 42,
            decoration: BoxDecoration(color: pal.mute, borderRadius: BorderRadius.circular(3)),
          ),
        ],
      ),
    );
    return Wrap(
      spacing: K.s12,
      runSpacing: K.s12,
      children: [
        if (includeDefault) tile(label: t('LearnCraft default'), selected: value.isEmpty, onTap: () => onPick(''), preview: swatch(p)),
        for (final th in lcThemes)
          if (th.palette != null)
            tile(
              label: th.label(t.ar),
              selected: lcThemeById(value).id == th.id,
              onTap: () => onPick(th.id),
              preview: swatch(th.palette!),
              onMenu: th.custom && edit ? (at) => _menu(context, th, at) : null,
            ),
        if (edit)
          tile(
            label: t('Add a theme'),
            selected: false,
            onTap: () => _edit(context),
            preview: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.line),
              ),
              child: Center(child: Icon(LcIcons.add, color: p.mute)),
            ),
          ),
      ],
    );
  }
}

/// Writes or edits a theme's JSON, checked as you type (contrast included),
/// with the rules ready to copy for an AI. Returns the JSON when saved.
Future<String?> lcEditThemeJson(BuildContext context, {LcTheme? theme}) => lcSheet<String>(context, (_) => _ThemeJsonEditor(theme: theme));

class _ThemeJsonEditor extends StatefulWidget {
  const _ThemeJsonEditor({this.theme});
  final LcTheme? theme;
  @override
  State<_ThemeJsonEditor> createState() => _ThemeJsonEditorState();
}

class _ThemeJsonEditorState extends State<_ThemeJsonEditor> {
  late final _json = TextEditingController(text: widget.theme?.json ?? '');

  @override
  void dispose() {
    _json.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final text = _json.text.trim();
    final (theme, problems) = text.isEmpty ? (null, const <String>[]) : lcParseTheme(text);
    final pal = theme?.palette;
    return LcSheetFrame(
      icon: Icons.palette_outlined,
      title: widget.theme == null ? t('Add a theme') : t('Edit {n}', {'n': widget.theme!.name}),
      children: [
        Text(t('Paste a theme written as JSON. Copy the rules below and give them to an AI ("make me a calm green theme") to get one.'), style: TextStyle(color: p.mute, fontSize: 13)),
        const SizedBox(height: K.s12),
        Soft(
          color: p.field,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t('Rules for the JSON'),
                      style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
                    ),
                  ),
                  TextButton.icon(
                    key: const ValueKey('copy-theme-rules'),
                    onPressed: () async {
                      await Clipboard.setData(const ClipboardData(text: lcThemeRules));
                      if (context.mounted) lcSay(context, t('Rules copied. Paste them to an AI with the look you want.'));
                    },
                    icon: const Icon(Icons.copy_rounded, size: 16),
                    label: Text(t('Copy for AI')),
                  ),
                ],
              ),
              const SizedBox(height: K.s6),
              SizedBox(
                height: 120,
                child: SingleChildScrollView(
                  child: SelectableText(
                    lcThemeRules,
                    style: TextStyle(color: p.ink, fontSize: 12, fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas', 'Courier New'], height: 1.4),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: K.s12),
        TextField(
          key: const ValueKey('theme-json'),
          controller: _json,
          minLines: 6,
          maxLines: 12,
          style: TextStyle(color: p.ink, fontSize: 13, fontFamily: 'JetBrainsMono', fontFamilyFallback: const ['Consolas', 'Courier New']),
          decoration: InputDecoration(
            filled: true,
            fillColor: p.field,
            hintText: '{ "id": "ocean", "name": "Ocean", "dark": false, … }',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(K.rInput), borderSide: BorderSide.none),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: K.s12),
        if (problems.isNotEmpty)
          for (final x in problems)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, size: 16, color: p.error[1]),
                  const SizedBox(width: K.s6),
                  Expanded(
                    child: Text(x, style: TextStyle(color: p.ink, fontSize: 13)),
                  ),
                ],
              ),
            ),
        if (pal != null)
          Container(
            padding: const EdgeInsets.all(K.s14),
            decoration: BoxDecoration(color: pal.bg, borderRadius: BorderRadius.circular(K.rInput)),
            child: Container(
              padding: const EdgeInsets.all(K.s14),
              decoration: BoxDecoration(
                color: pal.surface,
                borderRadius: BorderRadius.circular(K.rInput),
                border: Border.all(color: pal.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    theme!.name,
                    style: TextStyle(color: pal.ink, fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(t('Main text reads clearly on every surface.'), style: TextStyle(color: pal.ink, fontSize: 14)),
                  Text(t('Secondary text: dates, counts and hints.'), style: TextStyle(color: pal.mute, fontSize: 12.5)),
                  const SizedBox(height: K.s6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: pal.field, borderRadius: BorderRadius.circular(8)),
                    child: Text(t('A text box'), style: TextStyle(color: pal.ink, fontSize: 13)),
                  ),
                  const SizedBox(height: K.s6),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    decoration: BoxDecoration(color: pal.gradients[1][1], borderRadius: BorderRadius.circular(8)),
                    child: Text(
                      t('A button'),
                      style: TextStyle(color: Palette.on(pal.gradients[1][1]), fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: K.s14),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TextButton(onPressed: () => Navigator.pop(context), child: Text(t('Cancel'))),
            const SizedBox(width: K.s6),
            FilledButton(key: const ValueKey('save-theme'), onPressed: theme == null ? null : () => Navigator.pop(context, theme.json), child: Text(t('Save theme'))),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Cards
// ---------------------------------------------------------------------------

/// Creates or edits a card by hand. Returns the saved cards.
Future<List<LcCard>?> lcEditCard(BuildContext context, {LcCard? card, String? track, String? page, String front = '', String back = '', String lang = 'en'}) =>
    lcSheet<List<LcCard>>(context, (_) => _CardEditor(card: card, track: track, page: page, front: front, back: back, lang: lang));

class _CardEditor extends StatefulWidget {
  const _CardEditor({this.card, this.track, this.page, this.front = '', this.back = '', this.lang = 'en'});
  final LcCard? card;
  final String? track, page;
  final String front, back, lang;
  @override
  State<_CardEditor> createState() => _CardEditorState();
}

class _CardEditorState extends State<_CardEditor> {
  late final _front = TextEditingController(text: widget.card?.front ?? widget.front);
  late final _back = TextEditingController(text: widget.card?.back ?? widget.back);
  late String _lang = widget.card?.lang ?? widget.lang;
  late bool _reverse = false;
  bool _busy = false;

  @override
  void dispose() {
    _front.dispose();
    _back.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = LcText.read(context);
    final lc = context.read<LcController>();
    final front = _front.text.trim();
    final back = _back.text.trim();
    final groups = lcClozeGroups(front);
    if (front.isEmpty || (groups.isEmpty && back.isEmpty)) {
      lcSay(context, t('Write a question and its answer, or a {{cloze}}.'), error: true);
      return;
    }
    final old = widget.card;
    final cards = <LcCard>[];
    if (old != null) {
      cards.add(old.copyWith(front: front, back: back, lang: _lang));
    } else if (groups.isNotEmpty) {
      for (final g in groups) {
        cards.add(LcCard(id: lcNewId(), front: front, back: back, type: LcCardType.cloze, cloze: g, track: widget.track, page: widget.page, lang: _lang, created: lc.now));
      }
    } else {
      cards.add(LcCard(id: lcNewId(), front: front, back: back, track: widget.track, page: widget.page, lang: _lang, created: lc.now));
      if (_reverse) {
        cards.add(LcCard(id: lcNewId(), front: back, back: front, track: widget.track, page: widget.page, lang: _lang, created: lc.now));
      }
    }
    setState(() => _busy = true);
    final ok = await lcRun(context, () => lc.saveCards(cards));
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context, cards);
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final dir = _lang == 'ar' ? TextDirection.rtl : TextDirection.ltr;
    final cloze = lcClozeGroups(_front.text).length;
    return LcSheetFrame(
      title: widget.card == null ? t('New card') : t('Edit card'),
      icon: LcIcons.flashcards,
      action: PrimaryButton(icon: Icons.check_rounded, tooltip: t('Save'), label: t('Save'), busy: _busy, onTap: _save),
      children: [
        Wrap(
          spacing: K.s6,
          children: [
            SoftPill(label: 'العربية', tooltip: 'Arabic', selected: _lang == 'ar', gradient: p.gradients[1], onTap: () => setState(() => _lang = 'ar')),
            SoftPill(label: 'English', tooltip: 'English', selected: _lang == 'en', gradient: p.gradients[1], onTap: () => setState(() => _lang = 'en')),
          ],
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _front,
          textDirection: dir,
          maxLines: 5,
          minLines: 2,
          onChanged: (_) => setState(() {}),
          decoration: lcInput(t('Front: question or {{cloze}} text'), icon: LcIcons.quiz),
        ),
        const SizedBox(height: K.s6),
        Text(
          cloze > 0 ? t('{n} cloze cards will be made.', {'n': cloze}) : t('Tip: wrap words in {{ }} to hide them, e.g. The capital is {{Riyadh}}.'),
          style: TextStyle(fontSize: 12.5, color: p.mute),
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _back,
          textDirection: dir,
          maxLines: 6,
          minLines: 2,
          decoration: lcInput(cloze > 0 ? t('Extra (optional)') : t('Back: answer'), icon: Icons.lightbulb_outline_rounded),
        ),
        if (widget.card == null && cloze == 0) ...[
          const SizedBox(height: K.s14),
          SoftPill(
            label: t('Also make the reverse card'),
            tooltip: t('Also make the reverse card'),
            icon: Icons.swap_horiz_rounded,
            selected: _reverse,
            gradient: p.gradients[1],
            onTap: () => setState(() => _reverse = !_reverse),
          ),
        ],
        const SizedBox(height: K.s14),
        if (_front.text.isNotEmpty) ...[
          SectionLabel(t('Preview')),
          Directionality(
            textDirection: dir,
            child: Soft(
              color: p.field,
              child: LcRichText(_front.text, clozeMode: cloze > 0 ? LcClozeMode.front : LcClozeMode.none, clozeGroup: 1),
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Highlights
// ---------------------------------------------------------------------------

enum LcHighlightResult { saved, deleted, card }

/// Edits a highlight's comment, tags, linked page and colour.
Future<(LcHighlightResult, LcHighlight)?> lcEditHighlight(BuildContext context, LcHighlight h, {String? theme}) =>
    lcSheet<(LcHighlightResult, LcHighlight)>(context, (_) => _HighlightEditor(h: h), theme: theme);

class _HighlightEditor extends StatefulWidget {
  const _HighlightEditor({required this.h});
  final LcHighlight h;
  @override
  State<_HighlightEditor> createState() => _HighlightEditorState();
}

class _HighlightEditorState extends State<_HighlightEditor> {
  late final _note = TextEditingController(text: widget.h.note);
  late final _tags = TextEditingController(text: widget.h.tags.join(', '));
  late final _link = TextEditingController(text: widget.h.link);
  late int _color = widget.h.color;
  @override
  void dispose() {
    _note.dispose();
    _tags.dispose();
    _link.dispose();
    super.dispose();
  }

  LcHighlight get _value => widget.h.copyWith(
    note: _note.text.trim(),
    tags: [
      for (final s in _tags.text.split(','))
        if (s.trim().isNotEmpty) s.trim(),
    ],
    link: _link.text.trim(),
    color: _color,
  );

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final titles = context.read<WorkspaceController>().lcPages.map((p) => p.title).toList();
    return LcSheetFrame(
      title: t('Highlight'),
      icon: Icons.border_color_outlined,
      action: PrimaryButton(icon: Icons.check_rounded, tooltip: t('Save'), label: t('Save'), onTap: () => Navigator.pop(context, (LcHighlightResult.saved, _value))),
      children: [
        Soft(
          color: p.gradients[_color][0].withAlpha(70),
          child: Text(
            '“${widget.h.text}”',
            style: TextStyle(fontSize: 15, color: p.ink, fontStyle: FontStyle.italic),
          ),
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _note,
          maxLines: 4,
          minLines: 1,
          decoration: lcInput(t('Comment'), icon: Icons.comment_outlined),
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _tags,
          decoration: lcInput(t('Tags (comma separated)'), icon: LcIcons.tag),
        ),
        const SizedBox(height: K.s14),
        Autocomplete<String>(
          initialValue: TextEditingValue(text: widget.h.link),
          optionsBuilder: (v) => titles.where((x) => v.text.isNotEmpty && x.toLowerCase().contains(v.text.toLowerCase())).take(6),
          onSelected: (v) => _link.text = v,
          fieldViewBuilder: (context, c, focus, submit) {
            c.addListener(() => _link.text = c.text);
            return TextField(
              controller: c,
              focusNode: focus,
              decoration: lcInput(t('Link to page'), icon: LcIcons.link),
            );
          },
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Colour')),
        Wrap(
          spacing: K.s12,
          children: [for (var i = 0; i < 5; i++) SelectCircle(selected: _color == i, tooltip: Palette.shadeNames[i], gradient: p.gradients[i], size: 36, onTap: () => setState(() => _color = i))],
        ),
        const SizedBox(height: K.s18),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            SoftPill(label: t('Make card'), tooltip: t('Make card'), icon: LcIcons.flashcards, onTap: () => Navigator.pop(context, (LcHighlightResult.card, _value))),
            SoftPill(label: t('Remove highlight'), tooltip: t('Remove highlight'), icon: LcIcons.delete, onTap: () => Navigator.pop(context, (LcHighlightResult.deleted, _value))),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Sources
// ---------------------------------------------------------------------------

// The source editor lives in lc_sources.dart.

// ---------------------------------------------------------------------------
// Schedule sessions
// ---------------------------------------------------------------------------

String lcSessionName(LcText t, String type) => switch (type) {
  'lab' => t('Lab'),
  'tutorial' => t('Tutorial'),
  'study' => t('Study session'),
  'exam' => t('Exam'),
  'deadline' => t('Deadline'),
  _ => t('Lecture'),
};

IconData lcSessionIcon(String type) => switch (type) {
  'lab' => Icons.science_outlined,
  'tutorial' => Icons.groups_outlined,
  'study' => Icons.self_improvement_rounded,
  'exam' => Icons.assignment_outlined,
  'deadline' => LcIcons.goal,
  _ => Icons.co_present_outlined,
};

Future<Entry?> lcEditSession(BuildContext context, {Entry? session, String? track, String? module}) => lcSheet<Entry>(context, (_) => _SessionEditor(session: session, track: track, module: module));

class _SessionEditor extends StatefulWidget {
  const _SessionEditor({this.session, this.track, this.module});
  final Entry? session;
  final String? track, module;
  @override
  State<_SessionEditor> createState() => _SessionEditorState();
}

class _SessionEditorState extends State<_SessionEditor> {
  late final _title = TextEditingController(text: widget.session?.title ?? '');
  late final _location = TextEditingController(text: '${widget.session?.extra['location'] ?? ''}');
  late final _link = TextEditingController(text: '${widget.session?.extra['link'] ?? ''}');
  late String _type = '${widget.session?.extra['type'] ?? 'lecture'}';
  late String? _track = widget.session?.extra['track'] as String? ?? widget.track;
  late DateTime _start = widget.session?.date ?? _nextHour();
  late int _minutes = widget.session?.endDate?.difference(_start).inMinutes ?? 90;
  late bool _weekly = widget.session?.repeat.frequency == RepeatFrequency.weekly;
  late Set<int> _days = {...?widget.session?.repeat.weekdays};
  late DateTime? _until = widget.session?.repeat.until;
  late int _remind = widget.session?.reminders.firstOrNull?.toMinutes() ?? 15;
  bool _busy = false;

  static DateTime _nextHour() {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, n.hour + 1);
  }

  @override
  void dispose() {
    _title.dispose();
    _location.dispose();
    _link.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = LcText.read(context);
    final w = context.read<WorkspaceController>();
    final lc = context.read<LcController>();
    final title = _title.text.trim().isEmpty ? '${lcSessionName(t, _type)}${_track == null ? '' : ' · ${w.lcTrack(_track)?.name ?? ''}'}' : _title.text.trim();
    final entry = lc.session(
      id: widget.session?.id,
      title: title,
      start: _start,
      end: _start.add(Duration(minutes: _type == 'deadline' ? 0 : _minutes)),
      track: _track,
      module: widget.module ?? widget.session?.extra['module'] as String?,
      type: _type,
      location: _location.text.trim(),
      link: _link.text.trim(),
      repeat: _weekly ? RepeatRule(frequency: RepeatFrequency.weekly, weekdays: _days.isEmpty ? [_start.weekday] : (_days.toList()..sort()), until: _until) : const RepeatRule(),
      reminders: [if (_remind >= 0) ReminderOffset(_remind, ReminderUnit.minutes), if (_type == 'exam' || _type == 'deadline') const ReminderOffset(1, ReminderUnit.days)],
    );
    setState(() => _busy = true);
    final ok = await w.save(entry, base: widget.session);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) {
      Navigator.pop(context, entry);
    } else {
      lcSay(context, w.error ?? t('Could not save.'), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final w = context.watch<WorkspaceController>();
    const reminderChoices = [-1, 0, 5, 10, 15, 30, 60, 1440];
    String remindName(int m) => switch (m) {
      -1 => t('No alert'),
      0 => t('At start'),
      1440 => t('1 day before'),
      60 => t('1 hour before'),
      _ => t('{n} min before', {'n': m}),
    };
    return LcSheetFrame(
      title: widget.session == null ? t('Add to schedule') : t('Edit session'),
      icon: lcSessionIcon(_type),
      action: PrimaryButton(icon: Icons.check_rounded, tooltip: t('Save'), label: t('Save'), busy: _busy, onTap: _save),
      children: [
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            for (final type in lcSessionTypes)
              SoftPill(
                label: lcSessionName(t, type),
                tooltip: lcSessionName(t, type),
                icon: lcSessionIcon(type),
                selected: _type == type,
                gradient: p.gradients[1],
                onTap: () => setState(() => _type = type),
              ),
          ],
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _title,
          decoration: lcInput(t('Title (optional)'), icon: Icons.title_rounded, hint: t('e.g. Lecture 4: Gradient descent')),
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Space')),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            SoftPill(label: t('None'), tooltip: t('None'), selected: _track == null, gradient: p.gradients[1], onTap: () => setState(() => _track = null)),
            for (final tr in w.lcTracks) SoftPill(label: tr.name, tooltip: tr.name, selected: _track == tr.id, gradient: p.gradients[tr.tone], onTap: () => setState(() => _track = tr.id)),
          ],
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('When')),
        SoftPill(
          label: t.day(_start),
          tooltip: t('Date'),
          icon: Icons.event_outlined,
          onTap: () async {
            final d = await showDatePicker(context: context, initialDate: _start, firstDate: DateTime(2000), lastDate: DateTime(2100));
            if (d != null) setState(() => _start = DateTime(d.year, d.month, d.day, _start.hour, _start.minute));
          },
        ),
        const SizedBox(height: K.s6),
        SoftPill(
          label: t.time(_start),
          tooltip: t('Time'),
          icon: Icons.schedule_rounded,
          onTap: () async {
            final tm = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_start));
            if (tm != null) setState(() => _start = DateTime(_start.year, _start.month, _start.day, tm.hour, tm.minute));
          },
        ),
        if (_type != 'deadline') ...[
          const SizedBox(height: K.s14),
          SectionLabel(t('Length')),
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            children: [
              for (final m in [30, 50, 60, 75, 90, 120, 180])
                SoftPill(label: t('{n} min', {'n': m}), tooltip: t('{n} min', {'n': m}), selected: _minutes == m, gradient: p.gradients[1], onTap: () => setState(() => _minutes = m)),
            ],
          ),
        ],
        const SizedBox(height: K.s14),
        SectionLabel(t('Repeats')),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            SoftPill(label: t('Once'), tooltip: t('Once'), selected: !_weekly, gradient: p.gradients[1], onTap: () => setState(() => _weekly = false)),
            SoftPill(label: t('Every week'), tooltip: t('Every week'), selected: _weekly, gradient: p.gradients[1], onTap: () => setState(() => _weekly = true)),
          ],
        ),
        if (_weekly) ...[
          const SizedBox(height: K.s12),
          Wrap(
            spacing: K.s6,
            runSpacing: K.s6,
            children: [
              for (final d in [7, 1, 2, 3, 4, 5, 6])
                SoftPill(
                  label: t.day(DateTime(2024, 1, d)).split(',').first,
                  tooltip: t.day(DateTime(2024, 1, d)).split(',').first,
                  selected: _days.contains(d) || (_days.isEmpty && _start.weekday == d),
                  gradient: p.gradients[1],
                  onTap: () => setState(() {
                    if (_days.isEmpty) _days = {_start.weekday};
                    _days.contains(d) ? _days.remove(d) : _days.add(d);
                  }),
                ),
            ],
          ),
          const SizedBox(height: K.s12),
          SoftPill(
            label: _until == null ? t('Until: no end') : t('Until {d}', {'d': t.date(_until!)}),
            tooltip: t('Last week of classes'),
            icon: Icons.event_busy_outlined,
            onTap: () async {
              final d = await showDatePicker(context: context, initialDate: _until ?? _start.add(const Duration(days: 105)), firstDate: _start, lastDate: DateTime(2100));
              setState(() => _until = d);
            },
          ),
        ],
        const SizedBox(height: K.s14),
        SectionLabel(t('Alert')),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            for (final m in reminderChoices) SoftPill(label: remindName(m), tooltip: remindName(m), selected: _remind == m, gradient: p.gradients[1], onTap: () => setState(() => _remind = m)),
          ],
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _location,
          decoration: lcInput(t('Room or place (optional)'), icon: Icons.place_outlined),
        ),
        const SizedBox(height: K.s14),
        TextField(
          controller: _link,
          decoration: lcInput(t('Meeting or course link (optional)'), icon: LcIcons.link),
        ),
      ],
    );
  }
}

extension on ReminderOffset {
  int toMinutes() => switch (unit) {
    ReminderUnit.minutes => amount,
    ReminderUnit.hours => amount * 60,
    ReminderUnit.days => amount * 1440,
    ReminderUnit.weeks => amount * 10080,
    ReminderUnit.months => amount * 43200,
  };
}

/// A titled group that folds open and closed; remembers its state per session.
class LcFold extends StatefulWidget {
  const LcFold({super.key, required this.id, required this.header, required this.children, this.open = false, this.initiallyOpen = false});
  final String id;
  final Widget Function(bool open) header;
  final List<Widget> children;

  /// Opens it when this turns true (e.g. it now holds the space you are
  /// in). The header still folds it again.
  final bool open;

  /// Open until the user folds it.
  final bool initiallyOpen;
  static final _state = <String, bool>{};
  @override
  State<LcFold> createState() => _LcFoldState();
}

class _LcFoldState extends State<LcFold> {
  bool get _open => LcFold._state[widget.id] ?? (widget.open || widget.initiallyOpen);

  @override
  void didUpdateWidget(LcFold old) {
    super.didUpdateWidget(old);
    // Reveal what you just went to, even inside a group you had folded.
    if (widget.open && !old.open) LcFold._state.remove(widget.id);
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      InkWell(borderRadius: BorderRadius.circular(10), onTap: () => setState(() => LcFold._state[widget.id] = !_open), child: widget.header(_open)),
      if (_open) ...widget.children,
    ],
  );
}

/// Right-click (or long-press) menu on a notebook: move it to another group.
Future<void> lcMoveTrackMenu(BuildContext context, LcTrack track, Offset? at) async {
  final t = LcText.read(context);
  final p = context.palette;
  final lc = context.read<LcController>();
  final box = context.findRenderObject() as RenderBox?;
  final pos = at ?? box?.localToGlobal(box.size.center(Offset.zero)) ?? Offset.zero;
  final picked = await showMenu<LcTrackStatus>(
    context: context,
    color: p.surface,
    position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
    items: [
      PopupMenuItem(
        enabled: false,
        height: 32,
        child: Text(
          t('Move to'),
          style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w800),
        ),
      ),
      for (final s in LcTrackStatus.values)
        PopupMenuItem(
          value: s,
          enabled: s != track.status,
          child: Row(
            children: [
              Icon(lcStatusIcon(s), size: 18, color: s == track.status ? p.ink : p.mute),
              const SizedBox(width: K.s12),
              Text(
                lcStatusName(t, s),
                style: TextStyle(color: p.ink, fontWeight: s == track.status ? FontWeight.w800 : FontWeight.w500),
              ),
            ],
          ),
        ),
    ],
  );
  if (picked == null || !context.mounted) return;
  final ok = await lcRun(context, () => lc.saveTrack(track.copyWith(status: picked)));
  if (ok && context.mounted) {
    lcSay(context, t('{name} moved to {group}', {'name': track.name, 'group': lcStatusName(t, picked)}));
  }
}

/// Page confidence: 1 weak, 2 so-so, 3 confident.
String lcConfidenceName(LcText t, int level) => switch (level) {
  1 => t('Weak'),
  2 => t('So-so'),
  3 => t('Confident'),
  _ => t('Not rated'),
};

Color lcConfidenceColor(Palette p, int level) => switch (level) {
  1 => p.error[1],
  2 => p.warning[1],
  3 => p.success[1],
  _ => p.mute,
};

IconData lcConfidenceIcon(int level) => switch (level) {
  1 => Icons.sentiment_dissatisfied_outlined,
  2 => Icons.sentiment_neutral_outlined,
  3 => Icons.sentiment_satisfied_alt_outlined,
  _ => Icons.radio_button_unchecked_rounded,
};

/// Tags to suggest for a space: those on spaces first, then the app's.
List<String> lcTagSuggestions(BuildContext context) {
  final w = context.read<WorkspaceController>();
  return lcCleanTags([...w.lcSpaceTags, ...w.tags]);
}

/// Edits one space's tags; each change saves at once.
Future<void> lcEditSpaceTags(BuildContext context, LcTrack track) => lcSheet<void>(context, (_) => _SpaceTags(id: track.id));

class _SpaceTags extends StatelessWidget {
  const _SpaceTags({required this.id});
  final String id;
  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final track = context.watch<WorkspaceController>().lcTrack(id);
    if (track == null) return const SizedBox.shrink();
    return LcSheetFrame(
      title: t('Tags of {n}', {'n': track.name}),
      icon: LcIcons.tag,
      enterSaves: false,
      children: [
        LcTagEditor(
          tags: track.tags,
          suggestions: lcTagSuggestions(context),
          openHint: t('Spaces tagged {t}'),
          onOpen: (_) {},
          onChanged: (v) => lcRun(context, () => context.read<LcController>().saveTrack(track.copyWith(tags: lcCleanTags(v)))),
        ),
        const SizedBox(height: K.s12),
        Text(t('Tags group spaces in the sidebar, below the status groups.'), style: TextStyle(color: context.palette.mute, fontSize: 12.5)),
      ],
    );
  }
}

/// Picks which spaces carry [tag]; null [tag] asks for a new tag's name first.
Future<void> lcChooseTagSpaces(BuildContext context, {String? tag}) => lcSheet<void>(context, (_) => _TagSpaces(tag: tag));

class _TagSpaces extends StatefulWidget {
  const _TagSpaces({this.tag});
  final String? tag;
  @override
  State<_TagSpaces> createState() => _TagSpacesState();
}

class _TagSpacesState extends State<_TagSpaces> {
  late final _name = TextEditingController(text: widget.tag ?? '');
  late final Set<String> _on = {
    for (final t in context.read<WorkspaceController>().lcTracks)
      if (widget.tag != null && t.hasTag(widget.tag!)) t.id,
  };
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final t = LcText.read(context);
    final name = lcCleanTags([_name.text]).firstOrNull;
    if (name == null) {
      lcSay(context, t('Give the tag a name.'), error: true);
      return;
    }
    final lc = context.read<LcController>();
    setState(() => _busy = true);
    final ok = await lcRun(context, () async {
      if (widget.tag != null && widget.tag != name) await lc.renameSpaceTag(widget.tag!, name);
      await lc.setTagSpaces(name, _on);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final tracks = [...context.watch<WorkspaceController>().lcTracks]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return LcSheetFrame(
      title: widget.tag == null ? t('New tag') : '#${widget.tag}',
      icon: LcIcons.tag,
      action: PrimaryButton(icon: Icons.check_rounded, tooltip: t('Save'), label: t('Save'), busy: _busy, onTap: _save),
      children: [
        TextField(
          controller: _name,
          autofocus: widget.tag == null,
          decoration: lcInput(t('Tag'), icon: LcIcons.tag, hint: t('e.g. Work, Languages, Exams')),
        ),
        const SizedBox(height: K.s14),
        SectionLabel(t('Spaces with this tag')),
        if (tracks.isEmpty) Text(t('No spaces yet.'), style: TextStyle(color: p.mute)),
        for (final tr in tracks)
          CheckboxListTile(
            key: ValueKey('tag-space-${tr.id}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _on.contains(tr.id),
            onChanged: (v) => setState(() => v == true ? _on.add(tr.id) : _on.remove(tr.id)),
            title: Row(
              children: [
                LcSpaceMark(track: tr),
                const SizedBox(width: K.s6),
                Expanded(child: Text(tr.name, overflow: TextOverflow.ellipsis)),
              ],
            ),
          ),
      ],
    );
  }
}
