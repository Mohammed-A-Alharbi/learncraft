import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/workspace_controller.dart';
import '../../ui/design/design.dart';
import 'lc_controller.dart';
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_store.dart';
import 'lc_sidebar.dart' show LcSidePrefs, lcSideChanged, lcTogglePin;
import 'lc_space_icon.dart';
import 'lc_text.dart';

/// The context menu of a space, the same wherever the space is shown
/// (sidebar, library, space header). [at] is the pointer position, null
/// for a touch long press. See ContextMenuRegion.
Future<void> lcSpaceMenu(BuildContext context, LcTrack track, Offset? at, {required VoidCallback onOpen, VoidCallback? onDeleted}) async {
  final t = LcText.read(context);
  final lc = context.read<LcController>();
  final edit = lc.authoring;
  final choice = await showContextMenu(
    context,
    at: at,
    title: track.name,
    items: [
      LcMenuItem('open', t('Open'), icon: LcIcons.forward),
      if (edit) ...[
        LcMenuItem('edit', t('Edit space…'), icon: LcIcons.edit),
        LcMenuItem('icon', t('Change icon…'), icon: LcIcons.search),
        LcMenuItem('tags', track.tags.isEmpty ? t('Add tags…') : t('Tags…'), icon: LcIcons.tag),
        LcMenuItem('page', t('New page here'), icon: LcIcons.add),
        LcMenuItem('canvas', t('New canvas here'), icon: Icons.gesture_rounded),
        const LcMenuItem.divider(),
        LcMenuItem('up', t('Move up'), icon: LcIcons.chevronUp),
        LcMenuItem('down', t('Move down'), icon: LcIcons.chevronDown),
        LcMenuItem('heading', t('Add a heading above'), icon: Icons.title_rounded),
        LcMenuItem('line', t('Add a divider above'), icon: Icons.horizontal_rule_rounded),
        LcMenuItem.header(t('Move to')),
        for (final s in LcTrackStatus.values) LcMenuItem('status:${s.name}', lcStatusName(t, s), icon: lcStatusIcon(s), checked: s == track.status, enabled: s != track.status),
        const LcMenuItem.divider(),
        LcMenuItem('delete', t('Delete space…'), icon: LcIcons.delete, destructive: true),
      ],
    ],
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'open':
      onOpen();
    case 'edit':
      await lcEditTrack(context, track: track);
    case 'icon':
      final picked = await lcPickSpaceIcon(context, current: track.icon, tone: track.tone);
      if (picked != null && context.mounted) await lcRun(context, () => lc.saveTrack(track.copyWith(icon: picked)));
    case 'tags':
      await lcEditSpaceTags(context, track);
    case 'page':
      if (await lcRun(context, () => lc.createPage(title: lcFreeTitle(context, t('Untitled')), track: track.id))) onOpen();
    case 'canvas':
      if (await lcRun(context, () => lc.createPage(title: lcFreeTitle(context, t('Canvas')), track: track.id, canvas: true))) onOpen();
    case 'up' || 'down' || 'heading' || 'line':
      // Hand-made order only shows in "Your order".
      final prefs = LcSidePrefs(context.read<WorkspaceController>());
      if (prefs.sort != 'manual') {
        prefs.sort = 'manual';
        lcSideChanged.value++;
      }
      if (choice == 'up' || choice == 'down') {
        await lcRun(context, () => lc.nudgeSide(track, choice == 'up' ? -1 : 1));
      } else if (choice == 'line') {
        await lcRun(context, () => lc.addMark(LcMarkKind.line, status: track.status, before: track));
      } else {
        final title = await lcPrompt(context, title: t('New heading'), label: t('Heading'), icon: Icons.title_rounded);
        if (title != null && title.trim().isNotEmpty && context.mounted) await lcRun(context, () => lc.addMark(LcMarkKind.heading, title: title, status: track.status, before: track));
      }
    case 'delete':
      final ok = await lcConfirm(
        context,
        icon: LcIcons.delete,
        label: t('Delete space'),
        title: t('Delete "{n}"?', {'n': track.name}),
        message: t('Its modules, pages, files, cards, questions and schedule are deleted. This can\'t be undone.'),
        confirmLabel: t('Delete'),
        cancelLabel: t('Cancel'),
        destructive: true,
      );
      if (ok && context.mounted && await lcRun(context, () => lc.deleteTrack(track))) onDeleted?.call();
    default:
      if (choice.startsWith('status:')) {
        final s = LcTrackStatus.values.byName(choice.substring(7));
        if (await lcRun(context, () => lc.saveTrack(track.copyWith(status: s))) && context.mounted) {
          lcSay(context, t('{name} moved to {group}', {'name': track.name, 'group': lcStatusName(t, s)}));
        }
      }
  }
}

/// The context menu of a page, the same wherever the page is listed.
Future<void> lcPageMenu(BuildContext context, LcPage page, Offset? at, {required VoidCallback onOpen, VoidCallback? onDeleted}) async {
  final t = LcText.read(context);
  final lc = context.read<LcController>();
  final w = context.read<WorkspaceController>();
  final edit = lc.authoring;
  final pinned = LcSidePrefs(w).pins.contains(page.id);
  final choice = await showContextMenu(
    context,
    at: at,
    title: page.title,
    items: [
      LcMenuItem('open', t('Open'), icon: LcIcons.forward),
      LcMenuItem('pin', pinned ? t('Unpin from sidebar') : t('Pin to sidebar'), icon: LcIcons.pin),
      LcMenuItem('link', t('Copy link'), icon: LcIcons.link, shortcut: '[[ ]]'),
      if (edit) ...[
        const LcMenuItem.divider(),
        LcMenuItem('rename', t('Rename…'), icon: LcIcons.edit),
        LcMenuItem.header(t('How well do I know it?')),
        for (final level in [3, 2, 1, 0]) LcMenuItem('confidence:$level', lcConfidenceName(t, level), icon: lcConfidenceIcon(level), checked: page.confidence == level),
        const LcMenuItem.divider(),
        LcMenuItem('delete', t('Delete page…'), icon: LcIcons.delete, destructive: true),
      ],
    ],
  );
  if (choice == null || !context.mounted) return;
  switch (choice) {
    case 'open':
      onOpen();
    case 'pin':
      lcTogglePin(w, page.id);
    case 'link':
      await Clipboard.setData(ClipboardData(text: '[[${page.title}]]'));
      if (context.mounted) lcSay(context, t('Link copied. Paste it in any page.'));
    case 'rename':
      final title = await lcPrompt(context, title: t('Rename page'), label: t('Title'), initial: page.title);
      if (title != null && context.mounted) await lcRun(context, () => lc.renamePage(page, title));
    case 'delete':
      final ok = await lcConfirm(
        context,
        icon: LcIcons.delete,
        label: t('Delete this page'),
        title: t('Delete this page?'),
        message: t('Its content, highlights and cards are deleted. This can\'t be undone.'),
        confirmLabel: t('Delete'),
        cancelLabel: t('Cancel'),
        destructive: true,
      );
      if (ok && context.mounted && await lcRun(context, () => lc.deletePage(page))) onDeleted?.call();
    default:
      if (choice.startsWith('confidence:')) {
        final level = int.parse(choice.substring(11));
        await lcRun(context, () => lc.savePageMeta(page.copyWith(confidence: level)));
      }
  }
}

/// A title not yet taken: "Untitled", "Untitled 2", ...
String lcFreeTitle(BuildContext context, String base) {
  final w = context.read<WorkspaceController>();
  var title = base;
  for (var n = 2; w.lcPageByTitle(title) != null; n++) {
    title = '$base $n';
  }
  return title;
}
