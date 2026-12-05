enum ReminderUnit { minutes, hours, days, weeks, months }

class ReminderOffset {
  const ReminderOffset(this.amount, this.unit);
  final int amount;
  final ReminderUnit unit;
  int get maximum => switch (unit) {
    ReminderUnit.minutes => 5256000,
    ReminderUnit.hours => 87600,
    ReminderUnit.days => 3650,
    ReminderUnit.weeks => 520,
    ReminderUnit.months => 120,
  };
  bool get isValid => amount >= 0 && amount <= maximum;
  String get label => amount == 0 ? 'At start' : '$amount ${amount == 1 ? unit.name.substring(0, unit.name.length - 1) : unit.name} before';
  String get key => '${unit.name}:$amount';
  Duration get maximumLead => switch (unit) {
    ReminderUnit.minutes => Duration(minutes: amount),
    ReminderUnit.hours => Duration(hours: amount),
    ReminderUnit.days => Duration(days: amount + 1),
    ReminderUnit.weeks => Duration(days: amount * 7 + 1),
    ReminderUnit.months => Duration(days: amount * 31 + 1),
  };
  DateTime before(DateTime start) {
    switch (unit) {
      case ReminderUnit.minutes:
        return start.subtract(Duration(minutes: amount));
      case ReminderUnit.hours:
        return start.subtract(Duration(hours: amount));
      case ReminderUnit.days:
        return DateTime(start.year, start.month, start.day - amount, start.hour, start.minute, start.second);
      case ReminderUnit.weeks:
        return DateTime(start.year, start.month, start.day - amount * 7, start.hour, start.minute, start.second);
      case ReminderUnit.months:
        final month = DateTime(start.year, start.month - amount);
        final lastDay = DateTime(month.year, month.month + 1, 0).day;
        return DateTime(month.year, month.month, start.day > lastDay ? lastDay : start.day, start.hour, start.minute, start.second);
    }
  }

  Map<String, dynamic> toJson() => {'amount': amount, 'unit': unit.name};
  factory ReminderOffset.fromJson(Map<String, dynamic> json) =>
      ReminderOffset((json['amount'] as num?)?.toInt() ?? 0, ReminderUnit.values.where((u) => u.name == json['unit']).firstOrNull ?? ReminderUnit.minutes);
  @override
  bool operator ==(Object other) => other is ReminderOffset && other.amount == amount && other.unit == unit;
  @override
  int get hashCode => Object.hash(amount, unit);
}
