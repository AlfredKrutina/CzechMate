import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/models/coach_ai_provider.dart';
import '../../core/services/coach_ai_completion_service.dart';
import '../../core/services/coach_llm_clients.dart';
import '../../core/services/prefs_repository.dart';
import 'ai_coach_endpoint.dart';

/// Ai coach gateway result.
///
/// Public operations include `AiCoachGatewayResult.cloud`,
/// `AiCoachGatewayResult.offline`.
class AiCoachGatewayResult {
  /// Creates `AiCoachGatewayResult` with `AiCoachGatewayResult.cloud`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [text],
  /// [providerId], [label].
  const AiCoachGatewayResult.cloud(
    this.text, {
    this.providerId,
    this.label,
  }) : offline = false;

  /// Creates `AiCoachGatewayResult` with `AiCoachGatewayResult.offline`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [text].
  const AiCoachGatewayResult.offline(this.text)
      : offline = true,
        providerId = null,
        label = null;

  /// The text.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String text;
  /// The offline.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool offline;
  /// The provider ID.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `CoachAiProviderId?`.
  final CoachAiProviderId? providerId;
  /// The label.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? label;
}

/// Tries env-configured Anthropic or an OpenAI-compatible base, then the
/// existing prefs chain (OpenAI, Gemini, Groq, xAI, Azure, Ollama).
abstract final class AiCoachGateway {
  /// Completes.
  ///
  /// Takes [prefs], [systemPrompt], [priorTurns], [latestUserMessage]. Returns
  /// `Future<AiCoachGatewayResult>`. Asynchronous. Some failures are caught inside
  /// the method; others propagate to the caller. Returns immediately when
  /// `result.isOffline`.
  static Future<AiCoachGatewayResult> complete({
    required PrefsRepository prefs,
    required String systemPrompt,
    required List<CoachAiTurn> priorTurns,
    required String latestUserMessage,
  }) async {
    final dialog = [
      ...priorTurns,
      CoachAiTurn(fromUser: true, text: latestUserMessage),
    ];
    for (final endpoint in AiCoachEndpoint.environmentEndpoints()) {
      try {
        final text = await dispatch(endpoint, systemPrompt: systemPrompt, dialog: dialog);
        if (text.trim().isNotEmpty) {
          return AiCoachGatewayResult.cloud(text.trim(), label: _label(endpoint.kind));
        }
      } catch (e) {
        if (prefs.coachTraceLogsEnabled) {
          debugPrint('[staging][coach] env ${endpoint.kind.name} failed: $e');
        }
      }
    }
    final result = await CoachAiCompletionService.completeWithFallback(
      prefs: prefs,
      systemPrompt: systemPrompt,
      priorTurns: priorTurns,
      latestUserMessage: latestUserMessage,
    );
    if (result.isOffline) return AiCoachGatewayResult.offline(result.text);
    return AiCoachGatewayResult.cloud(result.text, providerId: result.providerId);
  }

  /// Dispatches.
  ///
  /// Takes [endpoint], [systemPrompt], [dialog]. Returns `Future<String>`.
  /// Asynchronous. The future completes when the work finishes, and uncaught errors
  /// propagate to the caller.
  static Future<String> dispatch(
    AiCoachEndpoint endpoint, {
    required String systemPrompt,
    required List<CoachAiTurn> dialog,
  }) {
    switch (endpoint.kind) {
      case AiCoachBackendKind.openAi:
      case AiCoachBackendKind.openAiCompatible:
        return CoachOpenAiClient.chatCompletionMessages(
          apiBaseV1: endpoint.baseUrl,
          apiKey: endpoint.apiKey,
          model: endpoint.model,
          messages: [
            {'role': 'system', 'content': systemPrompt},
            for (final turn in dialog)
              {
                'role': turn.fromUser ? 'user' : 'assistant',
                'content': turn.text,
              },
          ],
        );
      case AiCoachBackendKind.gemini:
        return CoachGoogleGenerativeClient.generateContentConversation(
          apiKey: endpoint.apiKey,
          modelId: endpoint.model,
          systemInstruction: systemPrompt,
          turns: [
            for (final turn in dialog) (isUser: turn.fromUser, text: turn.text),
          ],
        );
      case AiCoachBackendKind.anthropic:
        return _anthropic(
          endpoint: endpoint,
          systemPrompt: systemPrompt,
          dialog: dialog,
        );
    }
  }

  static Future<String> _anthropic({
    required AiCoachEndpoint endpoint,
    required String systemPrompt,
    required List<CoachAiTurn> dialog,
  }) async {
    final root = endpoint.baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$root/v1/messages');
    final response = await http.post(
      uri,
      headers: {
        'content-type': 'application/json',
        'x-api-key': endpoint.apiKey,
        'anthropic-version': '2023-06-01',
      },
      body: jsonEncode({
        'model': endpoint.model,
        'max_tokens': 700,
        'system': systemPrompt,
        'messages': [
          for (final turn in dialog)
            {
              'role': turn.fromUser ? 'user' : 'assistant',
              'content': turn.text,
            },
        ],
      }),
    );
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw CoachLlmException(
        'Anthropic: HTTP ${response.statusCode}',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    if (decoded is! Map) {
      throw CoachLlmException('Anthropic: unexpected response');
    }
    final content = decoded['content'];
    if (content is! List) {
      throw CoachLlmException('Anthropic: empty response');
    }
    final buf = StringBuffer();
    for (final block in content) {
      if (block is Map && block['type'] == 'text' && block['text'] is String) {
        buf.write(block['text']);
      }
    }
    final text = buf.toString().trim();
    if (text.isEmpty) throw CoachLlmException('Anthropic: empty response');
    return text;
  }

  static String _label(AiCoachBackendKind kind) => switch (kind) {
        AiCoachBackendKind.openAi => 'OpenAI',
        AiCoachBackendKind.gemini => 'Google AI',
        AiCoachBackendKind.anthropic => 'Anthropic',
        AiCoachBackendKind.openAiCompatible => 'Local',
      };
}
