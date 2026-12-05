import 'dart:math' as math;

import 'lc_models.dart';

/// FSRS (Free Spaced Repetition Scheduler, v4.5 formulas with the published
/// default weights): the same family of algorithm Anki uses. Each card keeps
/// a *stability* (days until recall drops to 90%) and a *difficulty* (1-10).
///
/// Ratings: 1 Again, 2 Hard, 3 Good, 4 Easy.
class Fsrs {
  const Fsrs({this.retention = 0.9});

  /// Wanted probability of remembering a card when it comes due.
  final double retention;

  static const w = [
    0.4872, 1.4003, 3.7145, 13.8206, 5.1618, 1.2298, 0.8975, 0.031, 1.6474, //
    0.1367, 1.0461, 2.1072, 0.0793, 0.3246, 1.587, 0.2272, 2.8755,
  ];
  static const _decay = -0.5;
  static const _factor = 19 / 81;

  /// Short steps for new and lapsed cards before they graduate.
  static const learningSteps = [Duration(minutes: 1), Duration(minutes: 10)];
  static const relearningSteps = [Duration(minutes: 10)];
  static const maxInterval = 36500.0;

  /// Probability of recall after [days] for a card of stability [s].
  static double retrievability(double days, double s) => s <= 0 ? 0 : math.pow(1 + _factor * days / s, _decay).toDouble();

  double intervalFor(double s) {
    final days = s / _factor * (math.pow(retention, 1 / _decay) - 1);
    return days.clamp(1, maxInterval).roundToDouble();
  }

  static double _d0(int g) => (w[4] - (g - 3) * w[5]).clamp(1, 10).toDouble();
  static double _s0(int g) => w[g - 1];

  static double _nextD(double d, int g) {
    final next = d - w[6] * (g - 3);
    return (w[7] * _d0(3) + (1 - w[7]) * next).clamp(1, 10).toDouble();
  }

  static double _recallS(double d, double s, double r, int g) {
    final hard = g == 2 ? w[15] : 1.0;
    final easy = g == 4 ? w[16] : 1.0;
    return s * (1 + math.exp(w[8]) * (11 - d) * math.pow(s, -w[9]) * (math.exp((1 - r) * w[10]) - 1) * hard * easy);
  }

  static double _forgetS(double d, double s, double r) => math.min(s, w[11] * math.pow(d, -w[12]) * (math.pow(s + 1, w[13]) - 1) * math.exp((1 - r) * w[14]));

  /// The card's state after rating it [g] at [now].
  LcCardState rate(LcCardState c, int g, DateTime now) {
    g = g.clamp(1, 4);
    switch (c.phase) {
      case LcPhase.fresh:
        final s = _s0(g), d = _d0(g);
        return _stepOrGraduate(LcPhase.learning, learningSteps, g, 0, s, d, c.reps + 1, c.lapses, now);
      case LcPhase.learning:
      case LcPhase.relearning:
        // Same-day steps: difficulty moves, stability is kept short-term.
        final d = _nextD(c.difficulty <= 0 ? _d0(3) : c.difficulty, g);
        final s = c.stability <= 0 ? _s0(g) : c.stability;
        final steps = c.phase == LcPhase.learning ? learningSteps : relearningSteps;
        final s2 = g == 4 ? math.max(s, _s0(4)) : s;
        return _stepOrGraduate(c.phase, steps, g, c.step, s2, d, c.reps + 1, c.lapses, now);
      case LcPhase.review:
        final elapsed = c.last == null ? 0.0 : now.difference(c.last!).inMinutes / 1440.0;
        final r = retrievability(math.max(0, elapsed), c.stability);
        final d = _nextD(c.difficulty, g);
        if (g == 1) {
          final s = _forgetS(c.difficulty, c.stability, r).clamp(0.1, maxInterval);
          return LcCardState(phase: LcPhase.relearning, due: now.add(relearningSteps.first), stability: s.toDouble(), difficulty: d, reps: c.reps + 1, lapses: c.lapses + 1, last: now);
        }
        final s = _recallS(c.difficulty, c.stability, r, g);
        var days = intervalFor(s);
        // Keep Hard < Good < Easy apart even for young cards.
        if (g == 2) days = math.max(1, math.min(days, intervalFor(c.stability)));
        return LcCardState(
          phase: LcPhase.review,
          due: now.add(Duration(minutes: (days * 1440).round())),
          stability: s,
          difficulty: d,
          reps: c.reps + 1,
          lapses: c.lapses,
          last: now,
        );
    }
  }

  LcCardState _stepOrGraduate(LcPhase phase, List<Duration> steps, int g, int step, double s, double d, int reps, int lapses, DateTime now) {
    int? next;
    if (g == 1) {
      next = 0;
    } else if (g == 2) {
      next = step;
    } else if (g == 3) {
      next = step + 1 < steps.length ? step + 1 : null;
    }
    if (next != null) {
      var wait = steps[next.clamp(0, steps.length - 1)];
      // Hard on the first step waits between step 1 and 2.
      if (g == 2 && steps.length > 1 && next == 0) {
        wait = Duration(minutes: ((steps[0].inMinutes + steps[1].inMinutes) / 2).round());
      }
      return LcCardState(phase: phase, due: now.add(wait), stability: s, difficulty: d, reps: reps, lapses: lapses, last: now, step: next);
    }
    final days = intervalFor(g == 4 ? math.max(s, _s0(4)) : s);
    return LcCardState(
      phase: LcPhase.review,
      due: now.add(Duration(minutes: (days * 1440).round())),
      stability: s,
      difficulty: d,
      reps: reps,
      lapses: lapses,
      last: now,
    );
  }

  /// Human text for the wait a rating would give ("1 min", "3 d", "2 mo").
  static String describe(DateTime now, DateTime? due) {
    if (due == null) return '';
    final m = due.difference(now).inMinutes;
    if (m < 60) return '${math.max(1, m)} min';
    if (m < 1440) return '${(m / 60).round()} h';
    final d = m / 1440;
    if (d < 30) return '${d.round()} d';
    if (d < 365) return '${(d / 30).toStringAsFixed(d < 60 ? 1 : 0)} mo';
    return '${(d / 365).toStringAsFixed(1)} y';
  }
}
