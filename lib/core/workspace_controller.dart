import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../data/sync_record.dart';
import '../vault/vault_fs.dart';
import 'activity.dart';
import 'entry.dart';
import 'search_text.dart';

/// The service id every LearnCraft record carries (kept stable: packages,
/// backups and older vaults rely on it).
const workspaceService = 'learncraft';

/// Every LearnCraft item (spaces, modules, page details, questions, …) as
/// one JSON file in the vault, grouped in a folder per kind:
///
/// ```
/// <vault>/spaces/<id>.json      {"id": "track:…", "kind": "lctrack", "data": {…}}
/// <vault>/pages/<id>.json       page details (title, tags, links)
/// <vault>/content/<id>.json     page blocks (written by LcLocal, not here)
/// ```
///
/// All items are kept in memory (they are small); a save updates memory at
/// once and writes just that item's file. Edits made by other programs or a
/// sync tool are read back in when the platform reports them.
class WorkspaceController extends ChangeNotifier with WidgetsBindingObserver {
  WorkspaceController(this.preferences, VaultFs? vault) : vault = vault ?? MemoryVaultFs() {
    _changes = this.vault.externalChanges.listen(_externalChange);
    WidgetsBinding.instance.addObserver(this);
  }

  final SharedPreferences preferences;
  final VaultFs vault;
  StreamSubscription<String>? _changes;
  bool _disposed = false;

  /// Folder per payload kind. Never rename one: vaults on disk use them.
  static const kindFolders = {
    'lctrack': 'spaces',
    'lcmodule': 'modules',
    'lcpage': 'pages',
    'lccard': 'cards',
    'lcquestion': 'questions',
    'lcsource': 'sources',
    'lcstudy': 'study',
    'lcplugin': 'plugins',
    'lcsettings': 'settings',
    'lcmark': 'sidebar',
    'entry': 'schedule',
    'tag': 'tags',
  };
  static const otherFolder = 'records';
  static final _folderKinds = {for (final e in kindFolders.entries) e.value: e.key};

  /// Vault path of a record's file.
  static String pathOf(String id, String? kind) {
    final folder = kindFolders[kind] ?? otherFolder;
    // "page:1234" is stored as pages/1234.json; the full id is in the file.
    final short = id.replaceFirst(RegExp(r'^[a-z]+:'), '');
    return '$folder/${vaultSafeName(short.isEmpty ? id : short)}.json';
  }

  List<SyncRecord> _records = [];
  final Map<String, String> _paths = {}; // record id → file path

  /// Changes whenever the records do (they are replaced, never edited in
  /// place): derived values cache on it.
  int get revision => _revision;
  int _revision = 0;
  List<Entry> _entries = [];
  List<String> _tags = [];

  List<Entry> get entries => List.unmodifiable(_entries);
  List<String> get tags => List.unmodifiable(_tags);
  List<SyncRecord> get records => List.unmodifiable(_records);

  bool loading = true, saving = false;
  String? error;

  /// Vault paths changed by another program (after the records reloaded):
  /// LearnCraft drops page content it had read from them.
  Stream<Set<String>> get externalChanges => _external.stream;
  final _external = StreamController<Set<String>>.broadcast();

  final Map<String, Object?> _memo = {};
  List<SyncRecord>? _memoFor;

  /// A value derived from the records, rebuilt only when they change.
  T memo<T>(String key, T Function() build) {
    if (!identical(_memoFor, _records)) {
      _memo.clear();
      _memoFor = _records;
    }
    return (_memo[key] ??= build()) as T;
  }

  List<SyncRecord> recordsFor(String service) => _records.where((r) => r.service == service && !r.deleted).toList();

  /// Every record in the vault (file cleanup reads these).
  Future<List<SyncRecord>> recordsOnDevice(String service) async => recordsFor(service);

  // -------------------------------------------------------------------------
  // Loading
  // -------------------------------------------------------------------------

