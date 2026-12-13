import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/entry.dart';
import '../../core/search_text.dart';
import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import '../calendar/occurrences.dart';
import 'lc_preview.dart' show lcOpenWeb;
import 'lc_controller.dart';
import 'lc_features.dart';
import 'lc_plugins_view.dart' show LcSpacePlugins;
import 'lc_editing.dart';
import 'lc_io.dart';
import 'lc_markup.dart';
import 'lc_menus.dart';
import 'lc_models.dart';
import 'lc_package.dart';
import 'lc_pdf_export.dart';
import 'lc_sheets.dart';
import 'lc_sources.dart';
import 'lc_space_icon.dart';
import 'lc_store.dart';
import 'lc_text.dart';
import 'lc_thinking.dart';

/// A notebook: its goal and progress, modules with pages, sources,
/// schedule and open questions.
class LcTrackView extends StatelessWidget {
  const LcTrackView({super.key, required this.trackId, required this.onOpenPage, required this.onOpenSource, required this.onReview, required this.onDeleted, required this.onGraph, this.onChats});
  final String trackId;
  final ValueChanged<String> onOpenPage, onOpenSource;
  final ValueChanged<String?> onReview;
  final VoidCallback onDeleted, onGraph;
  final VoidCallback? onChats;

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.watch<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final track = w.lcTrack(trackId);
    if (track == null) return EmptyState(icon: LcIcons.book, label: t('This space was deleted.'));
    final edit = lc.authoring && lc.local != null;
    final modules = w.lcModulesOf(track.id);
    final pages = w.lcPagesOf(track.id);
    final loose = pages.where((x) => x.module == null || modules.every((m) => m.id != x.module)).toList();
    final cards = w.lcCardsOf(track: track.id);
    final due = lc.dueCount(track: track.id);
    final g = p.gradients[track.tone];
    final days = track.target?.difference(DateTime(lc.now.year, lc.now.month, lc.now.day)).inDays;
    final doneModules = modules.where((m) => m.done).length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: K.s6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  LcSpaceMark(track: track, size: 18),
                  const SizedBox(width: K.s6),
                  Expanded(
                    child: Text(
                      [lcTypeName(t, track.type), if (track.provider.isNotEmpty) track.provider, lcStatusName(t, track.status)].join(' · '),
                      style: TextStyle(color: p.mute, fontWeight: FontWeight.w500, fontSize: 13),
                    ),
                  ),
                  if (track.ai) Icon(Icons.auto_awesome_outlined, color: p.mute, size: 18),
                ],
              ),
              const SizedBox(height: K.s12),
              Text(
                track.name,
                style: TextStyle(color: p.ink, fontSize: 32, fontWeight: FontWeight.w700, height: 1.2, letterSpacing: -.4),
              ),
              if (track.about.isNotEmpty) ...[const SizedBox(height: K.s6), Text(track.about, style: TextStyle(color: p.mute, fontSize: 15))],
              const SizedBox(height: K.s14),
              Wrap(
                spacing: K.s18,
                runSpacing: K.s6,
                children: [
                  _stat(t('{n} pages', {'n': pages.length})),
                  if (LcFeatures.cards) _stat(t('{n} cards', {'n': cards.length})),
                  if (modules.isNotEmpty) _stat(t('{d}/{n} modules done', {'d': doneModules, 'n': modules.length})),
                  for (final level in [3, 2, 1])
                    if (pages.any((x) => x.confidence == level)) _stat('${pages.where((x) => x.confidence == level).length} ${lcConfidenceName(t, level).toLowerCase()}'),
                  if (days != null) _stat(days >= 0 ? t('{n} days to {d}', {'n': days, 'd': t.date(track.target!)}) : t('Target passed ({d})', {'d': t.date(track.target!)})),
                ],
              ),
              if (modules.isNotEmpty) ...[
                const SizedBox(height: K.s12),
                ClipRRect(
                  borderRadius: BorderRadius.circular(3),
                  child: LinearProgressIndicator(value: doneModules / modules.length, minHeight: 4, color: g[1], backgroundColor: p.line),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: K.s14),
        Wrap(
          spacing: K.s6,
          runSpacing: K.s6,
          children: [
            if (LcFeatures.cards)
              SoftPill(
                label: due == 0 ? t('Nothing due') : t('Review {n}', {'n': due}),
                tooltip: t('Review this space'),
                icon: LcIcons.flashcards,
                selected: due > 0,
                gradient: p.gradients[1],
                onTap: () => onReview(track.id),
              ),
            if (edit) ...[
              SoftPill(
                label: t('Edit'),
                tooltip: t('Edit space'),
                icon: LcIcons.edit,
                onTap: () => lcEditTrack(context, track: track),
              ),
              SoftPill(
                label: track.plugins.isEmpty ? t('Plugins') : t('Plugins · {n}', {'n': track.plugins.length}),
                tooltip: t('Turn plugins on or off in this space'),
                icon: Icons.extension_outlined,
                onTap: () => _plugins(context, track),
              ),
            ],
            SoftPill(label: t('Graph'), tooltip: t('Graph of this space'), icon: LcIcons.graph, onTap: onGraph),
            if (onChats != null && track.plugins.contains('aimate') && context.read<LcController>().local != null)
              SoftPill(label: t('AI chats'), tooltip: t('Your conversations with AI mate in this space'), icon: Icons.smart_toy_outlined, onTap: onChats!),
            if (edit)
              PopupMenuButton<String>(
                tooltip: t('More'),
                color: p.surface,
                icon: Icon(LcIcons.more, color: p.mute),
                onSelected: (a) => _menu(context, track, a),
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'pdf', child: Text(t('Export as PDF'))),
                  PopupMenuItem(value: 'zip', child: Text(t('Export space (.zip)'))),
                  PopupMenuItem(value: 'ai', child: Text(t('Export for AI (folder)'))),
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(t('Delete space'), style: TextStyle(color: p.error[1])),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: K.s32),
        Row(
          children: [
            Expanded(child: SectionLabel(t('Modules · {n}', {'n': modules.length}))),
            if (edit)
              TextButton.icon(
                onPressed: () async {
                  final name = await lcPrompt(context, title: t('New module'), label: t('Module name'), icon: LcIcons.module);
                  if (name != null && context.mounted) await lcRun(context, () => lc.createModule(track.id, name));
                },
                icon: const Icon(LcIcons.add),
                label: Text(t('Module')),
              ),
          ],
        ),
        if (modules.isEmpty) Text(t('Split the space into modules: weeks, chapters or exam objectives.'), style: TextStyle(color: p.mute, fontSize: 13)),
        if (edit && modules.length > 1)
          ReorderableListView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            buildDefaultDragHandles: false,
            // A small themed pill instead of a big grey copy of the card.
            proxyDecorator: (child, index, anim) => _DragPill(module: modules[index], animation: anim),
            onReorderItem: (a, b) {
              final list = [...modules];
              final m = list.removeAt(a);
              list.insert(b, m);
              unawaited(lc.reorderModules(list));
            },
            children: [for (var i = 0; i < modules.length; i++) _ModuleCard(key: ValueKey(modules[i].id), module: modules[i], index: i, onOpenPage: onOpenPage, edit: edit, siblings: modules)],
          )
        else
          for (var i = 0; i < modules.length; i++) _ModuleCard(key: ValueKey(modules[i].id), module: modules[i], index: i, onOpenPage: onOpenPage, edit: edit, draggable: false),
        const SizedBox(height: K.s22),
        Row(
          children: [
            Expanded(child: SectionLabel(modules.isEmpty ? t('Pages · {n}', {'n': loose.length}) : t('Other pages · {n}', {'n': loose.length}))),
            if (edit) ...[
              TextButton.icon(key: const ValueKey('new-canvas'), onPressed: () => _newPage(context, track, null, canvas: true), icon: const Icon(Icons.gesture_rounded), label: Text(t('Canvas'))),
              TextButton.icon(onPressed: () => _newPage(context, track, null), icon: const Icon(LcIcons.add), label: Text(t('Page'))),
            ],
          ],
        ),
        LcPageDropZone(
          enabled: edit,
          track: track.id,
          module: null,
          pages: loose,
          emptyHint: modules.isEmpty ? null : t('Drag a page here to take it out of its module.'),
          builder: (x) => LcPageTile(page: x, onOpen: () => onOpenPage(x.id), draggable: edit),
        ),
        const SizedBox(height: K.s22),
        LcSourcesSection(track: track, edit: edit, onOpenSource: onOpenSource),
        const SizedBox(height: K.s22),
        if (LcFeatures.schedule) ...[LcScheduleList(track: track.id, edit: edit, days: 21), const SizedBox(height: K.s22)],
        LcQuestionList(track: track.id, edit: edit, onOpenPage: onOpenPage),
      ],
    );
  }

  Future<void> _plugins(BuildContext context, LcTrack track) => lcSheet<void>(context, (context) {
    final t = LcText.of(context);
    final w = context.watch<WorkspaceController>();
    final lc = context.read<LcController>();
    final current = w.lcTrack(track.id) ?? track;
    return LcSheetFrame(
      title: t('Plugins in {n}', {'n': current.name}),
      icon: Icons.extension_outlined,
      children: [
        Text(t('Turn on the study tools this space needs. Type / in a page to use them.'), style: TextStyle(color: context.palette.mute, fontSize: 13)),
        const SizedBox(height: K.s12),
        LcSpacePlugins(
          value: current.plugins,
          onChanged: (v) => lcRun(context, () => lc.saveTrack(current.copyWith(plugins: v))),
        ),
      ],
    );
  });

  static Widget _stat(String s) => Builder(
    builder: (context) => Text(s, style: TextStyle(color: context.palette.mute, fontSize: 13)),
  );

  Future<void> _newPage(BuildContext context, LcTrack track, LcModule? module, {bool canvas = false}) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    final title = await lcPrompt(context, title: canvas ? t('New canvas') : t('New page'), label: canvas ? t('Canvas title') : t('Page title'), icon: canvas ? Icons.gesture_rounded : LcIcons.edit);
    if (title == null || !context.mounted) return;
    LcPage? page;
    final ok = await lcRun(context, () async => page = await lc.createPage(title: title, track: track.id, module: module?.id, canvas: canvas));
    if (ok && page != null) onOpenPage(page!.id);
  }

  Future<void> _menu(BuildContext context, LcTrack track, String action) async {
    final lc = context.read<LcController>();
    final t = LcText.read(context);
    switch (action) {
      case 'pdf':
        lcSay(context, t('Making the PDF…'));
        await lcRun(context, () async {
          final bytes = await lcNotebookPdf(lc, track, t: t);
          final saved = await FilePicker.saveFile(fileName: '${lcSlug(track.name)}.pdf', bytes: bytes, mimeType: 'application/pdf');
          if (saved != null && context.mounted) lcSay(context, t('PDF saved'));
        });
      case 'zip':
        await lcRun(context, () async {
          final files = await lcExport(lc, track: track.id);
          final saved = await FilePicker.saveFile(fileName: '${lcSlug(track.name)}.learncraft.zip', bytes: lcZip(files), mimeType: 'application/zip');
          if (saved != null && context.mounted) lcSay(context, t('Space exported'));
        });
      case 'ai':
        await lcRun(context, () async {
          final files = await lcExport(lc, track: track.id, forAi: true);
          final folder = LcIo.join(lc.local!.exportsPath, '${lcSlug(track.name)}-for-ai');
          await LcIo.writeFolder(folder, files);
          if (context.mounted) lcSay(context, t('Exported for AI to {f}', {'f': folder}));
          await launchUrl(Uri.directory(folder));
        });
      case 'delete':
        final ok = await lcConfirm(
          context,
          icon: LcIcons.delete,
          label: t('Delete this space'),
          title: t('Delete "{n}"?', {'n': track.name}),
          message: t('Its modules, pages, files, cards, questions and schedule are deleted. This can\'t be undone.'),
          confirmLabel: t('Delete'),
          cancelLabel: t('Cancel'),
          destructive: true,
        );
        if (!ok || !context.mounted) return;
        if (await lcRun(context, () => lc.deleteTrack(track))) onDeleted();
    }
  }
}

