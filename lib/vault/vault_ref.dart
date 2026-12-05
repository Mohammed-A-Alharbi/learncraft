import 'dart:convert';

/// Which vault to open: saved in preferences so the app reopens it.
class VaultRef {
  const VaultRef(this.type, this.location, {this.name = ''});

  /// A folder on this device (`location` = its path).
  static const folder = 'folder';

  /// A folder opened in the browser (`location` = the remembered handle's key).
  static const webFolder = 'web-folder';

  /// Browser storage (`location` = the vault's name).
  static const browser = 'browser';

  final String type, location, name;

  String get title => name.isNotEmpty ? name : location.split(RegExp(r'[\\/]')).where((s) => s.isNotEmpty).lastOrNull ?? location;

  Map<String, dynamic> toJson() => {'type': type, 'location': location, if (name.isNotEmpty) 'name': name};

  static VaultRef? fromJson(Object? raw) {
    try {
      final map = raw is String ? jsonDecode(raw) : raw;
      if (map is! Map) return null;
      final type = map['type'], location = map['location'];
      if (type is! String || location is! String || location.isEmpty) return null;
      return VaultRef(type, location, name: map['name'] as String? ?? '');
    } catch (_) {
      return null;
    }
  }

  @override
  bool operator ==(Object other) => other is VaultRef && other.type == type && other.location.toLowerCase() == location.toLowerCase();
  @override
  int get hashCode => Object.hash(type, location.toLowerCase());
}
