import 'dart:async';

import 'lc_find.dart';
import 'lc_keys.dart';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/settings.dart';
import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_ai_mate.dart' show LcMateChatsView;
import 'lc_companion.dart';
import 'lc_companion_jobs.dart';
import 'lc_controller.dart';
import 'lc_features.dart';
import 'lc_fullscreen.dart';
import 'lc_plugins_view.dart';
import 'lc_sidebar.dart';
import 'lc_graph.dart';
import 'lc_io.dart';
import 'lc_canvas.dart';
import 'lc_library_table.dart';
import 'lc_menus.dart';
import 'lc_models.dart';
import 'lc_package.dart';
import 'lc_page_view.dart';
import 'lc_pdf_view.dart';
import 'lc_review.dart';
import 'lc_sheets.dart';
import 'lc_space_icon.dart';
import 'lc_store.dart';
import 'lc_text.dart';
import 'lc_theme.dart';
import 'lc_track_view.dart';

/// Where the LearnCraft screen is.
@immutable
class LcLoc {
  const LcLoc(this.kind, [this.id]);
  final String kind;
  final String? id;
  @override
  bool operator ==(Object other) => other is LcLoc && other.kind == kind && other.id == id;
  @override
  int get hashCode => Object.hash(kind, id);
}

/// LearnCraft. Everything is created here and disposed when the screen
/// closes, so the service costs nothing while it isn't open. Any failure
/// inside is caught and shown here; it never reaches the rest of the app.
class LcScreen extends StatefulWidget {
  const LcScreen({super.key});

  /// Leaves this vault for the vault chooser (set by the app).
  static VoidCallback? onSwitchVault;
  @override
  State<LcScreen> createState() => _LcScreenState();
}

class _LcScreenState extends State<LcScreen> {
  LcController? _lc;
  Object? _error;

  @override
  void initState() {
    super.initState();
    try {
      final w = context.read<WorkspaceController>();
      _lc = LcController(w);
      unawaited(_open());
    } catch (e) {
      _error = e;
    }
  }

  Future<void> _open() async {
    final lc = _lc!;
    await lc.open();
    try {
      await lc.syncReviewReminder();
    } catch (_) {}
    if (lc.local != null && lcDesktop) unawaited(lcAutoBackup(lc).catchError((_) {}));
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _lc?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lc = _lc;
    if (lc == null || _error != null) {
      return _Failure(error: _error);
    }
    return ChangeNotifierProvider<LcController>.value(value: lc, child: const _LcShell());
  }
}

class _Failure extends StatelessWidget {
  const _Failure({this.error});
  final Object? error;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return PageFrame(
      child: ListView(
        children: [
          Row(
            children: [RoundIcon(icon: LcIcons.folder, tooltip: 'Switch vault', onTap: () => LcScreen.onSwitchVault?.call())],
          ),
          const SizedBox(height: K.s40),
          EmptyState(icon: LcIcons.error, label: 'LearnCraft could not open this vault.'),
          if (error != null)
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: TextStyle(color: p.mute, fontSize: 12),
            ),
        ],
      ),
    );
  }
}

class _LcShell extends StatefulWidget {
  const _LcShell();
  @override
  State<_LcShell> createState() => _LcShellState();
}

class _LcShellState extends State<_LcShell> {
  final List<LcLoc> _back = [];
  final List<LcLoc> _forward = [];
  LcLoc _loc = const LcLoc('home');
  final _scroll = ScrollController();
  final _focus = FocusNode(debugLabel: 'learncraft');
  int _inbox = 0;

  /// Focus mode: only the page, full screen.
  bool _focusMode = false;

  /// Page text size (1 = normal), saved per device.
  double _fontScale = 1;

  void _keysChanged() {
    if (mounted) setState(() {});
  }

  /// Screen-wide shortcuts (Settings → Keyboard shortcuts): they work on
  /// every LearnCraft page wherever the keyboard focus is, and only while
  /// LearnCraft is the screen you see.
  Map<String, VoidCallback> get _screenActions {
    final lc = context.read<LcController>();
    return {
      'search': _quickSwitch,
      'back': () => _goBack(),
      'forward': _goForward,
      'newpage': () {
        if (lc.authoring && lc.local != null) unawaited(_newPage());
      },
      'focus': () {
        if (_loc.kind == 'page' || _focusMode) _toggleFocus();
      },
      'bigger': () => _font(.1),
      'smaller': () => _font(-.1),
      'textsize': () => _font(0),
      'keys': () => lcShowKeys(context),
      'apphome': () {
        if (_focusMode) _toggleFocus(false);
        LcScreen.onSwitchVault?.call();
      },
    };
  }

  bool get _onScreen {
    if (!mounted) return false;
    // Not under a pop-up, and LearnCraft is the place you are.
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    return true;
  }

  bool _screenKeys(KeyEvent e) {
    if (e is! KeyDownEvent || !_onScreen) return false;
    final actions = _screenActions;
    final id = LcKeys.current.match(actions.keys, e);
    if (id == null) return false;
    actions[id]!();
    return true;
  }

  @override
  void initState() {
    super.initState();
    LcKeys.load(context.read<WorkspaceController>().preferences);
    LcKeys.changed.addListener(_keysChanged);
    HardwareKeyboard.instance.addHandler(_screenKeys);
    final last = context.read<WorkspaceController>().preferences.getString('lc.last');
    if (last != null && last.contains(':')) {
      final i = last.indexOf(':');
      _loc = LcLoc(last.substring(0, i), last.substring(i + 1).isEmpty ? null : last.substring(i + 1));
      if (_loc.kind == 'inbox') _loc = const LcLoc('companion');
      // A search asked from Home opens once; next time LearnCraft opens home.
      final asked = _loc.kind == 'search' && _loc.id != null;
      if (asked) unawaited(context.read<WorkspaceController>().preferences.setString('lc.last', 'home:'));
      if (!asked && !_exists(_loc)) _loc = const LcLoc('home');
    }
    _fontScale = context.read<WorkspaceController>().preferences.getDouble('lc.font') ?? 1;
    unawaited(_checkInbox());
  }

