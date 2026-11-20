import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/constants/app_environment.dart';
import '../../core/models/coach_ai_provider.dart';
import '../../core/models/game_snapshot.dart';
import '../../core/services/coach_ai_completion_service.dart';
import 'ai_coach_context.dart';
import 'ai_coach_endpoint.dart';
import 'ai_coach_gateway.dart';
import 'ai_coach_prompt.dart';
import '../../core/localization/locale_bridge.dart';
import '../../core/services/prefs_repository.dart';
import '../../l10n/app_localizations.dart';
import '../../core/utils/fen_from_board.dart';
import '../../core/utils/user_facing_error_message.dart';
import '../connection/board_session_notifier.dart';
import 'coach_manager.dart';

class CoachChatMessage {
  const CoachChatMessage({
    required this.text,
    required this.isUser,
    this.isError = false,
  });

  final String text;
  final bool isUser;
  final bool isError;
}

class CoachChatState {
  const CoachChatState({
    this.messages = const [],
    this.busy = false,
    this.lastSuccessProvider,
    this.hideSetupBanner = false,
    this.liveContext,
    this.lockLiveContext = false,
    this.cloudLabel,
  });

  final List<CoachChatMessage> messages;
  final bool busy;
  final CoachAiProviderId? lastSuccessProvider;
  final bool hideSetupBanner;
  final AiCoachLiveContext? liveContext;
  final bool lockLiveContext;
  final String? cloudLabel;

  CoachChatState copyWith({
    List<CoachChatMessage>? messages,
    bool? busy,
    CoachAiProviderId? lastSuccessProvider,
    bool? hideSetupBanner,
    bool clearLastSuccessProvider = false,
    AiCoachLiveContext? liveContext,
    bool? lockLiveContext,
    String? cloudLabel,
    bool clearCloudLabel = false,
  }) {
    return CoachChatState(
      messages: messages ?? this.messages,
      busy: busy ?? this.busy,
      lastSuccessProvider: clearLastSuccessProvider
          ? null
          : (lastSuccessProvider ?? this.lastSuccessProvider),
      hideSetupBanner: hideSetupBanner ?? this.hideSetupBanner,
      liveContext: liveContext ?? this.liveContext,
      lockLiveContext: lockLiveContext ?? this.lockLiveContext,
      cloudLabel: clearCloudLabel ? null : (cloudLabel ?? this.cloudLabel),
    );
  }
}

class CoachChatNotifier extends StateNotifier<CoachChatState> {
  CoachChatNotifier(this._ref) : super(const CoachChatState());

  final Ref _ref;

  /// [override] freezes the prompt context until [unlockLiveContext].
  /// A null override re-reads the board, PGN, eval, and mode.
  void adoptLiveContext(AiCoachLiveContext? override) {
    if (override != null) {
      state = state.copyWith(liveContext: override, lockLiveContext: true);
      return;
    }
    state = state.copyWith(lockLiveContext: false);
    refreshLiveContext();
  }

  void unlockLiveContext() {
    if (!mounted) return;
    state = state.copyWith(lockLiveContext: false);
  }

  AiCoachLiveContext refreshLiveContext() {
    if (state.lockLiveContext && state.liveContext != null) {
      return state.liveContext!;
    }
    final ctx = readAiCoachLiveContext(_ref);
    state = state.copyWith(liveContext: ctx);
    return ctx;
  }

  AiCoachLiveContext _contextForPrompt() {
    if (state.lockLiveContext && state.liveContext != null) {
      return state.liveContext!;
    }
    return refreshLiveContext();
  }

  void dismissSetupBanner() {
    state = state.copyWith(hideSetupBanner: true);
  }

  List<CoachAiTurn> _priorTurnsBeforeLatest() {
    final msgs = state.messages;
    if (msgs.length < 2) return [];
    final out = <CoachAiTurn>[];
    for (var i = 0; i < msgs.length - 1; i++) {
      final m = msgs[i];
      if (m.isError) continue;
      out.add(CoachAiTurn(fromUser: m.isUser, text: m.text));
    }
    return out;
  }

  Future<String> _offlineCoachReply({
    required GameSnapshot? snap,
    required int level,
  }) async {
    final manager = _ref.read(coachManagerProvider.notifier);
    if (snap != null) await manager.requestHint(fenFromSnapshot(snap));
    final hint = _ref.read(coachManagerProvider.notifier).lastHint;
    return hint ?? _localFallback(level);
  }

