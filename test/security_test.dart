import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/core/workspace_controller.dart';
import 'package:learncraft/features/learncraft/lc_companion_jobs.dart';
import 'package:learncraft/features/learncraft/lc_preview.dart';
import 'package:learncraft/features/learncraft/plugins/lc_plugin_html.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('LearnCraft links open only as web or mail links', () {
    expect(lcWebUri('https://example.com/a'), isNotNull);
    expect(lcWebUri('www.example.com'), isNotNull, reason: 'a bare address becomes https');
    expect(lcWebUri('mailto:me@example.com'), isNotNull);
    for (final bad in [
      r'file:///C:/Windows/System32/calc.exe',
      r'file://\\attacker\share\x.exe',
      r'\\attacker\share\x.exe',
      'search-ms:query=x',
      'ms-settings:privacy',
      'javascript:alert(1)',
      'shell:startup',
      'https://',
    ]) {
      expect(lcWebUri(bad), isNull, reason: bad);
    }
  });

  test('attachments that could run open their folder instead', () {
    expect(lcCanOpenOutside(r'C:\lc\files\abc.pdf'), isTrue);
    expect(lcCanOpenOutside('/lc/files/abc.PNG'), isTrue);
    for (final bad in ['abc.exe', 'abc.bat', 'abc.hta', 'abc.lnk', 'abc.ps1', 'abc.js', 'abc.vbs', 'abc.scr', 'abc.msi', 'abc', r'C:\x\notes.pdf.cmd']) {
      expect(lcCanOpenOutside(bad), isFalse, reason: bad);
    }
  });

  test('an imported block id never becomes a path', () {
    expect(lcSafeFileName(r'..\..\..\Documents\report'), isNot(contains('\\')));
    expect(lcSafeFileName('../x'), isNot(contains('/')));
    expect(lcSafeFileName('C:evil'), isNot(contains(':')));
    expect(lcSafeFileName('b-12_ok'), 'b-12_ok');
    expect(lcSafeFileName(''), 'block');
  });

  test('AI Companion may write only the package it builds', () {
    final rules = lcCompanionRules('out/topic-1');
    expect(rules, containsAll(['Read(./CLAUDE.md)', 'Read(./requests/**)', 'Read(./context/**)', 'Read(./out/topic-1/**)']));
    expect(rules, isNot(contains('Read(./**)')), reason: 'AI mate chats sit beside it in companion/mate');
    expect(rules, containsAll(['Write(./out/topic-1/**)', 'Edit(./out/topic-1/**)', 'MultiEdit(./out/topic-1/**)']));
    expect(rules.where((r) => r.startsWith('Write(') || r.startsWith('Edit(')), everyElement(contains('out/topic-1/')));
    expect(lcCompanionTools, isNot(contains('Bash')));
  });

  test('record ids never become paths outside their folder', () {
    for (final id in ['page:../../evil', r'page:..\..\x', 'plg:a/b', 'q:C:evil', 'settings', 'page:', 'track:.hidden']) {
      final path = WorkspaceController.pathOf(id, 'lcpage');
      final parts = path.split('/');
      expect(parts, hasLength(2), reason: id);
      expect(parts.first, 'pages');
      expect(parts.last, isNot(startsWith('.')), reason: id);
      expect(parts.last, isNot(contains(r'\')), reason: id);
      expect(parts.last, isNot(contains(':')), reason: id);
    }
  });
}