class _ModuleCard extends StatefulWidget {
  const _ModuleCard({super.key, required this.module, required this.index, required this.onOpenPage, required this.edit, this.draggable = true, this.siblings = const []});
  final LcModule module;
  final List<LcModule> siblings;
  final int index;
  final ValueChanged<String> onOpenPage;
  final bool edit, draggable;
  @override
  State<_ModuleCard> createState() => _ModuleCardState();
}

class _ModuleCardState extends State<_ModuleCard> {
  bool? _open;
  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.read<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final m = widget.module;
    final pages = w.lcPagesOf(m.track, module: m.id);
    final open = _open ?? !m.done;
    return Padding(
      padding: const EdgeInsets.only(bottom: K.s12),
      child: LcPageDropTarget(
        enabled: widget.edit,
        onDrop: (page) => lcMovePageTo(context, page, track: m.track, module: m.id),
        child: Soft(
          padding: const EdgeInsets.fromLTRB(K.s14, K.s12, K.s14, K.s12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (widget.edit && widget.draggable)
                    ReorderableDragStartListener(
                      index: widget.index,
                      child: Tooltip(
                        message: t('Drag to reorder'),
                        child: Icon(Icons.drag_indicator_rounded, color: p.mute),
                      ),
                    ),
                  InkResponse(
                    onTap: () => setState(() => _open = !open),
                    child: Icon(open ? LcIcons.chevronDown : (t.ar ? Icons.chevron_left_rounded : Icons.chevron_right_rounded), color: p.mute),
                  ),
                  const SizedBox(width: K.s6),
                  Expanded(
                    child: InkWell(
                      onTap: () => setState(() => _open = !open),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            m.name,
                            style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 15.5, decoration: m.done ? TextDecoration.lineThrough : null),
                          ),
                          Text(
                            [
                              t('{n} pages', {'n': pages.length}),
                              if (m.confidence > 0) t('Confidence {n}/5', {'n': m.confidence}),
                            ].join(' · '),
                            style: TextStyle(fontSize: 12.5, color: m.needsRevisit ? p.warning[1] : p.mute, fontWeight: m.needsRevisit ? FontWeight.w700 : null),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (widget.edit)
                    PopupMenuButton<String>(
                      tooltip: t('Module actions'),
                      color: p.surface,
                      icon: Icon(LcIcons.more, color: p.mute),
                      onSelected: (a) async {
                        switch (a) {
                          case 'page':
                            final title = await lcPrompt(context, title: t('New page'), label: t('Page title'), icon: LcIcons.edit);
                            if (title == null || !context.mounted) return;
                            LcPage? page;
                            final ok = await lcRun(context, () async => page = await lc.createPage(title: title, track: m.track, module: m.id));
                            if (ok && page != null) widget.onOpenPage(page!.id);
                          case 'wrap':
                            final next = await lcWrapUp(context, m);
                            if (next != null && context.mounted) lcSay(context, t('Module wrapped up'));
                          case 'done':
                            await lcRun(context, () => lc.saveModule(m.copyWith(done: !m.done)));
                          case 'session':
                            await lcEditSession(context, track: m.track, module: m.id);
                          case 'up' || 'down':
                            final list = [...widget.siblings];
                            final i = widget.index;
                            final j = a == 'up' ? i - 1 : i + 1;
                            if (j < 0 || j >= list.length) return;
                            list.insert(j, list.removeAt(i));
                            await lcRun(context, () => lc.reorderModules(list));
                          case 'rename':
                            final name = await lcPrompt(context, title: t('Rename module'), label: t('Module name'), initial: m.name);
                            if (name != null && context.mounted) await lcRun(context, () => lc.saveModule(m.copyWith(name: name)));
                          case 'delete':
                            final ok = await lcConfirm(
                              context,
                              icon: LcIcons.delete,
                              label: t('Delete this module'),
                              title: t('Delete this module?'),
                              message: t('Its pages stay in the space.'),
                              confirmLabel: t('Delete'),
                              cancelLabel: t('Cancel'),
                              destructive: true,
                            );
                            if (ok && context.mounted) await lcRun(context, () => lc.deleteModule(m));
                        }
                      },
                      itemBuilder: (_) => [
                        PopupMenuItem(value: 'page', child: Text(t('New page'))),
                        PopupMenuItem(value: 'wrap', child: Text(t('Wrap up (summary + confidence)'))),
                        PopupMenuItem(value: 'done', child: Text(m.done ? t('Mark not done') : t('Mark done'))),
                        if (LcFeatures.schedule) PopupMenuItem(value: 'session', child: Text(t('Schedule a session'))),
                        if (widget.siblings.length > 1) ...[
                          PopupMenuItem(value: 'up', enabled: widget.index > 0, child: Text(t('Move up'))),
                          PopupMenuItem(value: 'down', enabled: widget.index < widget.siblings.length - 1, child: Text(t('Move down'))),
                        ],
                        PopupMenuItem(value: 'rename', child: Text(t('Rename'))),
                        PopupMenuItem(
                          value: 'delete',
                          child: Text(t('Delete module'), style: TextStyle(color: p.error[1])),
                        ),
                      ],
                    ),
                ],
              ),
              AnimatedSize(
                duration: K.state,
                curve: K.ease,
                alignment: Alignment.topCenter,
                child: open
                    ? Padding(
                        padding: const EdgeInsets.only(top: K.s12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (m.summary.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.only(bottom: K.s12),
                                child: Text(
                                  m.summary,
                                  style: TextStyle(color: p.mute, fontSize: 13.5, fontStyle: FontStyle.italic),
                                ),
                              ),
                            LcPageDropZone(
                              enabled: widget.edit,
                              track: m.track,
                              module: m.id,
                              pages: pages,
                              emptyHint: widget.edit ? t('No pages yet. Drag pages here.') : t('No pages yet.'),
                              builder: (x) => LcPageTile(page: x, onOpen: () => widget.onOpenPage(x.id), dense: true, draggable: widget.edit),
                            ),
                          ],
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What you hold while dragging a module: its name in a small pill.
class _DragPill extends StatelessWidget {
  const _DragPill({required this.module, required this.animation});
  final LcModule module;
  final Animation<double> animation;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Transform.scale(scale: 1 + .02 * Curves.easeOut.transform(animation.value), child: child),
      child: Material(
        type: MaterialType.transparency,
        child: Align(
          alignment: AlignmentDirectional.topStart,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(K.rInput),
              border: Border.all(color: p.gradients[1][1], width: 1.5),
              boxShadow: K.shadow(p),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.drag_indicator_rounded, color: p.gradients[1][1], size: 20),
                const SizedBox(width: K.s6),
                Flexible(
                  child: Text(
                    module.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontWeight: FontWeight.w800, color: p.ink, fontSize: 15),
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

/// A page row: title, tags, phone/AI badges.
class LcPageTile extends StatelessWidget {
  const LcPageTile({super.key, required this.page, required this.onOpen, this.dense = false, this.subtitle, this.draggable = false});
  final LcPage page;
  final VoidCallback onOpen;
  final bool dense;

  /// Can be dragged into a module or out to "Other pages".
  final bool draggable;
  final String? subtitle;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final t = LcText.of(context);
    final w = context.read<WorkspaceController>();
    final cards = w.lcCardsOf(page: page.id).length;
    final info = [
      ?subtitle,
      if (page.words > 0) t('{n} words', {'n': page.words}),
      if (cards > 0 && LcFeatures.cards) t('{n} cards', {'n': cards}),
      if (page.tags.isNotEmpty) page.tags.take(3).map((x) => '#$x').join(' '),
    ].join(' · ');
    final tile = Soft(
      padding: EdgeInsets.symmetric(horizontal: K.s14, vertical: dense ? 10 : K.s12),
      radius: K.rInput,
      color: dense ? Colors.transparent : null,
      label: page.title,
      onTap: onOpen,
      child: Row(
        children: [
          if (draggable)
            Padding(
              padding: const EdgeInsetsDirectional.only(end: K.s6),
              child: Icon(Icons.drag_indicator_rounded, size: 18, color: p.mute.withAlpha(140)),
            ),
          Icon(page.isCanvas ? Icons.gesture_rounded : LcIcons.notes, size: 18, color: p.mute),
          const SizedBox(width: K.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  page.title,
                  textDirection: page.rtl ? TextDirection.rtl : TextDirection.ltr,
                  style: TextStyle(fontWeight: FontWeight.w500, color: p.ink, fontSize: 14.5),
                ),
                if (info.isNotEmpty) Text(info, style: TextStyle(fontSize: 12, color: p.mute)),
              ],
            ),
          ),
          if (page.confidence > 0)
            Tooltip(
              message: lcConfidenceName(t, page.confidence),
              child: Padding(
                padding: const EdgeInsetsDirectional.only(start: K.s6),
                child: Icon(lcConfidenceIcon(page.confidence), size: 17, color: lcConfidenceColor(p, page.confidence)),
              ),
            ),
          if (page.ai)
            Tooltip(
              message: t('Made with AI'),
              child: Icon(Icons.auto_awesome_outlined, size: 16, color: p.gradients[2][1]),
            ),
        ],
      ),
    );
    final body = Padding(
      padding: const EdgeInsets.only(bottom: K.s6),
      // Right-click, long press or the menu key: open, pin, rename, delete...
      child: ContextMenuRegion(
        onMenu: (at) => lcPageMenu(context, page, at, onOpen: onOpen),
        child: tile,
      ),
    );
    if (!draggable) return body;
    return Draggable<LcPage>(
      data: page,
      dragAnchorStrategy: pointerDragAnchorStrategy,
      feedback: _PageDragPill(title: page.title),
      childWhenDragging: Opacity(opacity: .35, child: body),
      child: MouseRegion(cursor: SystemMouseCursors.grab, child: body),
    );
  }
}

/// Upcoming sessions (lectures, exams…) for a notebook or all of them.
class LcScheduleList extends StatelessWidget {
  const LcScheduleList({super.key, this.track, required this.edit, this.days = 14, this.showSeries = false});
  final String? track;
  final bool edit, showSeries;
  final int days;
  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final sessions = w.lcSessions.where((e) => track == null || e.extra['track'] == track).toList();
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day);
    final upcoming = occurrences(sessions, from, from.add(Duration(days: days))).where((o) => !o.end.isBefore(now) || o.start.isAfter(now)).toList()..sort((a, b) => a.start.compareTo(b.start));
    final byDay = <String, List<EventOccurrence>>{};
    for (final o in upcoming) {
      byDay.putIfAbsent(lcDayKey(o.start), () => []).add(o);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: SectionLabel(t('Schedule · next {n} days', {'n': days}))),
            if (edit)
              TextButton.icon(
                onPressed: () => lcEditSession(context, track: track),
                icon: const Icon(LcIcons.add),
                label: Text(t('Session')),
              ),
          ],
        ),
        if (upcoming.isEmpty) Text(t('Add lectures, labs, exams or study sessions. You get an alert before each one.'), style: TextStyle(color: p.mute, fontSize: 13)),
        for (final e in byDay.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: K.s6, bottom: K.s6),
            child: Text(
              lcDayKey(now) == e.key ? t('Today') : (lcDayKey(now.add(const Duration(days: 1))) == e.key ? t('Tomorrow') : t.day(e.value.first.start)),
              style: TextStyle(fontWeight: FontWeight.w800, color: p.mute, fontSize: 13),
            ),
          ),
          for (final o in e.value) LcSessionTile(entry: o.entry, start: o.start, end: o.end, edit: edit),
        ],
        if (showSeries && sessions.isNotEmpty) ...[
          const SizedBox(height: K.s22),
          SectionLabel(t('All sessions · {n}', {'n': sessions.length})),
          for (final s in sessions) LcSessionTile(entry: s, start: s.date ?? now, end: s.endDate ?? s.date ?? now, edit: edit, series: true),
        ],
      ],
    );
  }
}

