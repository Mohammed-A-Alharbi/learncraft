import 'package:flutter_test/flutter_test.dart';
import 'package:learncraft/core/search_text.dart';

void main() {
  test('Arabic spelling variants, diacritics and digits match', () {
    expect(textMatches('أحمد', 'احمد'), isTrue);
    expect(textMatches('إسلام', 'اسلام'), isTrue);
    expect(textMatches('مدرسة', 'مدرسه'), isTrue);
    expect(textMatches('مستشفى', 'مستشفي'), isTrue);
    expect(textMatches('مُحَمَّد', 'محمد'), isTrue);
    expect(textMatches('كـــتاب', 'كتاب'), isTrue);
    expect(textMatches('غرفة ٣٠٤', '304'), isTrue);
  });

  test('Case, accents and word order', () {
    expect(textMatches('Café Paris trip', 'paris cafe'), isTrue);
    expect(textMatches('Groceries list', 'grocer milk'), isFalse);
    expect(textMatches('anything', '   '), isTrue);
  });
}