  @override
  void dispose() {
    LcKeys.changed.removeListener(_keysChanged);
    HardwareKeyboard.instance.removeHandler(_screenKeys);
    if (_focusMode) {
      LcFullscreen.set(false);
    }
    HardwareKeyboard.instance.removeHandler(_focusKeys);
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _toggleFocus([bool? on]) {
    final next = on ?? !_focusMode;
    if (next == _focusMode) return;
    setState(() => _focusMode = next);
    LcFullscreen.set(next);
    if (next) {
      HardwareKeyboard.instance.addHandler(_focusKeys);
    } else {
      HardwareKeyboard.instance.removeHandler(_focusKeys);
    }
  }

  /// Esc and F11 leave focus mode wherever keyboard focus is.
  bool _focusKeys(KeyEvent e) {
    if (e is! KeyDownEvent || !_focusMode) return false;
    if (e.logicalKey == LogicalKeyboardKey.escape || e.logicalKey == LogicalKeyboardKey.f11) {
      _toggleFocus(false);
      return true;
    }
    return false;
  }

  void _font(double delta) {
    final next = delta == 0 ? 1.0 : (_fontScale + delta).clamp(.8, 1.8);
    setState(() => _fontScale = (next * 10).round() / 10);
    unawaited(context.read<WorkspaceController>().preferences.setDouble('lc.font', _fontScale));
  }

  Future<void> _setLang(LcPage page, String lang) async {
    if (page.lang == lang) return;
    final lc = context.read<LcController>();
    await lcRun(context, () => lc.savePageMeta(page.copyWith(lang: lang)));
  }

  Future<void> _editTrack(LcTrack track) async {
    await lcEditTrack(context, track: track);
  }

  bool _exists(LcLoc l) {
    final w = context.read<WorkspaceController>();
    return switch (l.kind) {
      'track' => w.lcTrack(l.id) != null,
      'page' => w.lcPage(l.id) != null,
      'pdf' => w.lcSource(l.id) != null,
      'tag' || 'search' => false,
      'review' => LcFeatures.cards,
      'schedule' => LcFeatures.schedule,
      _ => true,
    };
  }

  Future<void> _checkInbox() async {
    final lc = context.read<LcController>();
    if (!lc.ready) await Future<void>.delayed(const Duration(milliseconds: 400));
    final path = lc.local?.inboxPath;
    if (path == null) return;
    try {
      final items = await LcIo.inbox(path);
      if (mounted) setState(() => _inbox = items.length);
    } catch (_) {}
  }

  void _go(LcLoc next, {bool replace = false}) {
    if (next == _loc) return;
    if (_loc.kind == 'search' && next.kind == 'page' && (_loc.id ?? '').isNotEmpty && _loc.id != 'ai:') {
      lcFindNext(_loc.id!);
    } else if (_findPending != null && next.kind == 'page') {
      lcFindNext(_findPending!);
    } else {
      lcFindClear();
    }
    _findPending = null;
    setState(() {
      if (!replace) _back.add(_loc);
      if (_back.length > 60) _back.removeAt(0);
      _forward.clear();
      _loc = next;
    });
    _remember();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  void _remember() {
    final l = _loc;
    if (l.kind == 'search' || l.kind == 'tag') return;
    unawaited(context.read<WorkspaceController>().preferences.setString('lc.last', '${l.kind}:${l.id ?? ''}'));
  }

  bool _goBack() {
    while (_back.isNotEmpty) {
      final prev = _back.removeLast();
      if (_exists(prev) || prev.kind == 'search' || prev.kind == 'tag') {
        setState(() {
          _forward.add(_loc);
          _loc = prev;
        });
        _remember();
        return true;
      }
    }
    if (_loc.kind != 'home') {
      setState(() => _loc = const LcLoc('home'));
      return true;
    }
    return false;
  }

  void _goForward() {
    if (_forward.isEmpty) return;
    setState(() {
      _back.add(_loc);
      _loc = _forward.removeLast();
    });
    _remember();
  }

  void _openPage(String id) => _go(LcLoc('page', id));
  void _openTrack(String id) => _go(LcLoc('track', id));

  /// The space you were last in (its theme carries to Settings and co).
  String? _lastSpace;

  String? _trackOf(LcLoc l) {
    final w = context.read<WorkspaceController>();
    return switch (l.kind) {
      'track' || 'review' || 'graph' || 'chats' => l.id,
      'page' => w.lcPage(l.id)?.track,
      'pdf' => w.lcSource(l.id)?.track,
      _ => null,
    };
  }

  Future<void> _newPage() async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    final title = await lcPrompt(context, title: t('New page'), label: t('Page title'), icon: LcIcons.edit);
    if (title == null || !mounted) return;
    final track = _trackOf(_loc);
    final ar = context.read<AppSettings>().language == 'ar';
    LcPage? page;
    final ok = await lcRun(context, () async {
      page = await lc.createPage(title: title, track: track, lang: lc.workspace.lcTrack(track)?.lang ?? (ar ? 'ar' : 'en'));
    });
    if (ok && page != null) _openPage(page!.id);
  }

  Future<void> _newTrack() async {
    final track = await lcEditTrack(context);
    if (track != null && mounted) _openTrack(track.id);
  }

  Future<void> _quickSwitch() async {
    final id = await showDialog<LcLoc>(
      context: context,
      builder: (_) => MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: context.read<WorkspaceController>()),
          ChangeNotifierProvider.value(value: context.read<AppSettings>()),
          ChangeNotifierProvider.value(value: context.read<LcController>()),
        ],
        child: const _QuickSwitcher(),
      ),
    );
    if (id != null && mounted) {
      _findPending = _QuickSwitcherState.lastQuery;
      _go(id);
    }
  }

  /// Words to mark on the page the quick switcher opens.
  String? _findPending;

  Future<void> _pickTheme() async {
    final lc = context.read<LcController>();
    final w = lc.workspace;
    final t = LcText.read(context);
    await lcSheet<void>(context, (context) {
      return LcSheetFrame(
        title: t('LearnCraft theme'),
        icon: Icons.palette_outlined,
        children: [
          Text(t('The look of the whole app. Also in Settings.'), style: TextStyle(color: context.palette.mute, fontSize: 13)),
          const SizedBox(height: K.s14),
          LcThemePicker(
            value: w.lcSettings.theme,
            onPick: (id) async {
              Navigator.pop(context);
              await w.lcSaveSettings(w.lcSettings.copyWith(theme: id));
            },
          ),
        ],
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final lc = context.watch<LcController>();
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    if (!lc.ready) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 2));
    }
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 1100 && lc.authoring;
    lcSetCustomThemes(w.lcSettings.themes);
    final serviceTheme = w.lcSettings.theme;
    final here = _trackOf(_loc);
    if (here != null && here != _lastSpace && w.lcTrack(here) != null) {
      _lastSpace = here;
      unawaited(w.preferences.setString('lc.lastSpace', here));
    }
    // One theme for the whole app (Settings).
    final contentTheme = serviceTheme;

    final view = _view(context, wide && !_focusMode);
    // A wide page scrolls its text and its side panel separately.
    final page = _loc.kind == 'page' ? w.lcPage(_loc.id) : null;
    final canvas = page?.isCanvas == true;
    // A canvas always fills the window (it pans inside).
    final bounded = _loc.kind == 'pdf' || canvas || (_loc.kind == 'page' && wide && !_focusMode);
    final authoring = lc.authoring && lc.local != null;
    final top = _TopBar(
      loc: _loc,
      onBack: _goBack,
      onHome: () => _go(const LcLoc('home')),
      onSearch: _quickSwitch,
      onNewPage: authoring ? _newPage : null,
      onTheme: _pickTheme,
      showNav: !wide,
      onNav: (l) => _go(l),
      companion: _inbox,
      page: authoring ? page : null,
      onLang: page == null || canvas ? null : (lang) => _setLang(page, lang),
      fontScale: _fontScale,
      onFont: _loc.kind == 'page' && !canvas ? _font : null,
      onFocus: _loc.kind == 'page' ? () => _toggleFocus(true) : null,
    );
    // Text size applies to the page (text, code, equations, plugins).
    final scaled = _loc.kind == 'page' && !canvas && _fontScale != 1
        ? Builder(
            builder: (context) {
              final mq = MediaQuery.of(context);
              return MediaQuery(
                data: mq.copyWith(textScaler: TextScaler.linear(mq.textScaler.scale(1) * _fontScale)),
                child: view,
              );
            },
          )
        : view;
    final content = LcThemed(
      theme: contentTheme,
      child: Builder(
        builder: (context) {
          final side = wide && !_focusMode ? K.s32 : 0.0;
          final pad = EdgeInsets.fromLTRB(side, 0, side, navClearance(context) + K.s22);
          if (bounded) {
            // A wide page fills down to the window's edge (its parts scroll inside).
            final below = _loc.kind == 'page' && (context.sideNav || context.edgeNav) ? K.s14 : navClearance(context);
            return Padding(padding: EdgeInsets.fromLTRB(side, K.s12, side, below), child: scaled);
          }
          if (_focusMode) {
            return ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(K.s22, K.s40, K.s22, K.s40 * 2),
              children: [
                Center(
                  child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 820), child: scaled),
                ),
              ],
            );
          }
          return ListView(
            controller: _scroll,
            padding: pad.copyWith(top: K.s12),
            children: [scaled],
          );
        },
      ),
    );

    final Widget body;
    if (_focusMode) {
      body = Stack(
        children: [
          Positioned.fill(child: content),
          PositionedDirectional(
            top: K.s12,
            end: K.s14,
            child: _FocusBar(fontScale: _fontScale, onFont: _font, onExit: () => _toggleFocus(false)),
          ),
        ],
      );
    } else if (wide) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LcSidebar(
            kind: _loc.kind,
            id: _loc.id,
            currentTrack: _trackOf(_loc),
            companion: _inbox,
            onGo: (kind, [id]) => _go(LcLoc(kind, id)),
            onNewTrack: _newTrack,
            onNewPage: authoring ? _newPage : null,
            onSearch: _quickSwitch,
            onEditTrack: _editTrack,
          ),
          if (!LcSidePrefs(context.read<WorkspaceController>()).rail)
            LcResizeEdge(
              tooltip: t('Drag to resize · double-click to reset'),
              onDrag: (dx) {
                final prefs = LcSidePrefs(context.read<WorkspaceController>());
                prefs.width = prefs.width + dx;
                lcSideChanged.value++;
              },
              onReset: () {
                LcSidePrefs(context.read<WorkspaceController>()).width = LcSidebar.wide;
                lcSideChanged.value++;
              },
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(padding: const EdgeInsets.fromLTRB(K.s32, K.s12, K.s32, 0), child: top),
                Expanded(child: content),
              ],
            ),
          ),
        ],
      );
    } else {
      body = PageFrame(
        maxWidth: 900,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            Expanded(child: content),
          ],
        ),
      );
    }

    return PopScope(
      canPop: _loc.kind == 'home' && _back.isEmpty && !_focusMode,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_focusMode) {
          _toggleFocus(false);
        } else {
          _goBack();
        }
      },
      // The whole screen (sidebars, top bar, page) wears the theme of the
      // space you are in, or LearnCraft's own outside any space.
      child: LcThemed(
        theme: contentTheme,
        child: Directionality(
          textDirection: t.direction,
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () => _toggleFocus(false),
              // The rest (search, back, Home…): see _screenKeys.
            },
            child: Focus(autofocus: true, focusNode: _focus, child: body),
          ),
        ),
      ),
    );
  }

  Widget _view(BuildContext context, bool wide) {
    final l = _loc;
    switch (l.kind) {
      case 'track':
        return LcTrackView(
          key: ValueKey('track:${l.id}'),
          trackId: l.id!,
          onOpenPage: _openPage,
          onOpenSource: (id) => _go(LcLoc('pdf', id)),
          onReview: (tr) => _go(LcLoc('review', tr)),
          onDeleted: () => _go(const LcLoc('home'), replace: true),
          onGraph: () => _go(LcLoc('graph', l.id)),
          onChats: () => _go(LcLoc('chats', l.id)),
        );
      case 'page' when context.read<WorkspaceController>().lcPage(l.id)?.isCanvas == true:
        return LcCanvasView(key: ValueKey('canvas:${l.id}'), pageId: l.id!, onOpenPage: _openPage);
      case 'page':
        return LcPageView(
          key: ValueKey('page:${l.id}'),
          pageId: l.id!,
          wide: wide,
          focus: _focusMode,
          onOpenPage: _openPage,
          onOpenTrack: _openTrack,
          onTag: (tag) => _go(LcLoc('tag', tag)),
          onDeleted: () => _goBack(),
          onImport: () => _go(const LcLoc('settings')),
        );
      case 'pdf':
        final src = context.read<WorkspaceController>().lcSource(l.id);
        if (src == null) return const SizedBox.shrink();
        return LcPdfView(key: ValueKey('pdf:${l.id}'), source: src, onQuote: (a) => _quote(src, a));
      case 'review' when LcFeatures.cards:
        return LcReviewView(key: ValueKey('review:${l.id}'), track: l.id, onOpenPage: _openPage, onOpenModule: (m) => _openTrack(m.track));
      case 'chats':
        return LcMateChatsView(key: ValueKey('chats:${l.id}'), track: l.id!, onOpenPage: _openPage);
      case 'graph':
        return LcGraphView(key: ValueKey('graph:${l.id}'), track: l.id, onOpen: _openPage);
      case 'stats':
        return LcStatsView(onOpenPage: _openPage, onOpenTrack: _openTrack);
      case 'plugins':
        return LcPluginsView(onOpenTrack: _openTrack);
      case 'questions':
        return LcQuestionList(edit: context.read<LcController>().authoring, onOpenPage: _openPage, showResolved: true);
      case 'inbox':
      case 'companion':
        return _InboxView(
          onDone: (track) {
            unawaited(_checkInbox());
            if (track != null) _openTrack(track);
          },
        );
      case 'settings':
        return _SettingsView(
          onImported: (track) {
            if (track != null) _openTrack(track);
          },
        );
      case 'search':
      case 'tag':
        return _SearchView(key: ValueKey('${l.kind}:${l.id}'), query: l.kind == 'tag' ? '#${l.id}' : l.id ?? '', tag: l.kind == 'tag' ? l.id : null, onGo: _go);
      default:
        return _HomeView(onGo: _go, onNewTrack: _newTrack, onSearch: _quickSwitch, inbox: _inbox);
    }
  }

  /// A PDF highlight quoted into the notebook's "Reading notes" page.
  Future<void> _quote(LcSource src, LcAnnotation a) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    LcPage? page;
    final ok = await lcRun(context, () async {
      final title = t('{s} · notes', {'s': src.title});
      page = lc.workspace.lcPageByTitle(title) ?? await lc.createPage(title: title, track: src.track);
      final doc = await lc.doc(page!.id);
      final blocks = [
        ...doc.blocks.where((b) => b.text.isNotEmpty || b.file != null || b.fields.isNotEmpty),
        LcBlock.create(type: LcBlockType.quote, text: a.text).copyWith(caption: '${src.title}, p. ${a.page}'),
        if (a.note.isNotEmpty) LcBlock.create(text: a.note, indent: 1),
      ];
      lc.updateDoc(doc.copyWith(blocks: blocks), immediate: true);
      await lc.flush(page!.id);
    });
    if (ok && page != null && mounted) {
      lcSay(context, t('Quoted to {p}', {'p': page!.title}));
    }
  }
}

