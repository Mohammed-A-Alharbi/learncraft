import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/vault/vault_manager.dart';
import 'package:learncraft/vault/vault_platform.dart';
import 'package:learncraft/vault/vault_screen.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late Directory temp;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    temp = await Directory.systemTemp.createTemp('lc_vault_location_');
  });
  tearDown(() async {
    if (await temp.exists()) await temp.delete(recursive: true);
  });

  test('a new vault is created inside the chosen folder, which may not exist yet', () async {
    final prefs = await SharedPreferences.getInstance();
    final vaults = VaultManager(prefs);
    final parent = p.join(temp.path, 'Study', 'Notes');
    expect(await vaults.create('Physics', parent: parent), isTrue, reason: vaults.error);
    final folder = Directory(p.join(parent, 'Physics'));
    expect(await File(p.join(folder.path, 'learncraft.json')).exists(), isTrue);
    expect(vaults.current?.location, folder.path);
    expect(vaults.lastParent, parent, reason: 'the dialog starts there next time');
    await vaults.close();

    // Same name again: a second folder, the first vault is left alone.
    expect(await vaults.create('Physics', parent: parent), isTrue);
    expect(vaults.current?.location, p.join(parent, 'Physics 2'));
    await vaults.close();
  });

  test('a relative location is refused with words for the user', () async {
    expect(() => VaultPlatform.create('X', parent: 'just/a/name'), throwsA(isA<VaultUnavailable>()));
    expect(await Directory('just').exists(), isFalse);
  });

  test('the dialog accepts full paths from every platform and refuses partial ones', () {
    for (final ok in [r'C:\Users\mo\Desktop\Study', r'C:\Users\mo\Desktop\Study\', 'D:/Notes', r'D:\', r'\\server\share\Notes', '/home/you/Notes', '/storage/emulated/0/Documents']) {
      expect(vaultPathIsAbsolute(ok), isTrue, reason: ok);
    }
    for (final bad in ['Notes', r'Study\Physics', 'C:Notes', './x']) {
      expect(vaultPathIsAbsolute(bad), isFalse, reason: bad);
    }
  });
}
