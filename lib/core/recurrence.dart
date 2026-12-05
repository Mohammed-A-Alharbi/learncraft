import 'package:intl/intl.dart';

enum RepeatFrequency { none, daily, weekly, monthly, yearly }

/// How a monthly series picks its day.
enum MonthlyMode {
  /// A fixed day number, e.g. the 1st or the 15th. Months without that day
  /// (e.g. the 31st in April) are skipped.
  day,

  /// The nth weekday, e.g. the first Friday or the last Sunday.
  weekday,

  /// The last day of every month.
  lastDay,
}

const weekdayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _ordinalWords = {1: 'first', 2: 'second', 3: 'third', 4: 'fourth', -1: 'last'};

String ordinalDay(int n) {
  final suffix = (n % 100 >= 11 && n % 100 <= 13)
      ? 'th'
      : switch (n % 10) {
          1 => 'st',
          2 => 'nd',
          3 => 'rd',
          _ => 'th',
        };
  return '$n$suffix';
}

/// A repeat rule shared by Calendar events and Reminders. Stored inside the
/// item's JSON payload, so new options need no database change; fields an
/// older app does not know are ignored by it.
class RepeatRule {
  const RepeatRule({
    this.frequency = RepeatFrequency.none,
    this.interval = 1,
    this.weekdays = const [],
    this.until,
    this.count,
    this.monthlyMode = MonthlyMode.day,
    this.monthDay,
    this.nth,
    this.nthWeekday,
  });
  final RepeatFrequency frequency;
  final int interval;

  /// Weekly: ISO weekdays (1 = Monday). Empty means the start's weekday.
  final List<int> weekdays;

  /// Inclusive local calendar date, not the end of each occurrence.
  final DateTime? until;

  /// Stop after this many occurrences (counted from the series start).
  final int? count;

  final MonthlyMode monthlyMode;

  /// Monthly by day: 1-31. Null means the start's day of month.
  final int? monthDay;

  /// Monthly by weekday: 1-4 or -1 (last), and the ISO weekday.
  final int? nth, nthWeekday;

  bool get repeats => frequency != RepeatFrequency.none;

  Map<String, dynamic> toJson() => {
    'frequency': frequency.name,
    'interval': interval,
    'weekdays': weekdays,
    'until': until == null ? null : '${until!.year.toString().padLeft(4, '0')}-${until!.month.toString().padLeft(2, '0')}-${until!.day.toString().padLeft(2, '0')}',
    if (count != null) 'count': count,
    if (frequency == RepeatFrequency.monthly) ...{
      'monthly_mode': monthlyMode.name,
      if (monthDay != null) 'month_day': monthDay,
      if (nth != null) 'nth': nth,
      if (nthWeekday != null) 'nth_weekday': nthWeekday,
    },
  };

  factory RepeatRule.fromJson(Map<String, dynamic> json) {
    int? intIn(Object? v, int min, int max) {
      final n = (v as num?)?.toInt();
      return n == null || n < min || n > max ? null : n;
    }

    final nth = (json['nth'] as num?)?.toInt();
    return RepeatRule(
      frequency: RepeatFrequency.values.where((f) => f.name == json['frequency']).firstOrNull ?? RepeatFrequency.none,
      interval: ((json['interval'] as num?)?.toInt() ?? 1).clamp(1, 999),
      weekdays: (json['weekdays'] as List? ?? []).whereType<num>().map((n) => n.toInt()).where((n) => n >= 1 && n <= 7).toSet().toList()..sort(),
      until: DateTime.tryParse(json['until'] as String? ?? ''),
      count: intIn(json['count'], 1, 9999),
      monthlyMode: MonthlyMode.values.where((m) => m.name == json['monthly_mode']).firstOrNull ?? MonthlyMode.day,
      monthDay: intIn(json['month_day'], 1, 31),
      nth: nth == -1 || (nth != null && nth >= 1 && nth <= 4) ? nth : null,
      nthWeekday: intIn(json['nth_weekday'], 1, 7),
    );
  }

  /// Human summary, e.g. "Every month on the 1st · 12 times".
  String summaryFor(DateTime start) {
    if (!repeats) return 'Does not repeat';
    final every = interval == 1 ? 'Every' : 'Every $interval';
    final base = switch (frequency) {
      RepeatFrequency.daily => interval == 1 ? 'Every day' : '$every days',
      RepeatFrequency.weekly =>
        '${interval == 1 ? 'Every week' : '$every weeks'} on '
            '${(weekdays.isEmpty ? [start.weekday] : weekdays).map((d) => weekdayNames[d - 1].substring(0, 3)).join(', ')}',
      RepeatFrequency.monthly =>
        '${interval == 1 ? 'Every month' : '$every months'} on '
            '${switch (monthlyMode) {
              MonthlyMode.day => 'the ${ordinalDay(monthDay ?? start.day)}',
              MonthlyMode.lastDay => 'the last day',
              MonthlyMode.weekday => 'the ${_ordinalWords[nth ?? nthOfMonth(start)]} ${weekdayNames[(nthWeekday ?? start.weekday) - 1]}',
            }}',
      RepeatFrequency.yearly =>
        '${interval == 1 ? 'Every year' : '$every years'} on '
            '${DateFormat('d MMMM').format(start)}',
      RepeatFrequency.none => '',
    };
    final end = count != null
        ? ' · $count time${count == 1 ? '' : 's'}'
        : until != null
        ? ' · until ${DateFormat('d MMM yyyy').format(until!)}'
        : '';
    return '$base$end';
  }

  /// Summary without a start date (used where none is at hand).
  String get summary => summaryFor(DateTime(2001, 1, 1));
}

