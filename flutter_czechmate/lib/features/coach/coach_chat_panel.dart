import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app_providers.dart';
import '../../core/layout/form_factor.dart';
import '../../core/widgets/animated_linear_busy_strip.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/widgets/pressable_scale.dart';
import '../../core/localization/context_l10n.dart';
import '../connection/board_session_notifier.dart';
import '../settings/coach_ai_settings_screen.dart';
import 'coach_chat_notifier.dart';

/// Shared AI coach chat — same conversation as the full-screen [CoachScreen].
class CoachChatPanel extends ConsumerStatefulWidget {
  /// Creates a `CoachChatPanel`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [embedded],
  /// [showDisconnectedBanner].
  const CoachChatPanel({
    super.key,
    this.embedded = false,
    this.showDisconnectedBanner = true,
  });

  /// When true (game side rail), use compact banners instead of [MaterialBanner].
  final bool embedded;

  /// The show disconnected banner.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool showDisconnectedBanner;

  /// Creates the mutable state paired with this widget.
  @override
  ConsumerState<CoachChatPanel> createState() => _CoachChatPanelState();
}

class _CoachChatPanelState extends ConsumerState<CoachChatPanel> {
  final _ctrl = TextEditingController();
  final _scrollCtrl = ScrollController();

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(coachChatProvider.notifier).refreshLiveContext();
    });
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_scrollCtrl.hasClients) return;
        _scrollCtrl.jumpTo(_scrollCtrl.position.maxScrollExtent);
      });
    });
  }

  Future<void> _send({bool fromShortcut = false}) async {
    final q = _ctrl.text.trim();
    if (q.isEmpty) {
      if (!mounted || fromShortcut) return;
      showAppSnackBar(context, context.l10n.coachChatTypeFirst);
      return;
    }
    _ctrl.clear();
    await ref.read(coachChatProvider.notifier).submit(q);
    if (mounted) _scrollToBottom();
  }

  /// Cmd+Enter (macOS) / Ctrl+Enter — send without newline.
  void _sendViaKeyboardShortcut() {
    final chat = ref.read(coachChatProvider);
    if (chat.busy || _ctrl.text.trim().isEmpty) return;
    _send(fromShortcut: true);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<CoachChatState>(coachChatProvider, (prev, next) {
      if (prev?.messages.length != next.messages.length) {
        _scrollToBottom();
      }
    });

    final prefs = ref.watch(prefsRepositoryProvider);
    final session = ref.watch(boardSessionNotifierProvider);
    final chat = ref.watch(coachChatProvider);
    final notifier = ref.read(coachChatProvider.notifier);
    final showSetup = notifier.shouldShowSetupBanner(prefs);
    final l10n = context.l10n;

    Widget panel = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showDisconnectedBanner && session.snapshot == null)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            color: Colors.orange.withValues(alpha: 0.12),
            child: Row(
              children: [
                const Icon(Icons.warning_amber, color: Colors.orange, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.coachDisconnectedBanner,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ],
            ),
          ),
        AnimatedLinearBusyStrip(busy: chat.busy, minHeight: 2),
        Expanded(
          child: chat.messages.isEmpty
              ? LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxHeight < 48) {
                      return const SizedBox.shrink();
                    }
                    if (showSetup) {
                      return _MissingKeyPlaceholder(
                        onDismiss: notifier.dismissSetupBanner,
                        onConfigure: () async {
                          await Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => const CoachAiSettingsScreen(),
                            ),
                          );
                          if (!context.mounted) return;
                          ref.invalidate(prefsRepositoryProvider);
                        },
                      );
                    }
                    final showIcon = constraints.maxHeight >= 120;
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showIcon) ...[
                              Icon(
                                Icons.school_outlined,
                                size: widget.embedded ? 40 : 64,
                                color: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: 0.45),
                              ),
                              const SizedBox(height: 8),
                            ],
                            Text(
                              widget.embedded
                                  ? l10n.coachEmptyPromptEmbedded
                                  : l10n.coachEmptyPromptFullscreen,
                              textAlign: TextAlign.center,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.bodyMedium,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final bubbleMax = widget.embedded
                        ? (constraints.maxWidth - 16).clamp(180.0, 340.0)
                        : (MediaQuery.sizeOf(context).width * 0.8)
                            .clamp(200.0, 560.0);
                    return ListView.builder(
                      key: ValueKey<int>(chat.messages.length),
                      controller: _scrollCtrl,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.all(10),
                      itemCount: chat.messages.length,
                      itemBuilder: (_, i) => CoachChatBubble(
                        msg: chat.messages[i],
                        maxWidth: bubbleMax,
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: EdgeInsets.only(
            left: 8,
            right: 8,
            bottom: MediaQuery.of(context).viewInsets.bottom + 8,
            top: 6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              CallbackShortcuts(
                bindings: {
                  const SingleActivator(LogicalKeyboardKey.enter, meta: true):
                      _sendViaKeyboardShortcut,
                  const SingleActivator(LogicalKeyboardKey.enter,
                      control: true): _sendViaKeyboardShortcut,
                  const SingleActivator(LogicalKeyboardKey.numpadEnter,
                      meta: true): _sendViaKeyboardShortcut,
                  const SingleActivator(LogicalKeyboardKey.numpadEnter,
                      control: true): _sendViaKeyboardShortcut,
                },
                child: Focus(
                  skipTraversal: false,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          decoration: InputDecoration(
                            hintText: widget.embedded
                                ? l10n.coachInputHintEmbedded
                                : l10n.coachInputHintFullscreen,
                            border: const OutlineInputBorder(),
                            isDense: true,
                          ),
                          maxLines: 3,
                          minLines: 1,
                          textInputAction: TextInputAction.newline,
                          onSubmitted: (_) => _send(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PressableScale(
                        child: FilledButton(
                          onPressed: (chat.busy || _ctrl.text.trim().isEmpty)
                              ? null
                              : () => _send(),
                          child: chat.busy
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child:
                                      CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.send),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (widget.embedded && isDesktopEmbedder()) {
      panel = Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: kDesktopCoachPanelMaxWidth),
          child: panel,
        ),
      );
    }
    return panel;
  }
}

/// Centered prompt shown only while the selected provider has no API key.
class _MissingKeyPlaceholder extends StatelessWidget {
  const _MissingKeyPlaceholder({
    required this.onDismiss,
    required this.onConfigure,
  });

  final VoidCallback onDismiss;
  final Future<void> Function() onConfigure;

  @override
  Widget build(BuildContext context) {
    final czech = Localizations.localeOf(context).languageCode == 'cs';
    return Stack(
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  czech
                      ? 'Chybí API klíč, takže trenér teď nemůže odpovídat.'
                      : 'An API key is missing, so the coach cannot reply right now.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () {
                    onConfigure();
                  },
                  child: Text(czech ? 'Nastavit klíč' : 'Set API key'),
                ),
              ],
            ),
          ),
        ),
        Align(
          alignment: Alignment.topRight,
          child: IconButton(
            tooltip: context.l10n.coachChatDismiss,
            onPressed: onDismiss,
            icon: const Icon(Icons.close),
          ),
        ),
      ],
    );
  }
}