// ---------------------------------------------------------------------------
// Chrome
// ---------------------------------------------------------------------------

class _TopBar extends StatelessWidget {
  const _TopBar({
    required this.loc,
    required this.onBack,
    required this.onHome,
    required this.onSearch,
    required this.onNewPage,
    required this.onTheme,
    required this.showNav,
    required this.onNav,
    required this.companion,
    required this.fontScale,
    this.page,
    this.onLang,
    this.onFont,
    this.onFocus,
  });
  final LcLoc loc;
  final bool showNav;
  final bool Function() onBack;
  final VoidCallback onHome, onSearch, onTheme;
  final VoidCallback? onNewPage, onFocus;
  final ValueChanged<LcLoc> onNav;
  final int companion;

  /// The open page (authoring only): its AR/EN switch sits by the theme.
  final LcPage? page;
  final ValueChanged<String>? onLang;
  final double fontScale;
  final ValueChanged<double>? onFont;

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final lc = context.watch<LcController>();
    final w = context.watch<WorkspaceController>();
    final track = switch (loc.kind) {
      'track' => w.lcTrack(loc.id),
      'page' => w.lcTrack(w.lcPage(loc.id)?.track),
      _ => null,
    };
    final dests = showNav ? lcDestinations(context, companion: companion) : const <LcDestination>[];
    // Phones: drop the logo and focus mode so the page tools fit.
    final narrow = MediaQuery.sizeOf(context).width < 560;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            RoundIcon(
              icon: loc.kind == 'home' ? LcIcons.folder : (t.ar ? LcIcons.forward : LcIcons.back),
              tooltip: loc.kind == 'home' ? t('Switch vault') : t('Back (Alt+←)'),
              onTap: () {
                if (loc.kind == 'home') {
                  LcScreen.onSwitchVault?.call();
                } else {
                  onBack();
                }
              },
            ),
            const SizedBox(width: K.s12),
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  onTap: onHome,
                  borderRadius: BorderRadius.circular(12),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!narrow) ...[
                        if (track == null)
                          ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.asset('assets/brand/logo_256.png', width: 30, height: 30))
                        else
                          LcSpaceBadge(track: track, size: 32),
                        const SizedBox(width: K.s12),
                      ],
                      Flexible(
                        child: Text(
                          track == null ? 'LearnCraft' : track.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: p.ink),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            RoundIcon(icon: LcIcons.search, tooltip: t('Find (Ctrl+K)'), onTap: onSearch),
            if (onFont != null && !narrow) ...[const SizedBox(width: K.s6), _FontControl(scale: fontScale, onChange: onFont!)],
            if (page != null && onLang != null && MediaQuery.sizeOf(context).width >= 400) ...[const SizedBox(width: K.s6), _LangSwitch(lang: page!.lang, onPick: onLang!)],
            const SizedBox(width: K.s6),
            RoundIcon(icon: Icons.palette_outlined, tooltip: t('Theme'), onTap: onTheme),
            if (onFocus != null && !narrow) ...[const SizedBox(width: K.s6), RoundIcon(icon: Icons.fullscreen_rounded, tooltip: t('Focus mode (F11)'), onTap: onFocus!)],
            if (onNewPage != null && showNav) ...[const SizedBox(width: K.s6), RoundIcon(icon: LcIcons.edit, tooltip: t('New page (Ctrl+N)'), onTap: onNewPage!)],
          ],
        ),
        if (showNav) ...[
          const SizedBox(height: K.s12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final d in dests)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: K.s6),
                    child: SoftPill(
                      label: d.badge > 0 ? '${d.label} · ${d.badge}' : d.label,
                      tooltip: d.label,
                      icon: d.icon,
                      selected: loc.kind == d.kind || (d.kind == 'companion' && loc.kind == 'inbox'),
                      gradient: p.gradients[1],
                      onTap: () => onNav(LcLoc(d.kind)),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (lc.error != null) ...[
          const SizedBox(height: K.s12),
          Soft(
            color: p.field,
            child: Text(lc.error!, style: TextStyle(color: p.error[1])),
          ),
        ],
      ],
    );
  }
}

/// AR | EN: how the open page renders (right-to-left or left-to-right).
class _LangSwitch extends StatelessWidget {
  const _LangSwitch({required this.lang, required this.onPick});
  final String lang;
  final ValueChanged<String> onPick;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    Widget seg(String value, String label, String tip) {
      final on = lang == value;
      return Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => onPick(value),
          child: AnimatedContainer(
            duration: K.press,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(gradient: on ? K.grad(p.gradients[1]) : null, borderRadius: BorderRadius.circular(18)),
            child: Text(
              label,
              style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12.5, color: on ? Palette.on(p.gradients[1][1]) : p.mute),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(21), boxShadow: K.shadow(p)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [seg('en', 'EN', t('English page (left to right)')), seg('ar', 'AR', t('Arabic page (right to left)'))]),
    );
  }
}