class LcSessionTile extends StatelessWidget {
  const LcSessionTile({super.key, required this.entry, required this.start, required this.end, required this.edit, this.series = false});
  final Entry entry;
  final DateTime start, end;
  final bool edit, series;
  @override
  Widget build(BuildContext context) {
    final w = context.read<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final type = '${entry.extra['type'] ?? 'lecture'}';
    final track = w.lcTrack(entry.extra['track'] as String?);
    final location = '${entry.extra['location'] ?? ''}';
    final link = '${entry.extra['link'] ?? ''}';
    final repeat = entry.repeat.frequency.name != 'none';
    final g = type == 'exam' || type == 'deadline' ? p.warning : p.gradients[track?.tone ?? 1];
    return Padding(
      padding: const EdgeInsets.only(bottom: K.s6),
      child: HoldToDelete(
        what: 'session',
        action: t('Delete'),
        cancelLabel: t('Cancel'),
        radius: K.rInput,
        enabled: edit,
        onDelete: () => w.delete(entry),
        child: Soft(
          padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
          radius: K.rInput,
          label: entry.title,
          onTap: edit ? () => lcEditSession(context, session: entry) : (link.isNotEmpty ? () => lcOpenWeb(link) : null),
          child: Row(
            children: [
              GradientChip(icon: lcSessionIcon(type), gradient: g, size: 38),
              const SizedBox(width: K.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      entry.title,
                      style: TextStyle(fontWeight: FontWeight.w700, color: p.ink, fontSize: 14.5),
                    ),
                    Text(
                      [
                        if (series) t.day(start),
                        type == 'deadline' ? t.time(start) : '${t.time(start)} – ${t.time(end)}',
                        if (repeat) t('weekly'),
                        if (location.isNotEmpty) location,
                        if (track != null && !series) track.name,
                      ].join(' · '),
                      style: TextStyle(fontSize: 12.5, color: p.mute),
                    ),
                  ],
                ),
              ),
              if (link.isNotEmpty)
                IconButton(
                  tooltip: t('Open link'),
                  icon: Icon(LcIcons.externalLink, size: 18, color: p.mute),
                  onPressed: () => lcOpenWeb(link),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Open questions and confusions. Each one opens in place like a small
/// page: the question, your thinking (markup, [[links]]) and the pages that
/// answer it.
class LcQuestionList extends StatelessWidget {
  const LcQuestionList({super.key, this.track, this.page, required this.edit, required this.onOpenPage, this.showResolved = false});
  final String? track;

  /// Only the questions asked from this page.
  final String? page;
  final bool edit, showResolved;
  final ValueChanged<String> onOpenPage;
  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final lc = context.read<LcController>();
    final t = LcText.of(context);
    final p = context.palette;
    final all = w.lcQuestions.where((q) => (track == null || q.track == track) && (page == null || q.page == page)).toList();
    final open = all.where((q) => q.open).toList();
    final resolved = all.where((q) => !q.open).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(child: SectionLabel(t('Open questions · {n}', {'n': open.length}))),
            if (edit)
              TextButton.icon(
                onPressed: () async {
                  final q = await lcPrompt(context, title: t('Open question'), label: t('What don\'t you understand yet?'), icon: LcIcons.quiz, maxLines: 3);
                  if (q != null && context.mounted) await lcRun(context, () => lc.addQuestion(q, track: track, page: page));
                },
                icon: const Icon(LcIcons.add),
                label: Text(t('Question')),
              ),
          ],
        ),
        if (open.isEmpty) Text(t('Confusions and questions go here until a page answers them.'), style: TextStyle(color: p.mute, fontSize: 13)),
        for (final q in open) LcQuestionTile(key: ValueKey(q.id), question: q, edit: edit, onOpenPage: onOpenPage),
        if (resolved.isNotEmpty && showResolved) ...[
          const SizedBox(height: K.s14),
          SectionLabel(t('Resolved · {n}', {'n': resolved.length})),
          for (final q in resolved) LcQuestionTile(key: ValueKey(q.id), question: q, edit: edit, onOpenPage: onOpenPage),
        ] else if (resolved.isNotEmpty)
          Text(t('{n} resolved', {'n': resolved.length}), style: TextStyle(color: p.mute, fontSize: 12.5)),
      ],
    );
  }
}