/// Coach chat bubble.
///
/// Extends `StatelessWidget`. Public operations include `CoachChatBubble`, `build`.
/// Flutter rebuilds it when the configuration or a watched provider changes.
class CoachChatBubble extends StatelessWidget {
  /// Creates a `CoachChatBubble`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [msg],
  /// [maxWidth].
  const CoachChatBubble({
    super.key,
    required this.msg,
    required this.maxWidth,
  });

  /// The msg.
  ///
  /// Final field. The value is fixed after initialization. Type `CoachChatMessage`.
  final CoachChatMessage msg;
  /// The max width.
  ///
  /// Final field. The value is fixed after initialization. Type `double`.
  final double maxWidth;

  /// Builds the subtree for the current configuration.
  ///
  /// Takes [context]. Returns `Widget`.
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isUser = msg.isUser;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: msg.isError
              ? cs.errorContainer
              : isUser
                  ? cs.primaryContainer
                  : cs.surfaceContainerHigh,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(16),
            topRight: const Radius.circular(16),
            bottomLeft: Radius.circular(isUser ? 16 : 4),
            bottomRight: Radius.circular(isUser ? 4 : 16),
          ),
        ),
        child: SelectableText(
          msg.text,
          style: TextStyle(
            color: isUser ? cs.onPrimaryContainer : cs.onSurface,
          ),
        ),
      ),
    );
  }
}
