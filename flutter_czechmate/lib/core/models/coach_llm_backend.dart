/// Where the in-app AI Coach gets its replies from.
enum CoachLlmBackend {
  /// Chat Completions API (GPT-4o mini).
  openai('openai'),

  /// Google AI Studio via Generative Language API (e.g. `gemini-2.5-flash` or `gemma-2-9b-it`).
  googleGemma('google_gemma'),

  /// Built-in tips only — no network LLM calls from Coach.
  offline('offline');

  /// Binds a persisted [storageValue] to this backend.
  const CoachLlmBackend(this.storageValue);

  /// Value written to preferences. Stable across app versions.
  final String storageValue;

  /// Parses a stored string into a backend.
  ///
  /// Null, empty, and unknown values return [CoachLlmBackend.openai] so an
  /// older or corrupt preference still has a cloud backend selected.
  static CoachLlmBackend fromStorage(String? raw) {
    if (raw == null || raw.isEmpty) return CoachLlmBackend.openai;
    for (final b in CoachLlmBackend.values) {
      if (b.storageValue == raw) return b;
    }
    return CoachLlmBackend.openai;
  }

  /// True for OpenAI and Google backends, false for offline tips.
  bool get usesCloud => this != CoachLlmBackend.offline;
}