/// One question: a line when closed; opened, a small page you write in.
class LcQuestionTile extends StatefulWidget {
  const LcQuestionTile({super.key, required this.question, required this.edit, required this.onOpenPage});
  final LcQuestion question;
  final bool edit;
  final ValueChanged<String> onOpenPage;
  @override
  State<LcQuestionTile> createState() => _LcQuestionTileState();
}

class _LcQuestionTileState extends State<LcQuestionTile> {
  bool _open = false, _writing = false;
  late final _title = TextEditingController(text: widget.question.text);
  late final _notes = TextEditingController(text: widget.question.notes);
  final _notesFocus = FocusNode();
  Timer? _save;

  LcQuestion get q => context.read<WorkspaceController>().lcQuestions.where((x) => x.id == widget.question.id).firstOrNull ?? widget.question;

  @override
  void initState() {
    super.initState();
    _notesFocus.addListener(() {
      if (!_notesFocus.hasFocus && mounted) {
        _flush();
        setState(() => _writing = false);
      }
    });
  }

  @override
  void didUpdateWidget(LcQuestionTile old) {
    super.didUpdateWidget(old);
    if (_title.text != widget.question.text && _save == null) _title.text = widget.question.text;
    if (_notes.text != widget.question.notes && _save == null && !_notesFocus.hasFocus) _notes.text = widget.question.notes;
  }