/// A− 100% A+ for the page's text size.
class _FontControl extends StatelessWidget {
  const _FontControl({required this.scale, required this.onChange});
  final double scale;
  final ValueChanged<double> onChange;
  static const dark = false;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final ink = dark ? Colors.white : p.ink;
    Widget btn(String label, double size, String tip, double delta) => Tooltip(
      message: tip,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => onChange(delta),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Text(
            label,
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: size, color: ink),
          ),
        ),
      ),
    );
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: dark ? Colors.black.withAlpha(110) : p.surface, borderRadius: BorderRadius.circular(21), boxShadow: dark ? null : K.shadow(p)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn('A', 12, t('Smaller text (Ctrl+−)'), -.1),
          Tooltip(
            message: t('Reset text size (Ctrl+0)'),
            child: InkWell(
              onTap: () => onChange(0),
              child: Text(
                '${(scale * 100).round()}%',
                style: TextStyle(fontSize: 11.5, color: dark ? Colors.white70 : p.mute, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          btn('A', 17, t('Larger text (Ctrl+=)'), .1),
        ],
      ),
    );
  }
}

/// Floating controls in focus mode.
class _FocusBar extends StatelessWidget {
  const _FocusBar({required this.fontScale, required this.onFont, required this.onExit});
  final double fontScale;
  final ValueChanged<double> onFont;
  final VoidCallback onExit;
  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _FontControl(scale: fontScale, onChange: onFont),
        const SizedBox(width: K.s6),
        Tooltip(
          message: t('Leave focus mode (Esc)'),
          child: Material(
            color: p.surface,
            shape: const StadiumBorder(),
            elevation: 2,
            child: InkWell(
              customBorder: const StadiumBorder(),
              onTap: onExit,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 8),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.fullscreen_exit_rounded, size: 18, color: p.ink),
                    const SizedBox(width: 6),
                    Text(
                      t('Exit focus'),
                      style: TextStyle(fontWeight: FontWeight.w700, color: p.ink, fontSize: 13),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Library home
// ---------------------------------------------------------------------------

class _HomeView extends StatelessWidget {
  const _HomeView({required this.onGo, required this.onNewTrack, required this.onSearch, required this.inbox});
  final ValueChanged<LcLoc> onGo;
  final VoidCallback onNewTrack, onSearch;
  final int inbox;

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.watch<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final edit = lc.authoring && lc.local != null;
    final due = lc.dueCount();
    final tracks = w.lcTracks;
    final recent = [...w.lcPages]..sort((a, b) => (b.updated ?? DateTime(0)).compareTo(a.updated ?? DateTime(0)));
    final visibleRecent = recent.take(8).toList();
    final revisit = w.lcModules.where((m) => m.needsRevisit).toList();
    final aiPages = w.lcPages.where((x) => x.ai).length;
    final streak = lc.streak();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (LcFeatures.cards)
          Soft(
            gradient: p.gradients[1],
            onTap: () => onGo(const LcLoc('review')),
            label: t('Review'),
            child: Row(
              children: [
                Icon(Icons.style_rounded, color: Palette.on(p.gradients[1][1]), size: 34),
                const SizedBox(width: K.s14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        due == 0 ? t('All caught up') : t('{n} cards to review', {'n': due}),
                        style: TextStyle(color: Palette.on(p.gradients[1][1]), fontSize: 22, fontWeight: FontWeight.w800),
                      ),
                      Text(
                        [
                          t('{n} cards in total', {'n': w.lcCards.length}),
                          if (streak > 0) t('{n}-day streak', {'n': streak}),
                        ].join(' · '),
                        style: TextStyle(color: Palette.on(p.gradients[1][1]), fontSize: 13.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                if (due > 0) Icon(t.ar ? LcIcons.back : LcIcons.forward, color: Palette.on(p.gradients[1][1])),
              ],
            ),
          )
        else
          _Overview(onGo: onGo),
        const SizedBox(height: K.s14),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            if (edit) ...[SoftPill(label: t('New space'), tooltip: t('New space'), icon: LcIcons.add, gradient: p.gradients[1], selected: true, onTap: onNewTrack)],
            if (inbox > 0)
              SoftPill(
                label: t('AI Companion · {n} ready', {'n': inbox}),
                tooltip: t('Packages waiting for you'),
                icon: Icons.auto_awesome_outlined,
                gradient: p.gradients[2],
                selected: true,
                onTap: () => onGo(const LcLoc('companion')),
              ),
            if (aiPages > 0 && edit)
              SoftPill(
                label: t('{n} AI pages to check', {'n': aiPages}),
                tooltip: t('Pages made with AI you haven\'t approved'),
                icon: Icons.auto_awesome_outlined,
                onTap: () => onGo(const LcLoc('search', 'ai:')),
              ),
          ],
        ),
        if (!lc.authoring) ...[
          const SizedBox(height: K.s14),
          Soft(
            color: p.field,
            child: Row(
              children: [
                Icon(LcIcons.lock, color: p.mute),
                const SizedBox(width: K.s12),
                Expanded(
                  child: Text(t('This vault is open read-only.'), style: TextStyle(color: p.ink, fontSize: 13.5)),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: K.s32),
        StatefulBuilder(
          builder: (context, setView) {
            final table = w.preferences.getString('lc.home.view') == 'table';
            void view(String v) {
              w.preferences.setString('lc.home.view', v);
              setView(() {});
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(child: SectionLabel(table ? t('Everything · {n}', {'n': tracks.length + w.lcPages.length}) : t('Spaces · {n}', {'n': tracks.length}))),
                    SegmentedButton<String>(
                      key: const ValueKey('home-view'),
                      showSelectedIcon: false,
                      style: const ButtonStyle(visualDensity: VisualDensity.compact),
                      segments: [
                        ButtonSegment(value: 'cards', icon: const Icon(Icons.grid_view_rounded, size: 16), tooltip: t('Cards')),
                        ButtonSegment(value: 'table', icon: const Icon(Icons.table_rows_outlined, size: 16), tooltip: t('Table')),
                      ],
                      selected: {table ? 'table' : 'cards'},
                      onSelectionChanged: (v) => view(v.first),
                    ),
                  ],
                ),
                const SizedBox(height: K.s6),
                if (table)
                  LcLibraryTable(onOpenSpace: (id) => onGo(LcLoc('track', id)), onOpenPage: (id) => onGo(LcLoc('page', id)))
                else ...[
                  SectionLabel(t('Spaces · {n}', {'n': tracks.length})),
                  if (tracks.isEmpty)
                    Soft(
                      color: p.field,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(t('Start a space for a course, certificate, learning path or a topic you\'re curious about.'), style: TextStyle(color: p.ink)),
                          const SizedBox(height: K.s6),
                          Text(t('Or open AI Companion and ask Claude Code to build a course for you.'), style: TextStyle(color: p.mute, fontSize: 13)),
                        ],
                      ),
                    ),
                  LayoutBuilder(
                    builder: (context, box) {
                      final cols = box.maxWidth >= 900 ? 3 : (box.maxWidth >= 560 ? 2 : 1);
                      final width = (box.maxWidth - (cols - 1) * K.s12) / cols;
                      return Wrap(
                        spacing: K.s12,
                        runSpacing: K.s12,
                        children: [
                          for (final tr in tracks.where((x) => x.status == LcTrackStatus.active || x.status == LcTrackStatus.planned))
                            SizedBox(
                              width: width,
                              child: _TrackCard(track: tr, onOpen: () => onGo(LcLoc('track', tr.id))),
                            ),
                        ],
                      );
                    },
                  ),
                  for (final (status, members) in lcStatusGroups.skip(1))
                    if (tracks.any((x) => members.contains(x.status)))
                      LcFold(
                        key: ValueKey('home-fold-${status.name}'),
                        id: 'home-${status.name}',
                        header: (open) => Padding(
                          padding: const EdgeInsets.only(top: K.s18, bottom: K.s6),
                          child: Row(
                            children: [
                              Icon(lcStatusIcon(status), size: 18, color: p.mute),
                              const SizedBox(width: K.s6),
                              Text(
                                '${lcStatusName(t, status)} · ${tracks.where((x) => members.contains(x.status)).length}',
                                style: TextStyle(color: p.mute, fontWeight: FontWeight.w800, fontSize: 14),
                              ),
                              Icon(open ? LcIcons.chevronUp : LcIcons.chevronDown, size: 20, color: p.mute),
                            ],
                          ),
                        ),
                        children: [
                          LayoutBuilder(
                            builder: (context, box) {
                              final cols = box.maxWidth >= 900 ? 3 : (box.maxWidth >= 560 ? 2 : 1);
                              final width = (box.maxWidth - (cols - 1) * K.s12) / cols;
                              return Wrap(
                                spacing: K.s12,
                                runSpacing: K.s12,
                                children: [
                                  for (final tr in tracks.where((x) => members.contains(x.status)))
                                    SizedBox(
                                      width: width,
                                      child: _TrackCard(track: tr, onOpen: () => onGo(LcLoc('track', tr.id))),
                                    ),
                                ],
                              );
                            },
                          ),
                        ],
                      ),
                ],
              ],
            );
          },
        ),
        if (revisit.isNotEmpty) ...[
          const SizedBox(height: K.s32),
          SectionLabel(t('Revisit · low confidence')),
          for (final m in revisit)
            Padding(
              padding: const EdgeInsets.only(bottom: K.s6),
              child: Soft(
                padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
                radius: K.rInput,
                label: m.name,
                onTap: () => onGo(LcLoc('track', m.track)),
                child: Row(
                  children: [
                    Icon(Icons.replay_rounded, color: p.warning[1], size: 20),
                    const SizedBox(width: K.s12),
                    Expanded(
                      child: Text(
                        m.name,
                        style: TextStyle(color: p.ink, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(t('Confidence {n}/5', {'n': m.confidence}), style: TextStyle(color: p.mute, fontSize: 12.5)),
                  ],
                ),
              ),
            ),
        ],
        if (w.lcPages.any((x) => x.confidence == 1 || x.confidence == 2)) ...[
          const SizedBox(height: K.s32),
          SectionLabel(t('Weak spots · revisit these')),
          for (final x in ([...w.lcPages.where((x) => x.confidence == 1 || x.confidence == 2)]..sort((a, b) => a.confidence.compareTo(b.confidence))).take(8))
            LcPageTile(page: x, subtitle: w.lcTrack(x.track)?.name, onOpen: () => onGo(LcLoc('page', x.id))),
        ],
        if (w.lcQuestions.any((q) => q.open)) ...[
          const SizedBox(height: K.s32),
          Row(
            children: [
              Expanded(child: SectionLabel(t('Open questions · {n}', {'n': w.lcQuestions.where((q) => q.open).length}))),
              TextButton(onPressed: () => onGo(const LcLoc('questions')), child: Text(t('See all'))),
            ],
          ),
          for (final q in w.lcQuestions.where((q) => q.open).take(5))
            Padding(
              padding: const EdgeInsets.only(bottom: K.s6),
              child: Soft(
                padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
                radius: K.rInput,
                label: q.text,
                onTap: () => onGo(q.page != null && w.lcPage(q.page) != null ? LcLoc('page', q.page) : const LcLoc('questions')),
                child: Row(
                  children: [
                    Icon(LcIcons.quiz, size: 19, color: p.warning[1]),
                    const SizedBox(width: K.s12),
                    Expanded(
                      child: Text(
                        q.text,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
                      ),
                    ),
                    // Where it was asked, at the far end of the row.
                    if (w.lcPage(q.page)?.title ?? w.lcTrack(q.track)?.name case final where?) ...[
                      const SizedBox(width: K.s12),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: Text(
                          where,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: TextStyle(color: p.mute, fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
        ],
        if (LcFeatures.schedule) ...[const SizedBox(height: K.s32), LcScheduleList(edit: edit, days: 7)],
        if (visibleRecent.isNotEmpty) ...[
          const SizedBox(height: K.s32),
          SectionLabel(edit ? t('Recent pages') : t('On your phone')),
          for (final x in visibleRecent) LcPageTile(page: x, subtitle: w.lcTrack(x.track)?.name, onOpen: () => onGo(LcLoc('page', x.id))),
        ],
      ],
    );
  }
}

/// The library's top card: what you are learning right now.
class _Overview extends StatelessWidget {
  const _Overview({required this.onGo});
  final ValueChanged<LcLoc> onGo;
  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final active = w.lcTracks.where((x) => x.status == LcTrackStatus.active || x.status == LcTrackStatus.planned).length;
    final confident = w.lcPages.where((x) => x.confidence == 3).length;
    final weak = w.lcPages.where((x) => x.confidence == 1).length;
    final open = w.lcQuestions.where((q) => q.open).length;
    Widget stat(String n, String label, {VoidCallback? onTap}) => Expanded(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                n,
                style: TextStyle(color: p.ink, fontSize: 22, fontWeight: FontWeight.w700),
              ),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.mute, fontSize: 12.5),
              ),
            ],
          ),
        ),
      ),
    );
    return Soft(
      padding: const EdgeInsets.symmetric(horizontal: K.s18, vertical: K.s14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t('Your learning'),
            style: TextStyle(color: p.mute, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: .3),
          ),
          const SizedBox(height: K.s12),
          Row(
            children: [
              stat('$active', t('active spaces')),
              stat('${w.lcPages.length}', t('pages')),
              stat('$confident', t('confident')),
              stat('$weak', t('weak'), onTap: weak == 0 ? null : () => onGo(const LcLoc('stats'))),
              stat('$open', t('open questions'), onTap: () => onGo(const LcLoc('questions'))),
            ],
          ),
        ],
      ),
    );
  }
}