  /// Reads every item file in the vault.
  Future<void> refresh() async {
    if (_disposed) return;
    loading = true;
    error = null;
    notifyListeners();
    try {
      await _loadAll();
    } catch (e) {
      error = 'Could not read the vault. $e';
    } finally {
      loading = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _loadAll() async {
    final found = <String, SyncRecord>{};
    final paths = <String, String>{};
    final folders = [...kindFolders.values, otherFolder];
    await Future.wait([
      for (final folder in folders)
        () async {
          for (final entry in await vault.list(folder)) {
            if (entry.isDir || !entry.name.endsWith('.json')) continue;
            final path = '$folder/${entry.name}';
            final record = _parse(path, await vault.readJson(path));
            if (record == null) continue;
            found[record.id] = record;
            paths[record.id] = path;
          }
        }(),
    ]);
    if (_disposed) return;
    _paths
      ..clear()
      ..addAll(paths);
    _setRecords(found.values.toList());
  }

  /// A record from one file; null when the file is damaged.
  SyncRecord? _parse(String path, Map<String, dynamic>? json) {
    if (json == null) return null;
    final folder = path.split('/').first;
    final payload = Map<String, dynamic>.from(json)..remove('id');
    payload['kind'] ??= _folderKinds[folder];
    if (payload['kind'] is! String) return null;
    final name = path.split('/').last;
    final id = json['id'] is String && (json['id'] as String).isNotEmpty ? json['id'] as String : vaultUnsafeName(name.substring(0, name.length - 5));
    return SyncRecord(service: workspaceService, id: id, payload: payload);
  }

  void _setRecords(List<SyncRecord> rows) {
    _records = rows;
    _revision++;
    final entries = <Entry>[];
    for (final r in rows) {
      if (r.payload['kind'] != 'entry' || r.payload['data'] is! Map) continue;
      try {
        entries.add(Entry.fromJson(Map<String, dynamic>.from(r.payload['data'] as Map)));
      } catch (_) {
        // One damaged item never breaks the rest.
      }
    }
    _entries = entries..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    final byKey = <String, String>{};
    for (final t in [
      for (final r in rows)
        if (r.payload['kind'] == 'tag' && r.payload['name'] is String) r.payload['name'] as String,
      ..._entries.expand((e) => e.tags),
      for (final r in rows)
        if (r.payload['kind'] == 'lctrack')
          if (r.payload['data'] case {'tags': final List tags})
            for (final t in tags)
              if (t is String && t.trim().isNotEmpty) t.trim(),
      for (final r in rows)
        if (r.payload['kind'] == 'lcpage')
          if ((r.payload['data'] as Map?)?['tags'] case final List tags)
            for (final t in tags)
              if (t is String && t.trim().isNotEmpty) t.trim(),
    ]) {
      byKey.putIfAbsent(t.toLowerCase(), () => t);
    }
    _tags = byKey.values.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (!_disposed) notifyListeners();
  }

  // -------------------------------------------------------------------------
  // Changes from outside the app
  // -------------------------------------------------------------------------

  final Set<String> _pendingExternal = {};
  Timer? _externalTimer;

  void _externalChange(String path) {
    _pendingExternal.add(path);
    _externalTimer?.cancel();
    _externalTimer = Timer(const Duration(milliseconds: 500), () => unawaited(_applyExternal()));
  }

  Future<void> _applyExternal() async {
    if (_disposed) return;
    final paths = {..._pendingExternal};
    _pendingExternal.clear();
    final folders = {...kindFolders.values, otherFolder};
    if (paths.any((p) => folders.contains(p.split('/').first) || p == vaultRootMarker)) {
      // Wait for our own saves so a reload never undoes one.
      await _saveQueue;
      await _loadAll();
    }
    if (!_external.isClosed) _external.add(paths);
  }

  static const vaultRootMarker = 'learncraft.json';

  /// Reads the vault again (e.g. after another program changed it).
  Future<void> reload() async {
    await _saveQueue;
    await _loadAll();
    if (!_external.isClosed) _external.add(const {'*'});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Phones and the web can't watch the folder: look again on return.
    if (state == AppLifecycleState.resumed && !loading) unawaited(reload());
  }

  // -------------------------------------------------------------------------
  // Writing
  // -------------------------------------------------------------------------

  Future<void> _saveQueue = Future.value();
  int _queued = 0;

  /// Saves [values] (deleted ones remove their file). Memory changes at
  /// once; files are written in order, one save after another.
  Future<void> saveRecords(List<SyncRecord> values) {
    if (values.isEmpty) return Future.value();
    final change = _describe(values);
    final byId = {for (final r in _records) r.id: r};
    final writes = <(String id, String? path, Map<String, dynamic>? json, String? oldPath)>[];
    for (final raw in values) {
      final old = byId[raw.id];
      if (raw.deleted) {
        if (old == null) continue;
        byId.remove(raw.id);
        writes.add((raw.id, null, null, _paths[raw.id]));
        continue;
      }
      if (old != null && canonicalJson(old.payload) == canonicalJson(raw.payload)) continue;
      final value = SyncRecord(service: workspaceService, id: raw.id, payload: raw.payload);
      byId[raw.id] = value;
      final path = pathOf(raw.id, raw.payload['kind'] as String?);
      writes.add((raw.id, path, {'id': raw.id, ...raw.payload}, _paths[raw.id]));
    }
    if (writes.isEmpty) return Future.value();
    for (final (id, path, _, _) in writes) {
      if (path == null) {
        _paths.remove(id);
      } else {
        _paths[id] = path;
      }
    }
    _setRecords(byId.values.toList());
    Future<void> write() async {
      for (final (_, path, json, oldPath) in writes) {
        if (path == null) {
          if (oldPath != null) await vault.delete(oldPath);
          continue;
        }
        await vault.writeJson(path, json);
        if (oldPath != null && oldPath != path) await vault.delete(oldPath);
      }
    }

    _queued++;
    saving = true;
    final next = _saveQueue.then((_) async {
      if (change == null) return write();
      final (added, what) = change;
      await _activity.run(workspaceService, added ? 'Adding $what…' : 'Deleting $what…', write);
      ActivityBus.report(ActivityDone(added: added, what: what));
    });
    _saveQueue = next.then((_) {}, onError: (_) {});
    return next
        .catchError((Object e) {
          error = 'Could not save to the vault. $e';
          // Show what is really on disk.
          unawaited(_saveQueue.then((_) => _loadAll()).catchError((_) {}));
          throw e;
        })
        .whenComplete(() {
          _queued--;
          saving = _queued > 0;
          if (!_disposed) notifyListeners();
        });
  }

  /// Waits until every save so far is on disk.
  Future<void> flush() => _saveQueue;

  late final _activity = ActivityState(() {
    if (!_disposed) notifyListeners();
  });
  String? activityFor(String service) => _activity.of(service);

  static const _quietKinds = {'lcstudy', 'lcsettings', 'lcmark', 'tag'};
  static const _kindNames = {'lctrack': 'space', 'lcmodule': 'module', 'lcpage': 'page', 'lccard': 'card', 'lcquestion': 'question', 'lcsource': 'source', 'lcplugin': 'plugin'};

  (bool, String)? _describe(List<SyncRecord> values) {
    for (final r in values) {
      final kind = r.payload['kind'] as String?;
      if (_quietKinds.contains(kind) || !_kindNames.containsKey(kind)) continue;
      final exists = _records.any((o) => o.id == r.id);
      if (r.deleted == exists) return (!r.deleted, _kindNames[kind]!);
    }
    return null;
  }

  // -------------------------------------------------------------------------
  // Entries (study sessions and the review reminder) and tags
  // -------------------------------------------------------------------------

  List<Entry> forService(String id) => _entries.where((e) => e.serviceId == id).toList();

  List<Entry> search(String query) {
    if (query.trim().isEmpty) return [];
    final terms = queryTerms(query);
    return _entries.where((e) => matchesTerms(e.searchText, terms)).take(50).toList();
  }

  Future<bool> save(Entry entry, {Entry? base}) => _guard([
    SyncRecord(service: workspaceService, id: entry.id, payload: {'kind': 'entry', 'data': entry.toJson()}),
  ]);

  Future<bool> delete(Entry entry) => _guard([
    SyncRecord(service: workspaceService, id: entry.id, payload: const {'kind': 'entry'}, deleted: true),
  ]);

  Future<String?> addTag(String value) async {
    final name = value.trim();
    if (name.isEmpty || name.length > 40) return null;
    final existing = _tags.where((t) => t.toLowerCase() == name.toLowerCase()).firstOrNull;
    if (existing != null) return existing;
    return await _guard([
          SyncRecord(service: workspaceService, id: 'tag:${name.toLowerCase()}', payload: {'kind': 'tag', 'name': name}),
        ])
        ? name
        : null;
  }

  Future<bool> _guard(List<SyncRecord> values) async {
    try {
      await saveRecords(values);
      return true;
    } catch (_) {
      return false;
    }
  }

  /// A fresh id for a new item.
  static String newId() => const Uuid().v4();

  @override
  void dispose() {
    _disposed = true;
    _externalTimer?.cancel();
    unawaited(_changes?.cancel());
    unawaited(_external.close());
    _activity.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}
