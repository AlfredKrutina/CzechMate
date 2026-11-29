import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/context_l10n.dart';
import '../../core/widgets/glass_snackbar.dart';
import '../../core/widgets/quiet_list.dart';
import '../connection/board_session_notifier.dart';
import '../connection/board_session_state.dart';

/// Firmware time-control types the physical button may start.
const Map<int, String> kBoardNewGameTempos = <int, String>{
  1: '1+0',
  3: '2+1',
  4: '3+0',
  5: '3+2',
  6: '5+0',
  8: '10+0',
  10: '15+10',
  11: '30+0',
};

int boardNewGameTempoOrDefault(int? raw) =>
    kBoardNewGameTempos.containsKey(raw) ? raw! : 1;

/// Settings section: what the button on the wooden board starts.
class BoardNewGameButtonSection extends ConsumerStatefulWidget {
  const BoardNewGameButtonSection({super.key});

  @override
  ConsumerState<BoardNewGameButtonSection> createState() =>
      _BoardNewGameButtonSectionState();
}

class _BoardNewGameButtonSectionState
    extends ConsumerState<BoardNewGameButtonSection> {
  bool _busy = false;
  int? _pendingMode;
  int? _pendingTc;

  Future<void> _apply(int mode, int timeControlType) async {
    if (_busy) return;
    final session = ref.read(boardSessionNotifierProvider);
    if (session.transport == BoardTransport.none) {
      showAppSnackBar(
        context,
        context.l10n.settingsBoardNewGameNeedLink,
        errorStyle: true,
      );
      return;
    }
    setState(() {
      _busy = true;
      _pendingMode = mode;
      _pendingTc = timeControlType;
    });
    try {
      await ref
          .read(boardSessionNotifierProvider.notifier)
          .setBoardNewGameConfig(
            mode: mode,
            timeControlType: timeControlType,
          );
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pendingMode = null;
        _pendingTc = null;
      });
      showAppSnackBar(
        context,
        context.l10n.settingsBoardNewGameFailed,
        errorStyle: true,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final session = ref.watch(boardSessionNotifierProvider);
    final status = session.snapshot?.status;
    final echoed = _pendingMode != null &&
        status?.boardNewGameMode == _pendingMode &&
        status?.boardNewGameTc == _pendingTc;
    final mode = (!echoed && _pendingMode != null)
        ? _pendingMode!
        : (status?.boardNewGameMode ?? _pendingMode ?? 0);
    final tc = boardNewGameTempoOrDefault(
      (!echoed && _pendingTc != null) ? _pendingTc : status?.boardNewGameTc ?? _pendingTc,
    );
    final theme = Theme.of(context);

    Widget option({
      required int value,
      required String title,
    }) {
      final selected = mode == value;
      return QuietRow(
        icon: selected ? Icons.radio_button_checked : Icons.radio_button_off,
        title: title,
        onTap: _busy || selected
            ? null
            : () => _apply(
                  value,
                  value == 2
                      ? tc
                      : (status?.boardNewGameTc ?? _pendingTc ?? tc),
                ),
      );
    }

    return QuietGroup(
      title: l10n.settingsBoardNewGameTitle,
      children: [
        option(value: 0, title: l10n.settingsBoardNewGameNoTime),
        option(value: 1, title: l10n.settingsBoardNewGameLast),
        option(value: 2, title: l10n.settingsBoardNewGamePreset),
        if (mode == 2)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: DropdownButtonFormField<int>(
              key: ValueKey<int>(tc),
              initialValue: tc,
              decoration: InputDecoration(
                labelText: l10n.settingsBoardNewGameTempo,
                isDense: true,
              ),
              items: [
                for (final entry in kBoardNewGameTempos.entries)
                  DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value),
                  ),
              ],
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value == null || value == tc) return;
                      _apply(2, value);
                    },
            ),
          ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: LinearProgressIndicator(),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              l10n.settingsBoardNewGameHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}
