import '../../core/services/coach_ai_completion_service.dart';
import '../../core/services/prefs_repository.dart';

/// Backends the coach can call. Credentials always come from prefs or
/// `--dart-define`, never from source.
enum AiCoachBackendKind {
  openAi,
  gemini,
  anthropic,
  openAiCompatible,
}

class AiCoachEndpoint {
  const AiCoachEndpoint({
    required this.kind,
    required this.baseUrl,
    required this.model,
    required this.apiKey,
  });

  final AiCoachBackendKind kind;
  final String baseUrl;
  final String model;
  final String apiKey;

  static const openAiBase = 'https://api.openai.com/v1';
  static const geminiHost = 'generativelanguage.googleapis.com';
  static const anthropicBase = 'https://api.anthropic.com';

  static const _anthropicKey = String.fromEnvironment('ANTHROPIC_API_KEY');
  static const _anthropicModel = String.fromEnvironment('ANTHROPIC_MODEL');
  static const _anthropicBase = String.fromEnvironment('ANTHROPIC_BASE_URL');
  static const _compatibleBase = String.fromEnvironment('AI_COACH_BASE_URL');
  static const _compatibleModel = String.fromEnvironment('AI_COACH_MODEL');
  static const _compatibleKey = String.fromEnvironment('AI_COACH_API_KEY');

  /// Host decides the protocol. Unknown hosts stay OpenAI-compatible (Ollama, proxies).
  static AiCoachBackendKind classify(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host == 'api.openai.com') return AiCoachBackendKind.openAi;
    if (host == geminiHost || host == 'gemini.google.com') {
      return AiCoachBackendKind.gemini;
    }
    if (host == 'api.anthropic.com') return AiCoachBackendKind.anthropic;
    return AiCoachBackendKind.openAiCompatible;
  }

  /// Extra endpoints enabled only when the matching define is non-empty.
  static List<AiCoachEndpoint> environmentEndpoints() {
    final out = <AiCoachEndpoint>[];
    final anthropicKey = _anthropicKey.trim();
    if (anthropicKey.isNotEmpty) {
      final base = _anthropicBase.trim().isEmpty
          ? anthropicBase
          : _anthropicBase.trim();
      final model = _anthropicModel.trim().isEmpty
          ? 'claude-3-5-haiku-latest'
          : _anthropicModel.trim();
      out.add(
        AiCoachEndpoint(
          kind: AiCoachBackendKind.anthropic,
          baseUrl: base,
          model: model,
          apiKey: anthropicKey,
        ),
      );
    }
    final base = _compatibleBase.trim();
    final model = _compatibleModel.trim();
    if (base.isNotEmpty && model.isNotEmpty) {
      out.add(
        AiCoachEndpoint(
          kind: classify(Uri.parse(base)),
          baseUrl: CoachAiCompletionService.normalizeOllamaOpenAiBase(base),
          model: model,
          apiKey: _compatibleKey.trim(),
        ),
      );
    }
    return out;
  }

  /// Prefs-backed OpenAI, Gemini, and the local OpenAI-compatible URL.
  /// A provider is listed only when its own setting supplies a key or a base URL.
  static List<AiCoachEndpoint> configured(PrefsRepository prefs) {
    final out = <AiCoachEndpoint>[];
    final openAiKey = prefs.coachApiKey?.trim() ?? '';
    if (openAiKey.isNotEmpty) {
      out.add(
        AiCoachEndpoint(
          kind: AiCoachBackendKind.openAi,
          baseUrl: openAiBase,
          model: prefs.coachOpenAiModel,
          apiKey: openAiKey,
        ),
      );
    }
    final geminiKey = prefs.coachGeminiApiKey?.trim() ?? '';
    if (geminiKey.isNotEmpty) {
      out.add(
        AiCoachEndpoint(
          kind: AiCoachBackendKind.gemini,
          baseUrl: 'https://$geminiHost',
          model: prefs.coachGemmaModelId,
          apiKey: geminiKey,
        ),
      );
    }
    final ollamaBase = prefs.coachOllamaBaseUrl.trim();
    final ollamaModel = prefs.coachOllamaModel.trim();
    if (ollamaBase.isNotEmpty && ollamaModel.isNotEmpty) {
      out.add(
        AiCoachEndpoint(
          kind: AiCoachBackendKind.openAiCompatible,
          baseUrl: CoachAiCompletionService.normalizeOllamaOpenAiBase(ollamaBase),
          model: ollamaModel,
          apiKey: '',
        ),
      );
    }
    out.addAll(environmentEndpoints());
    return out;
  }
}