  String _localFallback(int level) {
    switch (level) {
      case 1:
        return 'Try to castle early for king safety and develop pieces toward the center. '
            'In Settings → Coach & AI, add providers to the priority list and API keys for cloud coaching.';
      case 2:
        return 'Look for tactical themes — forks, pins, skewers. '
            'Configure providers under Settings → Coach & AI for analysis of this exact position.';
      case 3:
        return 'Focus on weak squares and pawn structure. '
            'Add cloud providers under Settings → Coach & AI for deeper analysis.';
      default:
        return 'Try to calculate lines three moves ahead. '
            'Use Settings → Coach & AI to set provider priority (OpenAI, Google, Groq, xAI, Ollama).';
    }
  }

  Future<void> submit(String rawQuestion) async {
    final q = rawQuestion.trim();
    if (q.isEmpty) return;

    final snap = _ref.read(boardSessionNotifierProvider).snapshot;
    final prefs = _ref.read(prefsRepositoryProvider);
    final level = prefs.coachUserLevel;

    if (prefs.coachTraceLogsEnabled) {
      debugPrint(
        '[staging][coach] ask chain=${prefs.coachAiPriority.map((e) => e.storageValue).join('>')} level=$level qLen=${q.length}',
      );
    }

    state = state.copyWith(
      messages: [...state.messages, CoachChatMessage(text: q, isUser: true)],
      busy: true,
    );

    try {
      final systemPrompt = buildAiCoachSystemPrompt(
        level: level,
        context: _contextForPrompt(),
      );

      final prior = _priorTurnsBeforeLatest();
      final chain = prefs.coachAiPriority;
      final hasEnvEndpoint = AiCoachEndpoint.environmentEndpoints().isNotEmpty;

      late final String reply;
      if (chain.isEmpty && !hasEnvEndpoint) {
        reply = await _offlineCoachReply(snap: snap, level: level);
        state = state.copyWith(clearLastSuccessProvider: true, clearCloudLabel: true);
      } else {
        final result = await AiCoachGateway.complete(
          prefs: prefs,
          systemPrompt: systemPrompt,
          priorTurns: prior,
          latestUserMessage: q,
        );
        if (result.offline) {
          if (AppEnvironment.staging) {
            debugPrint('[staging][coach] fallback to offline tips after chain failure');
          }
          final offline = await _offlineCoachReply(snap: snap, level: level);
          final s = appStringsForPrefs(prefs);
          reply = '${s.coachChainFailedBanner}\n\n$offline';
          state = state.copyWith(clearLastSuccessProvider: true, clearCloudLabel: true);
        } else {
          reply = result.text;
          state = state.copyWith(
            lastSuccessProvider: result.providerId,
            cloudLabel: result.label,
            clearCloudLabel: result.label == null,
          );
        }
      }

      state = state.copyWith(
        messages: [...state.messages, CoachChatMessage(text: reply, isUser: false)],
        busy: false,
      );
    } catch (e) {
      final s = appStringsForPrefs(_ref.read(prefsRepositoryProvider));
      state = state.copyWith(
        messages: [
          ...state.messages,
          CoachChatMessage(
              text: s.coachErrorSomethingWrong(userFacingErrorSummary(s, e)),
              isUser: false,
              isError: true),
        ],
        busy: false,
      );
    }
  }

  String providerChipLabel(PrefsRepository prefs, AppLocalizations l10n) {
    final label = state.cloudLabel;
    if (label != null && label.isNotEmpty) return label;
    if (prefs.coachAiPriority.isEmpty) return l10n.coachOfflineLabel;
    if (state.lastSuccessProvider != null) {
      return state.lastSuccessProvider!.shortLabel;
    }
    return prefs.coachAiPriority.map((e) => e.shortLabel).join(' → ');
  }

  bool shouldShowSetupBanner(PrefsRepository prefs) {
    if (state.hideSetupBanner) return false;
    if (prefs.coachAiPriority.isEmpty) return false;
    return !CoachAiCompletionService.anyProviderConfigured(prefs);
  }

  static String setupBannerText(AppLocalizations l10n) => l10n.coachSetupBannerBody;
}

final coachChatProvider =
    StateNotifierProvider<CoachChatNotifier, CoachChatState>((ref) {
  return CoachChatNotifier(ref);
});