  @override
  void dispose() {
    _flush();
    _title.dispose();
    _notes.dispose();
    _notesFocus.dispose();
    super.dispose();
  }

  /// Saves typing a moment after it stops.
  void _changed() {
    _save?.cancel();
    _save = Timer(const Duration(milliseconds: 600), _flush);
  }

  void _flush() {
    final pending = _save;
    _save = null;
    if (pending == null) return;
    pending.cancel();
    final current = q;
    final text = _title.text.trim().isEmpty ? current.text : _title.text.trim();
    if (text == current.text && _notes.text == current.notes) return;
    unawaited(context.read<LcController>().saveQuestion(current.copyWith(text: text, notes: _notes.text)));
  }

  Future<void> _save2(LcQuestion next) => lcRun(context, () => context.read<LcController>().saveQuestion(next));

  void _toggleResolved() {
    final current = q;
    _flush();
    unawaited(_save2(current.copyWith(status: current.open ? LcQuestionStatus.resolved : LcQuestionStatus.open)));
    if (current.open) lcSay(context, LcText.read(context)('Resolved'));
  }

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final t = LcText.of(context);
    final p = context.palette;
    final question = widget.question;
    final from = w.lcPage(question.page);
    final answers = {for (final id in question.answerPages) ?w.lcPage(id), for (final m in RegExp(r'\[\[([^\]]+)\]\]').allMatches(question.notes)) ?w.lcPageByTitle(m[1]!.trim())}.toList();
    final edit = widget.edit;
    final header = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tooltip(
          message: question.open ? t('Mark resolved') : t('Open again'),
          child: InkResponse(
            onTap: edit ? _toggleResolved : null,
            radius: 18,
            child: Padding(
              padding: const EdgeInsets.only(top: 1),
              child: Icon(question.open ? LcIcons.quiz : LcIcons.success, color: question.open ? p.warning[1] : p.success[1], size: 20),
            ),
          ),
        ),
        const SizedBox(width: K.s12),
        Expanded(
          child: _open && edit
              ? TextField(
                  controller: _title,
                  maxLines: null,
                  style: TextStyle(color: p.ink, fontWeight: FontWeight.w800, fontSize: 16),
                  decoration: const InputDecoration(isDense: true, border: InputBorder.none, contentPadding: EdgeInsets.zero),
                  onChanged: (_) => _changed(),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) {
                    _flush();
                    _notesFocus.requestFocus();
                    setState(() => _writing = true);
                  },
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      question.text,
                      style: TextStyle(color: p.ink, fontWeight: _open ? FontWeight.w800 : FontWeight.w600, fontSize: _open ? 16 : 14, decoration: question.open ? null : TextDecoration.lineThrough),
                    ),
                    if (!_open && (answers.isNotEmpty || question.notes.isNotEmpty))
                      Text(
                        [
                          if (question.notes.isNotEmpty) t('notes'),
                          if (answers.isNotEmpty) t('answered in {p}', {'p': answers.map((a) => a.title).join(', ')}),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: answers.isEmpty ? p.mute : p.success[1]),
                      ),
                  ],
                ),
        ),
        if (question.ai) Icon(Icons.auto_awesome_outlined, size: 16, color: p.gradients[2][1]),
        Icon(_open ? LcIcons.chevronUp : LcIcons.chevronDown, color: p.mute, size: 20),
      ],
    );

    final body = !_open
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: K.s12),
              if (from != null)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: InkWell(
                    onTap: () => widget.onOpenPage(from.id),
                    child: Text(
                      t('Asked on {p}', {'p': from.title}),
                      style: TextStyle(fontSize: 12, color: p.mute, decoration: TextDecoration.underline),
                    ),
                  ),
                ),
              const SizedBox(height: K.s6),
              Text(
                t('MY THINKING'),
                style: TextStyle(color: p.mute, fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6),
              ),
              const SizedBox(height: 4),
              if (edit && (_writing || question.notes.isEmpty))
                LcLinkingField(
                  controller: _notes,
                  focusNode: _notesFocus,
                  autofocus: _writing,
                  preferTrack: question.track,
                  hint: t('What do you think the answer is? Type [[ to link a page. Enter saves, Shift+Enter new line.'),
                  onTap: () => setState(() => _writing = true),
                  onChanged: _changed,
                  onSubmit: () {
                    _changed();
                    _flush();
                    _notesFocus.unfocus();
                    setState(() => _writing = false);
                    lcSay(context, t('Saved'));
                  },
                )
              else
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: edit
                      ? () {
                          setState(() => _writing = true);
                          WidgetsBinding.instance.addPostFrameCallback((_) => _notesFocus.requestFocus());
                        }
                      : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: question.notes.isEmpty
                        ? Text(t('No notes yet.'), style: TextStyle(color: p.mute, fontSize: 13))
                        : LcRichText(
                            question.notes,
                            style: TextStyle(color: p.ink, fontSize: 14.5, height: 1.5),
                            onLink: (title) {
                              final target = w.lcPageByTitle(title);
                              if (target != null) widget.onOpenPage(target.id);
                            },
                          ),
                  ),
                ),
              if (edit) ...[
                const SizedBox(height: K.s12),
                Row(
                  children: [
                    FilledButton.tonalIcon(
                      onPressed: _toggleResolved,
                      icon: Icon(question.open ? Icons.check_rounded : LcIcons.undo, size: 18),
                      label: Text(question.open ? t('Resolve') : t('Open again')),
                    ),
                    const Spacer(),
                    IconButton(
                      tooltip: t('Delete question'),
                      icon: Icon(LcIcons.delete, color: p.error[1], size: 20),
                      onPressed: () async {
                        final ok = await lcConfirm(context, icon: LcIcons.delete, label: t('Delete question'), title: t('Delete this question?'), message: question.text, confirmLabel: t('Delete'));
                        if (ok && context.mounted) await lcRun(context, () => context.read<LcController>().deleteQuestion(q));
                      },
                    ),
                  ],
                ),
              ],
            ],
          );

    return Padding(
      padding: const EdgeInsets.only(bottom: K.s6),
      child: Soft(
        padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: K.s12),
        radius: K.rInput,
        label: question.text,
        onTap: _open ? null : () => setState(() => _open = true),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_open)
              InkWell(
                onTap: () {
                  _flush();
                  setState(() {
                    _open = false;
                    _writing = false;
                  });
                },
                child: header,
              )
            else
              header,
            ?body,
          ],
        ),
      ),
    );
  }
}

