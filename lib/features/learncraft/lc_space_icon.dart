import 'package:flutter/material.dart';

import '../../ui/design/design.dart';
import '../../ui/icons/space_icons.dart';
import '../calendar/calendar_fields.dart' show SoftPill;
import 'lc_models.dart';
import 'lc_sheets.dart';
import 'lc_text.dart';

/// A space's icon on a tinted square: its chosen icon, or its kind's icon.
class LcSpaceBadge extends StatelessWidget {
  const LcSpaceBadge({super.key, required this.track, this.size = 40});
  final LcTrack track;
  final double size;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: SpaceIcons.ready,
    builder: (context, _, _) {
      final p = context.palette;
      final g = p.gradients[track.tone];
      final icon = SpaceIcons.byName(track.icon);
      if (icon == null) return GradientChip(icon: lcTypeIcon(track.type), gradient: g, size: size);
      return Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(color: g[1].withAlpha(p.isDark ? 50 : 30), borderRadius: BorderRadius.circular(size / 4.5)),
        child: SpaceGlyph(icon, size: size * .52, color: p.isDark ? g[0] : g[1]),
      );
    },
  );
}

/// The small mark before a space's name in lists (sidebar): its icon in
/// the space's colour, or a coloured dot when it has none.
class LcSpaceMark extends StatelessWidget {
  const LcSpaceMark({super.key, required this.track, this.size = 17});
  final LcTrack track;
  final double size;
  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: SpaceIcons.ready,
    builder: (context, _, _) {
      final p = context.palette;
      final g = p.gradients[track.tone];
      final icon = SpaceIcons.byName(track.icon);
      final color = p.isDark ? g[0] : g[1];
      if (icon != null) return SpaceGlyph(icon, size: size, color: color);
      return SizedBox.square(
        dimension: size,
        child: Center(
          child: Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
      );
    },
  );
}

/// Topics offered as one-tap searches in the picker.
const _topics = [
  'math',
  'science',
  'chemistry',
  'biology',
  'physics',
  'code',
  'data',
  'language',
  'book',
  'writing',
  'art',
  'music',
  'business',
  'money',
  'health',
  'medical',
  'nature',
  'travel',
  'sport',
  'food',
  'law',
  'history',
  'school',
  'brain',
];

/// Lets the user search the icon library and pick one for a space.
/// Returns the icon's name, '' to remove the icon, or null when cancelled.
Future<String?> lcPickSpaceIcon(BuildContext context, {String current = '', int tone = 1}) async {
  await SpaceIcons.load();
  if (!context.mounted) return null;
  return lcSheet<String>(context, (_) => _IconPicker(current: current, tone: tone), maxWidth: 640);
}

class _IconPicker extends StatefulWidget {
  const _IconPicker({required this.current, required this.tone});
  final String current;
  final int tone;
  @override
  State<_IconPicker> createState() => _IconPickerState();
}

class _IconPickerState extends State<_IconPicker> {
  final _query = TextEditingController();
  List<SpaceIcon> _results = SpaceIcons.all;
  late String _hover = widget.current;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  void _search(String q) => setState(() => _results = SpaceIcons.search(q));

  void _topic(String topic) {
    _query.text = topic;
    _query.selection = TextSelection.collapsed(offset: topic.length);
    _search(topic);
  }

  @override
  Widget build(BuildContext context) {
    final t = LcText.of(context);
    final p = context.palette;
    final g = p.gradients[widget.tone];
    final accent = p.isDark ? g[0] : g[1];
    final shown = SpaceIcons.byName(_hover);
    final height = (MediaQuery.sizeOf(context).height * .5).clamp(240.0, 460.0);
    return LcSheetFrame(
      title: t('Space icon'),
      icon: LcIcons.course,
      enterSaves: false,
      children: [
        TextField(
          controller: _query,
          autofocus: true,
          onChanged: _search,
          onSubmitted: (_) {
            if (_results.isNotEmpty) Navigator.pop(context, _results.first.name);
          },
          decoration: lcInput(t('Search icons'), icon: LcIcons.search, hint: t('math, curve, music, heart…')),
        ),
        const SizedBox(height: K.s12),
        SizedBox(
          height: 34,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final topic in _topics)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: K.s6),
                  child: SoftPill(label: topic[0].toUpperCase() + topic.substring(1), tooltip: t('Search icons'), selected: _query.text.trim().toLowerCase() == topic, onTap: () => _topic(topic)),
                ),
            ],
          ),
        ),
        const SizedBox(height: K.s12),
        Row(
          children: [
            Expanded(
              child: Text(shown != null ? shown.label : t('{n} icons', {'n': _results.length}), style: TextStyle(color: p.mute, fontSize: 12.5)),
            ),
            if (widget.current.isNotEmpty) TextButton.icon(onPressed: () => Navigator.pop(context, ''), icon: const Icon(LcIcons.close, size: 16), label: Text(t('Remove icon'))),
          ],
        ),
        const SizedBox(height: K.s6),
        SizedBox(
          height: height,
          child: _results.isEmpty
              ? Center(
                  child: Text(t('No icons match. Try another word.'), style: TextStyle(color: p.mute)),
                )
              : GridView.builder(
                  gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 52, mainAxisSpacing: 4, crossAxisSpacing: 4),
                  itemCount: _results.length,
                  itemBuilder: (context, i) {
                    final icon = _results[i];
                    final on = icon.name == widget.current;
                    return Tooltip(
                      message: icon.label,
                      waitDuration: const Duration(milliseconds: 400),
                      child: Material(
                        color: on ? accent.withAlpha(40) : Colors.transparent,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(K.rTile),
                          side: BorderSide(color: on ? accent : Colors.transparent, width: 1.5),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(K.rTile),
                          onTap: () => Navigator.pop(context, icon.name),
                          onHover: (h) {
                            if (h) setState(() => _hover = icon.name);
                          },
                          child: Center(child: SpaceGlyph(icon, size: 24, color: on ? accent : p.ink)),
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: K.s6),
        Text(t('Icons by Lucide (ISC licence).'), style: TextStyle(color: p.mute, fontSize: 11.5)),
      ],
    );
  }
}
