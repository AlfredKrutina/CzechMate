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
import '../../core/utils/fen_from_board.dart';
import '../../core/utils/user_facing_error_message.dart';
import '../connection/board_session_notifier.dart';
import 'coach_manager.dart';

/// Coach chat message.
///
/// Public operations include `CoachChatMessage`.
class CoachChatMessage {
  /// Creates a `CoachChatMessage`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [text], [isUser],
  /// [isError].
  const CoachChatMessage({
    required this.text,
    required this.isUser,
    this.isError = false,
  });

  /// The text.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String text;
  /// The is user.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool isUser;
  /// The is error.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool isError;
}

/// State value for the coach chat state.
///
/// Public operations include `CoachChatState`, `copyWith`.
class CoachChatState {
  /// Creates a `CoachChatState`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [messages],
  /// [busy], [lastSuccessProvider], [hideSetupBanner], [liveContext],
  /// [lockLiveContext], and 1 more arguments.
  const CoachChatState({
    this.messages = const [],
    this.busy = false,
    this.lastSuccessProvider,
    this.hideSetupBanner = false,
    this.liveContext,
    this.lockLiveContext = false,
    this.cloudLabel,
  });

  /// The messages.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `List<CoachChatMessage>`.
  final List<CoachChatMessage> messages;
  /// The busy.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool busy;
  /// The last success provider.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `CoachAiProviderId?`. Riverpod provider. Override it on a `ProviderScope` when
  /// `main` or a test must inject a value.
  final CoachAiProviderId? lastSuccessProvider;
  /// The hide setup banner.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool hideSetupBanner;
  /// The live context.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `AiCoachLiveContext?`.
  final AiCoachLiveContext? liveContext;
  /// The lock live context.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool lockLiveContext;
  /// The cloud label.
  ///
  /// Final field. The value is fixed after initialization. Type `String?`.
  final String? cloudLabel;

  /// Returns a copy with the given fields replaced.
  ///
  /// Takes [messages], [busy], [lastSuccessProvider], [hideSetupBanner],
  /// [clearLastSuccessProvider], [liveContext], and 3 more arguments. Returns
  /// `CoachChatState`.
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

/// Riverpod notifier for the coach chat.
///
/// Extends `StateNotifier<CoachChatState>`. Public operations include
/// `CoachChatNotifier`, `adoptLiveContext`, `unlockLiveContext`,
/// `refreshLiveContext`, `dismissSetupBanner`, `submit`.
/// Assigning `state` notifies listeners. The notifier is disposed with its
/// provider.
class CoachChatNotifier extends StateNotifier<CoachChatState> {
  /// Creates a `CoachChatNotifier`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [CoachChatState].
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

  /// Unlocks live context.
  ///
  /// Synchronous. Checks `mounted` before touching the element across an async gap.
  /// Publishes a new state value to listeners. Returns immediately when `!mounted`.
  void unlockLiveContext() {
    if (!mounted) return;
    state = state.copyWith(lockLiveContext: false);
  }

  /// Refreshes live context.
  ///
  /// Returns `AiCoachLiveContext`. Publishes a new state value to listeners.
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

  /// Dismisses setup banner.
  ///
  /// Synchronous. Publishes a new state value to listeners.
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
        return 'Zkus brzy rošádu, ať je král v bezpečí, a vyvíjej figury do středu.';
      case 2:
        return 'Hledej taktické motivy — vidličky, vazy a špejly.';
      case 3:
        return 'Sleduj slabá pole a pěšcovou strukturu.';
      default:
        return 'Zkus počítat varianty aspoň tři tahy dopředu.';
    }
  }

  /// Submits.
  ///
  /// Takes [rawQuestion]. Returns `Future<void>`. Asynchronous. Some failures are
  /// caught inside the method; others propagate to the caller. Dependencies are
  /// read when this body runs and are not subscribed for rebuilds. Publishes a new
  /// state value to listeners. Returns immediately when `q.isEmpty`.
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

  /// True while a chosen provider still has no API key (or Ollama URL).
  ///
  /// Hidden after [dismissSetupBanner], and false when the chain is empty
  /// (offline tips) or any selected provider is already configured.
  bool shouldShowSetupBanner(PrefsRepository prefs) {
    if (state.hideSetupBanner) return false;
    if (prefs.coachAiPriority.isEmpty) return false;
    return !CoachAiCompletionService.anyProviderConfigured(prefs);
  }
}

/// The coach chat provider.
///
/// Final field. The value is fixed after initialization. State notifier provider of
/// `CoachChatNotifier` exposing `CoachChatState`. Created once per container and
/// disposed with it.
final coachChatProvider =
    StateNotifierProvider<CoachChatNotifier, CoachChatState>((ref) {
  return CoachChatNotifier(ref);
});