/// A multi-line field where `[[` closes itself and lists matching pages as
/// you type; Enter or Tab picks the highlighted one, arrows move.
class LcLinkingField extends StatefulWidget {
  const LcLinkingField({super.key, required this.controller, required this.focusNode, required this.onChanged, this.hint = '', this.autofocus = false, this.preferTrack, this.onTap, this.onSubmit});
  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onChanged;
  final VoidCallback? onTap;

  /// Enter (without Shift, no page list open): done writing.
  final VoidCallback? onSubmit;
  final String hint;
  final bool autofocus;
  final String? preferTrack;
  @override
  State<LcLinkingField> createState() => _LcLinkingFieldState();
}

class _LcLinkingFieldState extends State<LcLinkingField> {
  int _index = 0;

  /// The open `[[…` before the cursor: where it starts and what is typed.
  (int, String)? _open() {
    final c = widget.controller;
    final at = c.selection.baseOffset;
    if (at < 0 || !c.selection.isCollapsed) return null;
    final before = c.text.substring(0, at);
    final start = before.lastIndexOf('[[');
    if (start < 0) return null;
    final typed = before.substring(start + 2);
    if (typed.contains(']') || typed.contains('\n')) return null;
    return (start, typed);
  }

  List<LcPage> _matches(WorkspaceController w) {
    final open = _open();
    if (open == null) return const [];
    final q = normalize(open.$2.trim());
    final list = w.lcPages.where((x) => q.isEmpty || normalize(x.title).contains(q)).toList()
      ..sort((a, b) {
        final pa = a.track == widget.preferTrack ? 0 : 1, pb = b.track == widget.preferTrack ? 0 : 1;
        if (pa != pb) return pa.compareTo(pb);
        final sa = normalize(a.title).startsWith(q) ? 0 : 1, sb = normalize(b.title).startsWith(q) ? 0 : 1;
        return sa != sb ? sa.compareTo(sb) : a.title.length.compareTo(b.title.length);
      });
    return list.take(30).toList();
  }