/// Which occurrence of its weekday [date] is in its month (1-4, or -1 for
/// the 5th, which is treated as "last").
int nthOfMonth(DateTime date) {
  final n = (date.day - 1) ~/ 7 + 1;
  return n >= 5 ? -1 : n;
}

DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);
int _daysIn(int year, int month) => DateTime(year, month + 1, 0).day;

/// Every occurrence of a series in order, as local date-times at the start's
/// time of day. Lazy and unbounded unless the rule has `until`/`count`, so
/// callers must stop iterating at their window's end. [from] lets series
/// without a count skip ahead instead of walking from the beginning.
Iterable<DateTime> seriesDates(DateTime start, RepeatRule rule, {DateTime? from}) sync* {
  if (!rule.repeats) {
    yield start;
    return;
  }
  final interval = rule.interval < 1 ? 1 : rule.interval;
  final until = rule.until == null ? null : _dayOnly(rule.until!);
  final skip = rule.count == null && from != null && from.isAfter(start);
  var emitted = 0;
  DateTime at(int y, int m, int d) => DateTime(y, m, d, start.hour, start.minute, start.second);
  // Returns false when the series has ended.
  bool open(DateTime d) => !(until != null && _dayOnly(d).isAfter(until)) && !(rule.count != null && emitted >= rule.count!);

  switch (rule.frequency) {
    case RepeatFrequency.daily:
      var i = 0;
      if (skip) {
        final days = _dayOnly(from).difference(_dayOnly(start)).inDays;
        i = (days ~/ interval - 1).clamp(0, 1 << 30) * interval;
      }
      for (; ; i += interval) {
        final d = at(start.year, start.month, start.day + i);
        if (!open(d)) return;
        yield d;
        emitted++;
      }
    case RepeatFrequency.weekly:
      // Copy before sorting: the rule's list may be unmodifiable.
      final days = [
        ...(rule.weekdays.isEmpty ? [start.weekday] : rule.weekdays),
      ]..sort();
      final monday = _dayOnly(start).subtract(Duration(days: start.weekday - 1));
      var w = 0;
      if (skip) {
        final weeks = _dayOnly(from).difference(monday).inDays ~/ 7;
        w = (weeks ~/ interval - 1).clamp(0, 1 << 30) * interval;
      }
      for (; ; w += interval) {
        for (final day in days) {
          final d = at(monday.year, monday.month, monday.day + w * 7 + day - 1);
          if (d.isBefore(start)) continue;
          if (!open(d)) return;
          yield d;
          emitted++;
        }
      }
    case RepeatFrequency.monthly:
      var k = 0;
      if (skip) {
        final months = (from.year - start.year) * 12 + from.month - start.month;
        k = (months ~/ interval - 1).clamp(0, 1 << 30) * interval;
      }
      // A rule that can never match (e.g. the 31st every 12 months from
      // a month that has 30 days) must not loop forever.
      var misses = 0;
      for (; ; k += interval) {
        final y = start.year + (start.month - 1 + k) ~/ 12;
        final m = (start.month - 1 + k) % 12 + 1;
        final days = _daysIn(y, m);
        int? day;
        switch (rule.monthlyMode) {
          case MonthlyMode.day:
            final want = rule.monthDay ?? start.day;
            day = want <= days ? want : null;
          case MonthlyMode.lastDay:
            day = days;
          case MonthlyMode.weekday:
            final weekday = rule.nthWeekday ?? start.weekday;
            final nth = rule.nth ?? nthOfMonth(start);
            if (nth == -1) {
              final last = DateTime(y, m, days);
              day = days - (last.weekday - weekday + 7) % 7;
            } else {
              final first = DateTime(y, m, 1).weekday;
              final d = 1 + (weekday - first + 7) % 7 + (nth - 1) * 7;
              day = d <= days ? d : null;
            }
        }
        if (day == null) {
          if (++misses > 48) return;
          continue;
        }
        misses = 0;
        final d = at(y, m, day);
        if (d.isBefore(start)) continue;
        if (!open(d)) return;
        yield d;
        emitted++;
      }
    case RepeatFrequency.yearly:
      var k = 0;
      if (skip) {
        k = ((from.year - start.year) ~/ interval - 1).clamp(0, 1 << 30) * interval;
      }
      var misses = 0;
      for (; ; k += interval) {
        final d = at(start.year + k, start.month, start.day);
        // 29 February only exists in leap years; other years are skipped.
        if (d.month != start.month) {
          if (++misses > 400) return;
          continue;
        }
        misses = 0;
        if (!open(d)) return;
        yield d;
        emitted++;
      }
    case RepeatFrequency.none:
      yield start;
  }
}
