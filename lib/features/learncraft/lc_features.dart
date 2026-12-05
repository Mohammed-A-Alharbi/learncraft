/// Switches for LearnCraft features that are paused for now. Their data and
/// code stay, so turning one back on restores everything.
abstract final class LcFeatures {
  /// Flashcards and spaced repetition (review, make card, occlusion,
  /// review reminders). Paused at the user's request (Dec 2026).
  static const cards = false;

  /// Study schedule (lectures, sessions and their alerts). Removed for now.
  static const schedule = false;
}
