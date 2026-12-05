import 'package:flutter/foundation.dart';

import 'recurrence.dart';
import 'reminder_offset.dart';
import 'search_text.dart';

@immutable
class Entry {
  Entry({
    required this.id,
    required this.serviceId,
    required this.title,
    this.body = '',
    this.date,
    this.endDate,
    this.repeat = const RepeatRule(),
    this.reminderMinutes = const [],
    this.reminderOffsets = const [],
    this.tags = const [],
    this.done = false,
    required this.updatedAt,
    this.calendarId,
    this.allDay = false,
    this.extra = const {},
  });

  /// Normalized text for search (built once, on first search).
  late final String searchText = normalize([title, body, ...tags, ..._strings(extra)].join(' '));

  /// Keys holding ids, not words.
  static const _idKeys = {'list', 'task', 'reminder', 'note', 'id', 'data'};

  /// Every string inside [value], including nested lists and maps.
  static Iterable<String> _strings(Object? value, [String? key]) sync* {
    if (key != null && _idKeys.contains(key)) return;
    switch (value) {
      case String s:
        yield s;
      case Map m:
        for (final e in m.entries) {
          yield* _strings(e.value, e.key.toString());
        }
      case List l:
        for (final v in l) {
          yield* _strings(v);
        }
    }
  }

  final String id;
  final String serviceId;
  final String title;
  final String body;
  final DateTime? date;
  final DateTime? endDate;
  final RepeatRule repeat;
  final List<int> reminderMinutes;
  final List<ReminderOffset> reminderOffsets;
  List<ReminderOffset> get reminders => reminderOffsets.isNotEmpty ? reminderOffsets : reminderMinutes.map((n) => ReminderOffset(n, ReminderUnit.minutes)).toList();
  final List<String> tags;
  final bool done;

  /// Calendar events: which calendar they belong to (null = "My calendar").
  final String? calendarId;

  /// Calendar events that take whole days (e.g. imported holidays). [date]
  /// is local midnight and [endDate] the exclusive end day.
  final bool allDay;

  /// Service-specific attributes (e.g. Bugs & features: type, criticality,
  /// status). Plain JSON values; included in search.
  final Map<String, dynamic> extra;
  final DateTime updatedAt;
  Entry copyWith({bool? done, List<String>? tags, Map<String, dynamic>? extra}) => Entry(
    id: id,
    serviceId: serviceId,
    title: title,
    body: body,
    date: date,
    endDate: endDate,
    repeat: repeat,
    reminderMinutes: reminderMinutes,
    reminderOffsets: reminderOffsets,
    tags: tags ?? this.tags,
    done: done ?? this.done,
    updatedAt: DateTime.now().toUtc(),
    calendarId: calendarId,
    allDay: allDay,
    extra: extra ?? this.extra,
  );
  Map<String, dynamic> toJson() => {
    'id': id,
    'service_id': serviceId,
    'title': title,
    'body': body,
    'starts_at': date?.toUtc().toIso8601String(),
    'ends_at': endDate?.toUtc().toIso8601String(),
    'recurrence': repeat.toJson(),
    'reminder_minutes': reminderMinutes,
    'reminder_offsets': reminderOffsets.map((r) => r.toJson()).toList(),
    'tags': tags,
    'done': done,
    'updated_at': updatedAt.toUtc().toIso8601String(),
    if (calendarId != null) 'calendar_id': calendarId,
    if (allDay) 'all_day': true,
    if (extra.isNotEmpty) 'extra': extra,
  };
  factory Entry.fromJson(Map<String, dynamic> json) => Entry(
    id: json['id'] as String,
    serviceId: json['service_id'] as String,
    title: json['title'] as String,
    body: json['body'] as String? ?? '',
    date: DateTime.tryParse(json['starts_at'] as String? ?? '')?.toLocal(),
    endDate: DateTime.tryParse(json['ends_at'] as String? ?? '')?.toLocal(),
    repeat: RepeatRule.fromJson(Map<String, dynamic>.from(json['recurrence'] as Map? ?? {})),
    reminderMinutes: (json['reminder_minutes'] as List? ?? []).whereType<num>().map((n) => n.toInt()).where((n) => n >= 0 && n <= 525600).toSet().toList(),
    reminderOffsets: (json['reminder_offsets'] as List? ?? []).whereType<Map>().map((j) => ReminderOffset.fromJson(Map<String, dynamic>.from(j))).where((r) => r.isValid).toSet().toList(),
    tags: (json['tags'] as List? ?? []).whereType<String>().toList(),
    done: json['done'] as bool? ?? false,
    updatedAt: DateTime.tryParse(json['updated_at'] as String? ?? '') ?? DateTime.utc(2000),
    calendarId: json['calendar_id'] as String?,
    allDay: json['all_day'] as bool? ?? false,
    extra: json['extra'] is Map ? Map<String, dynamic>.from(json['extra'] as Map) : const {},
  );
}
