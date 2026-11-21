/// Cloud / local providers for the AI Coach fallback chain.
enum CoachAiProviderId {
  /// Groq OpenAI-compatible chat completions.
  groq('groq'),

  /// Google AI Studio Generative Language API.
  googleGemini('google_gemini'),

  /// OpenAI Chat Completions.
  openai('openai'),

  /// Azure AI Foundry deployment.
  azureFoundry('azure_foundry'),

  /// xAI Grok chat completions.
  xaiGrok('xai_grok'),

  /// Local Ollama server on the LAN or loopback.
  ollama('ollama');

  /// Binds a persisted [storageValue] to this provider.
  const CoachAiProviderId(this.storageValue);

  /// Value written to the provider-priority preference. Stable across versions.
  final String storageValue;

  /// Parses a stored provider id.
  ///
  /// Returns null for null, empty, or unknown strings so callers can drop
  /// stale entries instead of substituting a default provider.
  static CoachAiProviderId? tryParse(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    for (final v in CoachAiProviderId.values) {
      if (v.storageValue == raw) return v;
    }
    return null;
  }

  /// Short name shown in settings and error text. Not localized.
  String get shortLabel => switch (this) {
        CoachAiProviderId.groq => 'Groq',
        CoachAiProviderId.googleGemini => 'Google AI',
        CoachAiProviderId.openai => 'OpenAI',
        CoachAiProviderId.azureFoundry => 'Azure AI Foundry',
        CoachAiProviderId.xaiGrok => 'xAI Grok',
        CoachAiProviderId.ollama => 'Ollama',
      };
}