  void _pick(LcPage page) {
    final c = widget.controller;
    final open = _open();
    if (open == null) return;
    final at = c.selection.baseOffset;
    var rest = c.text.substring(at);
    if (rest.startsWith(']]')) rest = rest.substring(2);
    final head = '${c.text.substring(0, open.$1)}[[${page.title}]]';
    c.value = TextEditingValue(
      text: head + rest,
      selection: TextSelection.collapsed(offset: head.length),
    );
    _index = 0;
    widget.onChanged();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final w = context.watch<WorkspaceController>();
    final p = context.palette;
    final t = LcText.of(context);
    final matches = _matches(w);
    if (_index >= matches.length) _index = 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Focus(
          canRequestFocus: false,
          skipTraversal: true,
          onKeyEvent: (node, e) {
            if (e is KeyDownEvent && matches.isNotEmpty) {
              final k = e.logicalKey;
              if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowUp) {
                setState(() => _index = (_index + (k == LogicalKeyboardKey.arrowDown ? 1 : -1)).clamp(0, matches.length - 1));
                return KeyEventResult.handled;
              }
              if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter || k == LogicalKeyboardKey.tab) {
                _pick(matches[_index]);
                return KeyEventResult.handled;
              }
              if (k == LogicalKeyboardKey.escape) {
                // Step out of the link: past the closing ]].
                final c = widget.controller;
                final at = c.text.indexOf(']]', c.selection.baseOffset);
                if (at >= 0) c.selection = TextSelection.collapsed(offset: at + 2);
                setState(() {});
                return KeyEventResult.handled;
              }
            }
            if (e is KeyDownEvent &&
                widget.onSubmit != null &&
                matches.isEmpty &&
                (e.logicalKey == LogicalKeyboardKey.enter || e.logicalKey == LogicalKeyboardKey.numpadEnter) &&
                !HardwareKeyboard.instance.isShiftPressed) {
              widget.onSubmit!();
              return KeyEventResult.handled;
            }
            if (lcAutoPair(widget.controller, e)) {
              widget.onChanged();
              setState(() {});
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: TextField(
            controller: widget.controller,
            focusNode: widget.focusNode,
            autofocus: widget.autofocus,
            minLines: 3,
            maxLines: null,
            style: TextStyle(color: p.ink, fontSize: 14.5, height: 1.5),
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: p.field,
              hintText: widget.hint,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide.none),
            ),
            onTap: () {
              widget.onTap?.call();
              setState(() {});
            },
            onChanged: (_) {
              widget.onChanged();
              setState(() => _index = 0);
            },
          ),
        ),
        if (_open() != null)
          Container(
            margin: const EdgeInsets.only(top: 4),
            constraints: const BoxConstraints(maxHeight: 5 * 40),
            decoration: BoxDecoration(color: p.surface, borderRadius: BorderRadius.circular(10), boxShadow: K.shadow(p)),
            child: matches.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(K.s12),
                    child: Text(t('No page matches.'), style: TextStyle(color: p.mute, fontSize: 13)),
                  )
                : Material(
                    type: MaterialType.transparency,
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: matches.length,
                      itemBuilder: (context, i) {
                        final x = matches[i];
                        return InkWell(
                          onTap: () => _pick(x),
                          child: Container(
                            height: 40,
                            color: i == _index ? p.field : null,
                            padding: const EdgeInsets.symmetric(horizontal: K.s12),
                            child: Row(
                              children: [
                                Icon(LcIcons.notes, size: 16, color: p.mute),
                                const SizedBox(width: K.s12),
                                Expanded(
                                  child: Text(
                                    x.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.ink, fontSize: 14),
                                  ),
                                ),
                                Flexible(
                                  child: Text(
                                    w.lcTrack(x.track)?.name ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.mute, fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
          ),
      ],
    );
  }
}

/// Moves a page into [module] (null: the space's "Other pages"), before
/// [before] when given.
Future<void> lcMovePageTo(BuildContext context, LcPage page, {required String? track, required String? module, LcPage? before}) async {
  final lc = context.read<LcController>();
  final t = LcText.read(context);
  if (before?.id == page.id) return;
  final moved = page.module != module || page.track != track;
  final ok = await lcRun(context, () async {
    if (moved) await lc.movePage(page, track: track, module: module);
    final w = lc.workspace;
    final list = w.lcPagesOf(track, module: module).where((x) => module != null || x.module == null).where((x) => x.id != page.id).toList();
    final at = before == null ? list.length : list.indexWhere((x) => x.id == before.id);
    list.insert(at < 0 ? list.length : at, w.lcPage(page.id) ?? page);
    await lc.reorderPages(list);
  });
  if (ok && moved && context.mounted) {
    final name = module == null ? t('Other pages') : (lc.workspace.lcModule(module)?.name ?? '');
    lcSay(context, t('{p} moved to {m}', {'p': page.title, 'm': name}));
  }
}

/// A drop target for dragged pages; glows while a page hovers over it.
class LcPageDropTarget extends StatelessWidget {
  const LcPageDropTarget({super.key, required this.child, required this.onDrop, this.enabled = true});
  final Widget child;
  final ValueChanged<LcPage> onDrop;
  final bool enabled;
  @override
  Widget build(BuildContext context) {
    if (!enabled) return child;
    final p = context.palette;
    return DragTarget<LcPage>(
      onAcceptWithDetails: (d) => onDrop(d.data),
      builder: (context, hovering, _) => AnimatedContainer(
        duration: K.press,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(K.rCard),
          border: Border.all(color: hovering.isNotEmpty ? p.gradients[1][1] : Colors.transparent, width: 2),
        ),
        child: child,
      ),
    );
  }
}

/// A list of pages that pages can be dropped into (and between).
class LcPageDropZone extends StatelessWidget {
  const LcPageDropZone({super.key, required this.enabled, required this.track, required this.module, required this.pages, required this.builder, this.emptyHint});
  final bool enabled;
  final String? track, module, emptyHint;
  final List<LcPage> pages;
  final Widget Function(LcPage page) builder;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    if (!enabled) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (pages.isEmpty && emptyHint != null) Text(emptyHint!, style: TextStyle(color: p.mute, fontSize: 13)),
          for (final x in pages) builder(x),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final x in pages)
          DragTarget<LcPage>(
            onWillAcceptWithDetails: (d) => d.data.id != x.id,
            onAcceptWithDetails: (d) => lcMovePageTo(context, d.data, track: track, module: module, before: x),
            builder: (context, hovering, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Where the page will land.
                AnimatedContainer(
                  duration: K.press,
                  height: hovering.isNotEmpty ? 4 : 0,
                  margin: EdgeInsets.only(bottom: hovering.isNotEmpty ? 4 : 0),
                  decoration: BoxDecoration(color: p.gradients[1][1], borderRadius: BorderRadius.circular(2)),
                ),
                builder(x),
              ],
            ),
          ),
        DragTarget<LcPage>(
          onAcceptWithDetails: (d) => lcMovePageTo(context, d.data, track: track, module: module),
          builder: (context, hovering, _) => AnimatedContainer(
            duration: K.press,
            constraints: BoxConstraints(minHeight: pages.isEmpty ? 46 : 18),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hovering.isNotEmpty ? p.gradients[1][0].withAlpha(60) : Colors.transparent,
              borderRadius: BorderRadius.circular(K.rInput),
              border: pages.isEmpty || hovering.isNotEmpty ? Border.all(color: hovering.isNotEmpty ? p.gradients[1][1] : p.line) : null,
            ),
            child: pages.isEmpty && emptyHint != null
                ? Padding(
                    padding: const EdgeInsets.all(K.s12),
                    child: Text(emptyHint!, style: TextStyle(color: p.mute, fontSize: 13)),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

/// What you hold while dragging a page.
class _PageDragPill extends StatelessWidget {
  const _PageDragPill({required this.title});
  final String title;
  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Material(
      type: MaterialType.transparency,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 280),
        padding: const EdgeInsets.symmetric(horizontal: K.s14, vertical: 10),
        decoration: BoxDecoration(
          color: p.surface,
          borderRadius: BorderRadius.circular(K.rInput),
          border: Border.all(color: p.gradients[1][1], width: 1.5),
          boxShadow: K.shadow(p),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(LcIcons.notes, size: 18, color: p.gradients[1][1]),
            const SizedBox(width: K.s6),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontWeight: FontWeight.w700, color: p.ink, fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