class _TrackCard extends StatelessWidget {
  const _TrackCard({required this.track, required this.onOpen});
  final LcTrack track;
  final VoidCallback onOpen;
  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.read<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final modules = w.lcModulesOf(track.id);
    final done = modules.where((m) => m.done).length;
    final due = lc.dueCount(track: track.id);
    return ContextMenuRegion(
      onMenu: (at) => lcSpaceMenu(context, track, at, onOpen: onOpen),
      child: Soft(
        label: track.name,
        onTap: onOpen,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                LcSpaceBadge(track: track, size: 40),
                const Spacer(),
                if (due > 0 && LcFeatures.cards) ...[
                  const SizedBox(width: K.s6),
                  Text(
                    t('{n} due', {'n': due}),
                    style: TextStyle(color: p.gradients[1][1], fontWeight: FontWeight.w800, fontSize: 12.5),
                  ),
                ],
              ],
            ),
            const SizedBox(height: K.s12),
            Text(
              track.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w800, color: p.ink),
            ),
            Text(
              [lcTypeName(t, track.type), if (track.provider.isNotEmpty) track.provider].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.mute, fontSize: 12.5),
            ),
            const SizedBox(height: K.s12),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: LinearProgressIndicator(value: modules.isEmpty ? 0 : done / modules.length, minHeight: 5, color: p.gradients[track.tone][1], backgroundColor: p.field),
            ),
            const SizedBox(height: K.s6),
            Text(
              [
                t('{n} pages', {'n': w.lcPagesOf(track.id).length}),
                if (modules.isNotEmpty) t('{d}/{n} modules', {'d': done, 'n': modules.length}),
                if (track.target != null) t.date(track.target!),
              ].join(' · '),
              style: TextStyle(color: p.mute, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Search, quick switcher
// ---------------------------------------------------------------------------

class _SearchView extends StatefulWidget {
  const _SearchView({super.key, required this.query, this.tag, required this.onGo});
  final String query;
  final String? tag;
  final ValueChanged<LcLoc> onGo;
  @override
  State<_SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends State<_SearchView> {
  Future<List<(String, String)>>? _content;
  @override
  void initState() {
    super.initState();
    if (widget.tag == null && widget.query != 'ai:') {
      _content = context.read<LcController>().searchSnippets(widget.query, take: 60);
    }
  }

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    if (widget.query == 'ai:') {
      final pages = w.lcPages.where((x) => x.ai).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionLabel(t('Made with AI, not yet approved · {n}', {'n': pages.length})),
          Text(t('Read each one, fix what is wrong, then tap "Approve" on the page.'), style: TextStyle(color: p.mute, fontSize: 13)),
          const SizedBox(height: K.s12),
          for (final x in pages) LcPageTile(page: x, subtitle: w.lcTrack(x.track)?.name, onOpen: () => widget.onGo(LcLoc('page', x.id))),
        ],
      );
    }
    if (widget.tag != null) {
      final tag = normalizeTag(widget.tag!);
      final pages = w.lcPages.where((x) => x.tags.any((g) => normalizeTag(g) == tag)).toList();
      final cards = w.lcCards.where((c) => c.tags.any((g) => normalizeTag(g) == tag)).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '#${widget.tag}',
            style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.ink),
          ),
          const SizedBox(height: K.s18),
          SectionLabel(t('Pages · {n}', {'n': pages.length})),
          for (final x in pages) LcPageTile(page: x, subtitle: w.lcTrack(x.track)?.name, onOpen: () => widget.onGo(LcLoc('page', x.id))),
          if (cards.isNotEmpty && LcFeatures.cards) ...[
            const SizedBox(height: K.s22),
            SectionLabel(t('Cards · {n}', {'n': cards.length})),
            for (final c in cards) Text('• ${c.front}', style: TextStyle(color: p.ink)),
          ],
        ],
      );
    }
    final meta = lcSearchMeta(w, widget.query);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('Results for "{q}"', {'q': widget.query}),
          style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: p.ink),
        ),
        const SizedBox(height: K.s18),
        for (final h in meta) _HitTile(hit: h, query: widget.query, onGo: widget.onGo),
        FutureBuilder<List<(String, String)>>(
          future: _content,
          builder: (context, snap) {
            final hits = [
              for (final (id, snippet) in snap.data ?? const <(String, String)>[])
                if (!meta.any((h) => h.id == id) && w.lcPage(id) != null) (w.lcPage(id)!, snippet),
            ];
            if (hits.isEmpty) return const SizedBox.shrink();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: K.s18),
                SectionLabel(t('Inside pages · {n}', {'n': hits.length})),
                for (final (x, snippet) in hits) _HitTile(hit: LcSearchHit('page', x.id, x.title, snippet), query: widget.query, onGo: widget.onGo, lines: 2),
              ],
            );
          },
        ),
      ],
    );
  }
}

String normalizeTag(String s) => s.trim().toLowerCase();

