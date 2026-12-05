import 'dart:convert';

/// JSON text with map keys sorted at every level, so equal content always
/// compares equal whatever order the keys arrived in.
String canonicalJson(Object? value) => jsonEncode(_sorted(value));
Object? _sorted(Object? value) => switch (value) {
  final Map<dynamic, dynamic> map => {for (final key in map.keys.map((k) => '$k').toList()..sort()) key: _sorted(map[key])},
  final List<dynamic> list => [for (final v in list) _sorted(v)],
  _ => value,
};

/// What a deleted record keeps: its kind only. Ids and versions stay so
/// other devices learn about the deletion; the content itself is gone.
Map<String, dynamic> tombstonePayload(Map<String, dynamic> payload) => {if (payload['kind'] != null) 'kind': payload['kind']};

class SyncRecord {
  const SyncRecord({required this.service, required this.id, required this.payload, this.version = 0, this.deleted = false, this.dirty = false, this.mutation = '', this.conflict});
  final String service, id, mutation;
  final Map<String, dynamic> payload;
  final int version;
  final bool deleted, dirty;
  final Map<String, dynamic>? conflict;
  String get key => '$service/$id';
  SyncRecord copy({Map<String, dynamic>? payload, int? version, bool? deleted, bool? dirty, String? mutation, Map<String, dynamic>? conflict, bool clearConflict = false}) => SyncRecord(
    service: service,
    id: id,
    payload: payload ?? this.payload,
    version: version ?? this.version,
    deleted: deleted ?? this.deleted,
    dirty: dirty ?? this.dirty,
    mutation: mutation ?? this.mutation,
    conflict: clearConflict ? null : conflict ?? this.conflict,
  );
  Map<String, dynamic> toJson() => {
    'service_id': service,
    'record_id': id,
    'payload': payload,
    'version': version,
    'is_deleted': deleted,
    'dirty': dirty,
    'mutation_id': mutation,
    'conflict': conflict,
  };
  factory SyncRecord.fromJson(Map<String, dynamic> j) => SyncRecord(
    service: j['service_id'] as String,
    id: j['record_id'] as String,
    payload: Map<String, dynamic>.from(j['payload'] as Map),
    version: (j['version'] as num?)?.toInt() ?? 0,
    deleted: j['is_deleted'] as bool? ?? false,
    dirty: j['dirty'] as bool? ?? false,
    mutation: j['mutation_id'] as String? ?? '',
    conflict: j['conflict'] == null ? null : Map<String, dynamic>.from(j['conflict'] as Map),
  );
}
