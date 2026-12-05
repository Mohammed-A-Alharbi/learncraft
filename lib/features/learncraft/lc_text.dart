import 'package:flutter/widgets.dart';

import 'lc_text_ar.dart';

/// LearnCraft's interface words. Written in English; Arabic comes from
/// [lcArabic] when Profile → Language is Arabic. Page *content* has its own
/// language per page (AR / EN switch) and is not translated.
class LcText {
  const LcText(this.ar);
  final bool ar;
  TextDirection get direction => ar ? TextDirection.rtl : TextDirection.ltr;

  // LearnCraft's own screens are English, left to right. Arabic is a
  // per-page choice: a page set to AR renders right to left (no
  // translation). Flip [uiArabic] to translate the screens via lcArabic.
  static const uiArabic = false;
  static LcText of(BuildContext context) => const LcText(uiArabic);
  static LcText read(BuildContext context) => const LcText(uiArabic);

  String call(String en, [Map<String, Object> args = const {}]) {
    var s = ar ? (lcArabic[en] ?? en) : en;
    for (final e in args.entries) {
      s = s.replaceAll('{${e.key}}', '${e.value}');
    }
    return s;
  }

  static const _arMonths = [
    'يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', //
    'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر',
  ];
  static const _enMonths = [
    'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
    'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
  ];
  static const _arDays = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
  static const _enDays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

  String date(DateTime d) => '${d.day} ${(ar ? _arMonths : _enMonths)[d.month - 1]} ${d.year}';
  String day(DateTime d) => '${(ar ? _arDays : _enDays)[d.weekday - 1]}, ${d.day} ${(ar ? _arMonths : _enMonths)[d.month - 1]}';
  String time(DateTime d) {
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    final m = d.minute.toString().padLeft(2, '0');
    return ar ? '$h:$m ${d.hour < 12 ? 'ص' : 'م'}' : '$h:$m ${d.hour < 12 ? 'AM' : 'PM'}';
  }
}