LcLoc? _hitLoc(WorkspaceController w, LcSearchHit h) => switch (h.kind) {
  'track' => LcLoc('track', h.id),
  'page' => LcLoc('page', h.id),
  'card' => w.lcCard(h.id)?.page != null ? LcLoc('page', w.lcCard(h.id)!.page) : (w.lcCard(h.id)?.track != null ? LcLoc('track', w.lcCard(h.id)!.track) : null),
  'question' => const LcLoc('questions'),
  'source' => (w.lcSource(h.id)?.file?.isPdf ?? false) ? LcLoc('pdf', h.id) : (w.lcSource(h.id) != null ? LcLoc('track', w.lcSource(h.id)!.track) : null),
  _ => null,
};

IconData _hitIcon(String kind) => switch (kind) {
  'track' => LcIcons.book,
  'page' => LcIcons.notes,
  'card' => LcIcons.flashcards,
  'question' => LcIcons.quiz,
  'source' => LcIcons.link,
  _ => Icons.circle_outlined,
};

class _HitTile extends StatelessWidget {
  const _HitTile({required this.hit, required this.onGo, this.query = '', this.lines = 1});
  final LcSearchHit hit;
  final String query;
  final int lines;
  final ValueChanged<LcLoc> onGo;
  @override
  Widget build(BuildContext context) {
    final w = context.read<WorkspaceController>();
    final p = context.palette;
    final loc = _hitLoc(w, hit);
    return Padding(
      padding: const EdgeInsets.only(bottom: K.s6),
      child: Soft(
        padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
        radius: K.rInput,
        label: hit.title,
        onTap: loc == null ? null : () => onGo(loc),
        child: Row(
          children: [
            Icon(_hitIcon(hit.kind), size: 18, color: p.mute),
            const SizedBox(width: K.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  LcFound(
                    hit.title,
                    query: query,
                    maxLines: 2,
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w700),
                  ),
                  if (hit.subtitle.isNotEmpty)
                    LcFound(
                      hit.subtitle,
                      query: query,
                      maxLines: lines,
                      style: TextStyle(color: p.mute, fontSize: 12.5),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _QuickSwitcher extends StatefulWidget {
  const _QuickSwitcher();
  @override
  State<_QuickSwitcher> createState() => _QuickSwitcherState();
}

class _QuickSwitcherState extends State<_QuickSwitcher> {
  /// What was typed when the switcher last closed.
  static String lastQuery = '';
  final _query = TextEditingController();
  int _index = 0;

  /// Text inside pages, searched as you type (a moment after you stop).
  List<(String, String)> _inside = const [];
  Timer? _debounce;
  String _asked = '';

  @override
  void dispose() {
    _debounce?.cancel();
    lastQuery = _query.text.trim();
    _query.dispose();
    super.dispose();
  }

  void _typed() {
    setState(() => _index = 0);
    _debounce?.cancel();
    final q = _query.text.trim();
    if (q.length < 2 || q.startsWith('#')) {
      if (_inside.isNotEmpty) setState(() => _inside = const []);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 160), () async {
      _asked = q;
      final found = await context.read<LcController>().searchSnippets(q);
      if (mounted && _asked == _query.text.trim()) setState(() => _inside = found);
    });
  }

  List<(LcLoc, String, String, IconData)> _results(WorkspaceController w, LcText t) {
    final q = _query.text.trim();
    if (q.isEmpty) {
      final recent = [...w.lcPages]..sort((a, b) => (b.updated ?? DateTime(0)).compareTo(a.updated ?? DateTime(0)));
      return [
        for (final x in recent.take(8)) (LcLoc('page', x.id), x.title, w.lcTrack(x.track)?.name ?? '', LcIcons.notes),
        for (final tr in w.lcTracks.take(6)) (LcLoc('track', tr.id), tr.name, t('Space'), LcIcons.book),
      ];
    }
    final out = <(LcLoc, String, String, IconData)>[];
    for (final h in lcSearchMeta(w, q)) {
      final loc = _hitLoc(w, h);
      if (loc != null) out.add((loc, h.title, h.subtitle, _hitIcon(h.kind)));
    }
    if (q.startsWith('#') && q.length > 1) {
      out.insert(0, (LcLoc('tag', q.substring(1)), q, t('Tag'), LcIcons.tag));
    }
    final shown = {
      for (final r in out)
        if (r.$1.kind == 'page') r.$1.id,
    };
    for (final (id, snippet) in _inside) {
      final page = w.lcPage(id);
      if (page == null || shown.contains(id)) continue;
      out.add((LcLoc('page', id), page.title, snippet, Icons.text_snippet_outlined));
    }
    out.add((LcLoc('search', q), t('All results for "{q}"', {'q': q}), t('Includes text inside pages'), LcIcons.search));
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final results = _results(w, t);
    if (_index >= results.length) _index = results.isEmpty ? 0 : results.length - 1;
    void pick(int i) {
      if (i < results.length) Navigator.pop(context, results[i].$1);
    }

    return Directionality(
      textDirection: t.direction,
      child: Dialog(
        backgroundColor: p.surface,
        alignment: const Alignment(0, -.6),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(K.rCard)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
          child: Padding(
            padding: const EdgeInsets.all(K.s14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.arrowDown): () => setState(() => _index = (_index + 1).clamp(0, results.length - 1)),
                    const SingleActivator(LogicalKeyboardKey.arrowUp): () => setState(() => _index = (_index - 1).clamp(0, results.length - 1)),
                  },
                  child: TextField(
                    controller: _query,
                    autofocus: true,
                    decoration: InputDecoration(hintText: t('Pages, spaces, #tags…'), prefixIcon: const Icon(LcIcons.search)),
                    onChanged: (_) => _typed(),
                    onSubmitted: (_) => pick(_index),
                  ),
                ),
                const SizedBox(height: K.s12),
                Flexible(
                  child: ListView.builder(
                    shrinkWrap: true,
                    itemCount: results.length,
                    itemBuilder: (context, i) {
                      final r = results[i];
                      return Material(
                        color: i == _index ? p.field : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(12),
                          onTap: () => pick(i),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: K.s12, vertical: 10),
                            child: Row(
                              children: [
                                Icon(r.$4, size: 18, color: p.mute),
                                const SizedBox(width: K.s12),
                                Expanded(
                                  child: LcFound(
                                    r.$2,
                                    query: _query.text,
                                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w600),
                                  ),
                                ),
                                if (r.$3.isNotEmpty) ...[
                                  const SizedBox(width: K.s12),
                                  Flexible(
                                    flex: r.$4 == Icons.text_snippet_outlined ? 2 : 1,
                                    child: LcFound(
                                      r.$3,
                                      query: _query.text,
                                      style: TextStyle(color: p.mute, fontSize: 12.5),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// AI inbox
// ---------------------------------------------------------------------------

Future<LcFiles> _readItem(LcInboxItem item) async => item.isZip ? lcUnzip(await LcIo.readBytes(item.path)) : await LcIo.readFolder(item.path);

Future<LcImportPreview?> _preview(LcInboxItem item) async {
  try {
    return LcImportPreview(await _readItem(item));
  } catch (_) {
    return null;
  }
}

class _InboxView extends StatefulWidget {
  const _InboxView({required this.onDone});
  final ValueChanged<String?> onDone;
  @override
  State<_InboxView> createState() => _InboxViewState();
}

class _InboxViewState extends State<_InboxView> {
  Future<List<(LcInboxItem, LcImportPreview?)>>? _items;

  Timer? _poll;
  String _seen = '';

  @override
  void initState() {
    super.initState();
    _reload();
    // New packages show up on their own while you wait for Claude Code.
    _poll = Timer.periodic(const Duration(seconds: 6), (_) async {
      final path = context.read<LcController>().local?.inboxPath;
      if (path == null) return;
      final names = _signature(await LcIo.inbox(path));
      if (names != _seen && mounted) _reload();
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  void _reload() {
    final path = context.read<LcController>().local?.inboxPath;
    setState(() {
      _items = path == null
          ? Future.value(const [])
          : LcIo.inbox(path).then((items) async {
              _seen = _signature(items);
              // A package Claude Code is still writing isn't ready to add.
              final ready = items.where((i) => !_building(i)).toList();
              return [for (final i in ready) (i, await _preview(i))];
            });
    });
  }

  bool _building(LcInboxItem i) => lcCompanionJobs.value.any((j) => j.running && LcIo.join(j.output, '') == LcIo.join(i.path, ''));

  /// What is in the inbox and what is still being built: a change reloads.
  String _signature(List<LcInboxItem> items) => [for (final i in items) '${i.name}${i.modified}${_building(i) ? '…' : ''}'].join('|');

  Future<void> _accept(LcInboxItem item, LcImportPreview preview, {String? into}) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    LcImportResult? result;
    final ok = await lcRun(context, () async {
      result = await lcImport(lc, preview, mode: preview.isBackup ? LcImportMode.restoreMerge : (into == null ? LcImportMode.asNew : LcImportMode.mergeInto), intoTrack: into);
      // It lives in the library now (and in exports): no copy stays here.
      await LcIo.remove(item);
      await _forgetRequest(item);
    });
    if (!ok || !mounted) return;
    lcSay(context, t('Imported {p} pages and {c} cards', {'p': result!.pages, 'c': result!.cards}));
    widget.onDone(into ?? result!.firstTrack);
  }

  /// The companion's request for [item] is done with too.
  Future<void> _forgetRequest(LcInboxItem item) async {
    final local = context.read<LcController>().local;
    if (local == null) return;
    final name = item.name.replaceAll(RegExp(r'\.zip$', caseSensitive: false), '');
    await LcIo.deleteTree(LcIo.join(LcIo.join(LcIo.join(local.root, 'companion'), 'requests'), '$name.md'));
  }

  Future<void> _reject(LcInboxItem item) async {
    final t = LcText.read(context);
    if (await lcRun(context, () async {
          await LcIo.remove(item);
          await _forgetRequest(item);
        }) &&
        mounted) {
      lcSay(context, t('Declined and deleted'));
      _reload();
      widget.onDone(null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lc = context.watch<LcController>();
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final path = lc.local?.inboxPath;
    if (path == null) return EmptyState(icon: Icons.auto_awesome_outlined, label: t('AI Companion is on the PC app.'));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('AI Companion'),
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.ink),
        ),
        const SizedBox(height: K.s6),
        Text(t('Ask Claude Code for a course, a learning path or more pages for a space. What it makes waits below until you check and add it.'), style: TextStyle(color: p.mute)),
        const SizedBox(height: K.s18),
        const LcCompanionComposer(),
        const SizedBox(height: K.s32),
        Row(children: [Expanded(child: SectionLabel(t('Ready for you')))]),
        Text(t('Packages Claude Code (or any AI) saved in this folder:'), style: TextStyle(color: p.mute, fontSize: 13)),
        const SizedBox(height: K.s6),
        Soft(
          color: p.field,
          padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
          child: Row(
            children: [
              Expanded(
                child: SelectableText(
                  path,
                  style: TextStyle(color: p.ink, fontSize: 13, fontFamily: 'JetBrainsMono'),
                ),
              ),
              IconButton(
                tooltip: t('Copy path'),
                icon: Icon(LcIcons.duplicate, size: 18, color: p.mute),
                onPressed: () {
                  unawaited(Clipboard.setData(ClipboardData(text: path)));
                  lcSay(context, t('Copied'));
                },
              ),
              IconButton(
                tooltip: t('Open folder'),
                icon: Icon(Icons.folder_open_outlined, size: 18, color: p.mute),
                onPressed: () => launchUrl(Uri.directory(path)),
              ),
              IconButton(
                tooltip: t('Refresh'),
                icon: Icon(Icons.refresh_rounded, size: 18, color: p.mute),
                onPressed: _reload,
              ),
            ],
          ),
        ),
        const SizedBox(height: K.s22),
        FutureBuilder<List<(LcInboxItem, LcImportPreview?)>>(
          future: _items,
          builder: (context, snap) {
            // Reading the folder is quick: no spinner flashing every refresh.
            if (snap.connectionState != ConnectionState.done && !snap.hasData) return const SizedBox(height: 60);
            final items = snap.data ?? const [];
            if (items.isEmpty) {
              return EmptyState(icon: Icons.inbox_outlined, label: t('Nothing waiting.'));
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (item, preview) in items)
                  Padding(
                    padding: const EdgeInsets.only(bottom: K.s12),
                    child: Soft(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              GradientChip(icon: Icons.auto_awesome_outlined, gradient: p.gradients[2], size: 38),
                              const SizedBox(width: K.s12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      preview?.names.join(', ') ?? item.name,
                                      style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 16),
                                    ),
                                    Text('${item.name} · ${t.date(item.modified)}', style: TextStyle(color: p.mute, fontSize: 12.5)),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: K.s12),
                          if (preview == null)
                            Text(t('Could not read this package.'), style: TextStyle(color: p.error[1]))
                          else ...[
                            Text(t('{p} pages · {c} cards · {a} files', {'p': preview.pageCount, 'c': preview.cardCount, 'a': preview.assetCount}), style: TextStyle(color: p.ink)),
                            for (final problem in preview.problems) Text('• $problem', style: TextStyle(color: p.error[1], fontSize: 13)),
                          ],
                          const SizedBox(height: K.s12),
                          Wrap(
                            spacing: K.s6,
                            runSpacing: K.s6,
                            children: [
                              if (preview != null && preview.ok) ...[
                                SoftPill(
                                  label: preview.isBackup ? t('Restore (merge)') : t('Add as new space'),
                                  tooltip: t('Approve'),
                                  icon: Icons.check_rounded,
                                  selected: true,
                                  gradient: p.success,
                                  onTap: () => _accept(item, preview),
                                ),
                                if (!preview.isBackup && w.lcTracks.isNotEmpty)
                                  PopupMenuButton<String>(
                                    tooltip: t('Add into a space'),
                                    color: p.surface,
                                    onSelected: (id) => _accept(item, preview, into: id),
                                    itemBuilder: (_) => [for (final tr in w.lcTracks) PopupMenuItem(value: tr.id, child: Text(tr.name))],
                                    child: IgnorePointer(
                                      child: SoftPill(label: t('Add into…'), tooltip: t('Add into a space'), icon: Icons.merge_rounded, onTap: () {}),
                                    ),
                                  ),
                              ],
                              SoftPill(label: t('Reject'), tooltip: t('Move to rejected'), icon: LcIcons.close, onTap: () => _reject(item)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: K.s22),
        SectionLabel(t('Give the AI context')),
        Text(
          t('Choosing "Add into" a space gives Claude Code that space\'s pages and open questions, so it builds on what you already know. "Export for AI" in a space\'s menu does the same by hand.'),
          style: TextStyle(color: p.mute, fontSize: 13),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Settings, backup, restore
// ---------------------------------------------------------------------------

const _prefBackupFolder = 'lc.backup.folder';
const _prefBackupEvery = 'lc.backup.every';
const _prefBackupLast = 'lc.backup.last';
const _backupKeep = 8;

/// Writes a backup of the whole vault (a LearnCraft backup .zip, which
/// Settings → Import restores) into [folder] and keeps the newest
/// [_backupKeep].
Future<String> lcBackupTo(LcController lc, String folder) async {
  final w = lc.workspace;
  final stamp = lc.now.toIso8601String().substring(0, 19).replaceAll(':', '-').replaceAll('T', '_');
  final path = LcIo.join(folder, 'LearnCraft-backup-$stamp.zip');
  await LcIo.writeBytes(path, lcZip(await lcExport(lc)));
  final all = await LcIo.backups(folder);
  // One backup may be several parts: keep whole sets.
  String set(String path) => path.replaceFirst(RegExp(r'\.zip$'), '');
  final sets = <String>[];
  for (final f in all) {
    if (!sets.contains(set(f))) sets.add(set(f));
  }
  if (sets.length > _backupKeep) {
    final old = sets.take(sets.length - _backupKeep).toSet();
    for (final f in all) {
      if (old.contains(set(f))) await LcIo.delete(f);
    }
  }
  await w.preferences.setString(_prefBackupLast, lc.now.toIso8601String());
  return path;
}

/// Runs the automatic backup when it is due (only while LearnCraft is open).
Future<void> lcAutoBackup(LcController lc) async {
  final prefs = lc.workspace.preferences;
  final folder = prefs.getString(_prefBackupFolder);
  final every = prefs.getInt(_prefBackupEvery) ?? 0;
  if (folder == null || folder.isEmpty || every <= 0) return;
  final last = DateTime.tryParse(prefs.getString(_prefBackupLast) ?? '');
  if (last != null && lc.now.difference(last).inHours < every * 24 - 1) return;
  if (lc.workspace.lcTracks.isEmpty && lc.workspace.lcPages.isEmpty) return;
  await lcBackupTo(lc, folder);
}

class _SettingsView extends StatefulWidget {
  const _SettingsView({required this.onImported});
  final ValueChanged<String?> onImported;
  @override
  State<_SettingsView> createState() => _SettingsViewState();
}

class _SettingsViewState extends State<_SettingsView> {
  Future<void> _save(LcSettings s) async {
    final lc = context.read<LcController>();
    await lcRun(context, () async {
      await lc.workspace.lcSaveSettings(s);
      await lc.syncReviewReminder();
    });
  }

  Future<void> _restore() async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    final file = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: ['zip']);
    if (file == null || !mounted) return;
    LcImportPreview? preview;
    final read = await lcRun(context, () async => preview = LcImportPreview(lcUnzip(await file.readAsBytes())));
    if (!read || preview == null || !mounted) return;
    final pv = preview!;
    if (!pv.ok) {
      lcSay(context, pv.problems.join(' '), error: true);
      return;
    }
    final mode = await lcSheet<LcImportMode>(context, (context) {
      final p = context.palette;
      Widget option(LcImportMode m, String title, String body, IconData icon) => Soft(
        margin: const EdgeInsets.only(bottom: K.s12),
        color: p.field,
        label: title,
        onTap: () => Navigator.pop(context, m),
        child: Row(
          children: [
            Icon(icon, color: p.ink),
            const SizedBox(width: K.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
                  ),
                  Text(body, style: TextStyle(color: p.mute, fontSize: 13)),
                ],
              ),
            ),
          ],
        ),
      );
      return LcSheetFrame(
        title: t('Import {n}', {'n': file.name}),
        icon: LcIcons.upload,
        children: [
          Text(t('{t}: {p} pages · {c} cards · {a} files', {'t': pv.names.join(', '), 'p': pv.pageCount, 'c': pv.cardCount, 'a': pv.assetCount}), style: TextStyle(color: p.ink)),
          const SizedBox(height: K.s14),
          if (pv.isBackup) ...[
            option(LcImportMode.restoreMerge, t('Merge'), t('Add what is missing; where both have a page, the newer one wins. Safe.'), Icons.merge_rounded),
            option(LcImportMode.restoreReplace, t('Replace everything'), t('LearnCraft on this account becomes exactly the backup. Use it on a new laptop.'), Icons.restore_rounded),
          ] else
            option(LcImportMode.asNew, t('Add as new space'), t('Imported with fresh ids, next to what you have.'), LcIcons.add),
        ],
      );
    });
    if (mode == null || !mounted) return;
    if (mode == LcImportMode.restoreReplace) {
      final ok = await lcConfirm(
        context,
        icon: Icons.restore_rounded,
        label: t('Replace everything'),
        title: t('Replace all LearnCraft data?'),
        message: t('Spaces, pages and cards that are not in the backup are deleted.'),
        confirmLabel: t('Replace'),
        cancelLabel: t('Cancel'),
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    LcImportResult? result;
    final ok = await lcRun(context, () async => result = await lcImport(lc, pv, mode: mode));
    if (ok && mounted) {
      lcSay(context, t('Imported {p} pages and {c} cards', {'p': result!.pages, 'c': result!.cards}));
      widget.onImported(result!.firstTrack);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lc = context.watch<LcController>();
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final s = w.lcSettings;
    final prefs = w.preferences;
    final folder = prefs.getString(_prefBackupFolder);
    final every = prefs.getInt(_prefBackupEvery) ?? 0;
    final last = DateTime.tryParse(prefs.getString(_prefBackupLast) ?? '');
    final local = lc.local;
    Widget row(String title, String sub, Widget trailing) => Padding(
      padding: const EdgeInsets.only(bottom: K.s14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: p.ink, fontWeight: FontWeight.w700),
                ),
                if (sub.isNotEmpty) Text(sub, style: TextStyle(color: p.mute, fontSize: 12.5)),
              ],
            ),
          ),
          const SizedBox(width: K.s12),
          trailing,
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          t('Settings'),
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: p.ink),
        ),
        const SizedBox(height: K.s22),
        SectionLabel(t('Keyboard shortcuts')),
        Soft(child: LcKeySettings(prefs: context.read<WorkspaceController>().preferences)),
        const SizedBox(height: K.s22),
        SectionLabel(t('Look')),
        Text(t('The theme of the whole app.'), style: TextStyle(color: p.mute, fontSize: 13)),
        const SizedBox(height: K.s12),
        LcThemePicker(
          value: s.theme,
          onPick: (id) => _save(s.copyWith(theme: id)),
        ),
        if (LcFeatures.cards) ...[
          const SizedBox(height: K.s32),
          SectionLabel(t('Spaced repetition')),
          Soft(
            child: Column(
              children: [
                row(
                  t('New cards per day'),
                  t('Fresh cards introduced each day.'),
                  _Stepper(
                    value: s.newPerDay,
                    min: 0,
                    max: 200,
                    step: 5,
                    onChanged: (v) => _save(s.copyWith(newPerDay: v)),
                  ),
                ),
                row(
                  t('Target recall'),
                  t('Higher means more reviews and fewer forgotten cards. 90% is a good balance.'),
                  _Stepper(
                    value: (s.retention * 100).round(),
                    min: 75,
                    max: 97,
                    step: 1,
                    suffix: '%',
                    onChanged: (v) => _save(s.copyWith(retention: v / 100)),
                  ),
                ),
                row(
                  t('Daily review alert'),
                  s.reviewReminder ? t('Every day at {h}', {'h': '${s.reviewHour.toString().padLeft(2, '0')}:${s.reviewMinute.toString().padLeft(2, '0')}'}) : t('Off'),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (s.reviewReminder)
                        TextButton(
                          onPressed: () async {
                            final time = await showTimePicker(
                              context: context,
                              initialTime: TimeOfDay(hour: s.reviewHour, minute: s.reviewMinute),
                            );
                            if (time != null) await _save(s.copyWith(reviewHour: time.hour, reviewMinute: time.minute));
                          },
                          child: Text(t('Change time')),
                        ),
                      Switch(
                        value: s.reviewReminder,
                        onChanged: (v) => _save(s.copyWith(reviewReminder: v)),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: K.s32),
        SectionLabel(t('Your vault')),
        Text(
          t(
            'Everything in this library is saved as files in your vault folder: spaces, pages, questions and attachments. Copy the folder to back it up, or keep it in a folder that OneDrive, Dropbox or iCloud syncs.',
          ),
          style: TextStyle(color: p.mute, fontSize: 13),
        ),
        const SizedBox(height: K.s12),
        Soft(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              row(
                t('Location'),
                w.vault.label,
                w.vault.nativePath != null && lcDesktop ? TextButton(onPressed: () => launchUrl(Uri.directory(w.vault.nativePath!)), child: Text(t('Open'))) : const SizedBox.shrink(),
              ),
              row(
                t('Read from disk again'),
                t('After editing vault files in another app.'),
                TextButton(
                  onPressed: () async {
                    final ok = await lcRun(context, () => w.reload());
                    if (ok && context.mounted) lcSay(context, t('Vault reloaded'));
                  },
                  child: Text(t('Reload')),
                ),
              ),
              if (LcScreen.onSwitchVault != null) row(t('Switch vault'), t('Open another vault or create a new one.'), TextButton(onPressed: LcScreen.onSwitchVault, child: Text(t('Vaults…')))),
              row(t('Import a space'), t('An exported space (.zip), or a LearnCraft backup (.zip).'), TextButton(onPressed: _restore, child: Text(t('Import…')))),
              if (local != null && lcDesktop && folder != null)
                row(
                  t('Back up now'),
                  t('To {f}', {'f': folder}),
                  TextButton(
                    onPressed: () async {
                      final ok = await lcRun(context, () => lcBackupTo(lc, folder));
                      if (ok && context.mounted) {
                        lcSay(context, t('Backed up'));
                        setState(() {});
                      }
                    },
                    child: Text(t('Back up')),
                  ),
                ),
              if (local != null && lcDesktop)
                row(
                  t('Backup folder'),
                  folder ?? t('Optional: a .zip copy of the vault in another folder, like a USB drive.'),
                  TextButton(
                    onPressed: () async {
                      final uri = await FilePicker.pickDirectory(dialogTitle: t('Backup folder'));
                      if (uri == null) return;
                      final dir = uri.isScheme('file') ? uri.toFilePath() : uri.path;
                      await prefs.setString(_prefBackupFolder, dir);
                      if (every == 0) await prefs.setInt(_prefBackupEvery, 7);
                      setState(() {});
                    },
                    child: Text(folder == null ? t('Choose') : t('Change')),
                  ),
                ),
              if (local != null && lcDesktop && folder != null)
                row(
                  t('Automatic backup'),
                  [
                    t('When LearnCraft is open and a backup is due. Keeps the last {n}.', {'n': _backupKeep}),
                    if (last != null) t('Last: {d}', {'d': '${t.date(last)} ${t.time(last)}'}),
                  ].join(' '),
                  Wrap(
                    spacing: 4,
                    children: [
                      for (final (d, label) in [(0, t('Off')), (1, t('Daily')), (7, t('Weekly'))])
                        SoftPill(
                          label: label,
                          tooltip: label,
                          selected: every == d,
                          gradient: p.gradients[1],
                          onTap: () async {
                            await prefs.setInt(_prefBackupEvery, d);
                            setState(() {});
                          },
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({required this.value, required this.min, required this.max, required this.step, required this.onChanged, this.suffix = ''});
  final int value, min, max, step;
  final String suffix;
  final ValueChanged<int> onChanged;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: '−',
          icon: Icon(LcIcons.remove, color: p.mute),
          onPressed: value <= min ? null : () => onChanged((value - step).clamp(min, max)),
        ),
        SizedBox(
          width: 48,
          child: Text(
            '$value$suffix',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.ink, fontWeight: FontWeight.w800),
          ),
        ),
        IconButton(
          tooltip: '+',
          icon: Icon(LcIcons.add, color: p.mute),
          onPressed: value >= max ? null : () => onChanged((value + step).clamp(min, max)),
        ),
      ],
    );
  }
}
