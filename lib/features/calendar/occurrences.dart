import '../../core/entry.dart';
import '../../core/recurrence.dart';

class EventOccurrence {
  const EventOccurrence(this.entry, this.start, this.end);
  final Entry entry;
  final DateTime start, end;
  String get id => '${entry.id}:${start.toUtc().millisecondsSinceEpoch}';
  bool overlaps(DateTime from, DateTime to) => start.isBefore(to) && (end == start ? !start.isBefore(from) : end.isAfter(from));
}

DateTime dayOnly(DateTime date) => DateTime(date.year, date.month, date.day);

/// Expands each dated entry's series within [from, to) only. Works for any
/// service (Calendar events, standalone Reminders). Rules are applied by
/// [seriesDates]: weekly weekdays, monthly by day / nth weekday / last day,
/// yearly, `until` and `count`.
List<EventOccurrence> occurrences(Iterable<Entry> entries, DateTime from, DateTime to) {
  final result = <EventOccurrence>[];
  for (final entry in entries) {
    final start = entry.date;
    if (start == null) continue;
    final duration = entry.endDate?.difference(start) ?? Duration.zero;
    if (duration.isNegative) continue;
    for (final at in seriesDates(start, entry.repeat, from: from.subtract(duration))) {
      if (!at.isBefore(to)) break;
      final occurrence = EventOccurrence(entry, at, at.add(duration));
      if (occurrence.overlaps(from, to)) result.add(occurrence);
    }
  }
  return result..sort((a, b) => a.start.compareTo(b.start));
}

/// The first occurrence strictly after [after], or null if the series ended.
DateTime? nextOccurrence(Entry entry, DateTime after) {
  final start = entry.date;
  if (start == null) return null;
  for (final at in seriesDates(start, entry.repeat, from: after)) {
    if (at.isAfter(after)) return at;
  }
  return null;
}
