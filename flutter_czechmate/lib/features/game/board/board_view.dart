import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/localization/context_l10n.dart';
import '../../../core/models/game_status_models.dart';
import '../../../core/theme/app_motion.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/theme/glass_surface.dart';
import '../../../core/utils/board_algebraic.dart';
import '../../../core/utils/fen_board_parser.dart';
import '../../../l10n/app_localizations.dart';
import '../../board_ui/board_ui_state.dart';
import '../../shell/status_pill.dart';
import 'board_coordinates.dart';
import 'chess_piece_art.dart';

const Color _guideFrom = Color(0xCC5B8DEF);
const Color _guideTo = Color(0xCC3DDC97);
const Color _guideZone = Color(0x99E2B657);
const Color _missing = Color(0xCC22D3EE);
const Color _extra = Color(0xCCE5923A);
const Color _liftedFill = Color(0x99FFD54A);
const Color _liftedEdge = Color(0xFFFFF4C2);

/// Reads [BoardUiState] only. Input leaves the widget through callbacks so a
/// 2.5D/3D replacement can keep the same contract.
class BoardView extends StatefulWidget {
  const BoardView({
    super.key,
    required this.state,
    this.onSquareTap,
    this.onPromotionSelect,
    this.onVirtualMove,
  });

  final BoardUiState state;
  final ValueChanged<String>? onSquareTap;
  final ValueChanged<String>? onPromotionSelect;
  final void Function(String from, String to)? onVirtualMove;

  @override
  State<BoardView> createState() => _BoardViewState();
}

class _BoardViewState extends State<BoardView> with TickerProviderStateMixin {
  late final AnimationController _pulse;
  String? _selected;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncPulse();
  }

  @override
  void didUpdateWidget(BoardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state.fen != widget.state.fen ||
        oldWidget.state.flipped != widget.state.flipped) {
      _selected = null;
    }
    _syncPulse();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _syncPulse() {
    final show = _showsError(widget.state);
    if (!show || AppMotion.reduced(context)) {
      if (_pulse.isAnimating) _pulse.stop();
      _pulse.value = 1;
      return;
    }
    if (!_pulse.isAnimating) _pulse.repeat(reverse: true);
  }

  void _tap(String square) {
    widget.onSquareTap?.call(square);
    final selected = _selected;
    if (selected == null || selected == square) {
      setState(() => _selected = selected == square ? null : square);
      return;
    }
    setState(() => _selected = null);
    widget.onVirtualMove?.call(selected, square);
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final showError = _showsError(state);
    return LayoutBuilder(
      builder: (context, constraints) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showError) _ErrorBanner(overlay: state.errorOverlay),
            Expanded(
              child: LayoutBuilder(
                builder: (context, inner) {
                  final side = math.min(inner.maxWidth, inner.maxHeight);
                  return Align(
                    alignment: Alignment.topCenter,
                    child: SizedBox(
                      width: side,
                      height: side,
                      child: _BoardCanvas(
                        state: state,
                        side: side,
                        pulse: _pulse,
                        selected: _selected,
                        onSquareTap: _tap,
                        onPromotionSelect: widget.onPromotionSelect,
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

bool _showsError(BoardUiState state) {
  return state.boardState == BoardState.errorRecovery ||
      state.errorOverlay.active;
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.overlay});

  final ErrorOverlay overlay;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      child: GlassSurface(
        borderRadius: const BorderRadius.all(Radius.circular(16)),
        tint: AppPalette.recovery.withValues(alpha: 0.18),
        child: Text(
          _instruction(l10n, overlay),
          key: const ValueKey('error-instruction'),
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppPalette.recovery,
                fontWeight: FontWeight.w700,
              ),
        ),
      ),
    );
  }
}

String _instruction(AppLocalizations l10n, ErrorOverlay overlay) {
  return recoveryInstruction(
    l10n,
    ErrorStateJson(
      active: overlay.active,
      invalidPos: overlay.invalidPos,
      originalPos: overlay.originalPos,
      errorCount: overlay.errorCount,
      piece: overlay.piece,
    ),
  );
}

class _BoardCanvas extends StatelessWidget {
  const _BoardCanvas({
    required this.state,
    required this.side,
    required this.pulse,
    required this.selected,
    required this.onSquareTap,
    required this.onPromotionSelect,
  });

  final BoardUiState state;
  final double side;
  final Animation<double> pulse;
  final String? selected;
  final ValueChanged<String> onSquareTap;
  final ValueChanged<String>? onPromotionSelect;

  @override
  Widget build(BuildContext context) {
    final geometry = BoardGeometry.forSide(side);
    final matrix = boardFromPlacementFen(state.fen);
    final sq = geometry.square;
    final showError = _showsError(state);
    final showSetup = state.boardState == BoardState.setupRequired;
    final promo = state.boardState == BoardState.promotionPending;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (var row = 0; row < 8; row++)
          for (var col = 0; col < 8; col++)
            _square(
              geometry: geometry,
              matrix: matrix,
              row: row,
              col: col,
              size: sq,
              showError: showError,
              showSetup: showSetup,
            ),
        if (showError &&
            state.errorOverlay.invalidPos != null &&
            state.errorOverlay.originalPos != null)
          Positioned.fill(
            child: IgnorePointer(
              child: CustomPaint(
                key: const ValueKey('error-arrow'),
                painter: _ErrorArrowPainter(
                  from: _center(geometry, state.errorOverlay.invalidPos!),
                  to: _center(geometry, state.errorOverlay.originalPos!),
                  color: AppPalette.recovery,
                ),
              ),
            ),
          ),
        if (showSetup)
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: _SetupOverlay(diff: state.setupDiff),
          ),
        if (promo)
          _PromotionPicker(
            geometry: geometry,
            square: state.promotionSquare,
            fen: state.fen,
            flipped: state.flipped,
            onSelect: onPromotionSelect,
          ),
      ],
    );
  }

  Widget _square({
    required BoardGeometry geometry,
    required List<List<String>> matrix,
    required int row,
    required int col,
    required double size,
    required bool showError,
    required bool showSetup,
  }) {
    final algebraic = algebraicAt(
      flipped: state.flipped,
      screenRow: row,
      screenCol: col,
    );
    final piece = _glyph(matrix, algebraic);
    final light = isLightAlgebraicSquare(algebraic);
    return Positioned(
      left: geometry.boardRect.left + col * size,
      top: geometry.boardRect.top + row * size,
      width: size,
      height: size,
      child: GestureDetector(
        key: ValueKey('board-square-$algebraic'),
        onTap: () => onSquareTap(algebraic),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: light ? AppColors.lightSquare : AppColors.darkSquare,
          ),
          child: Stack(
            fit: StackFit.expand,
            children: [
              ..._marks(
                algebraic,
                showError: showError,
                showSetup: showSetup,
              ),
              if (piece.isNotEmpty)
                ChessPieceArt(
                  fenGlyph: piece,
                  squareSide: size,
                  algebraic: algebraic,
                ),
              if (showError && algebraic == state.errorOverlay.invalidPos)
                IgnorePointer(child: _PulsingError(animation: pulse)),
              if (algebraic == state.liftedSquare)
                const IgnorePointer(
                  child: DecoratedBox(
                    key: ValueKey('highlight-lifted'),
                    decoration: BoxDecoration(
                      color: _liftedFill,
                      border: Border.fromBorderSide(
                        BorderSide(color: _liftedEdge, width: 4),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _marks(
    String algebraic, {
    required bool showError,
    required bool showSetup,
  }) {
    final marks = <Widget>[];
    final last = state.lastMove;
    if (last != null && (algebraic == last.from || algebraic == last.to)) {
      marks.add(_tint(
        AppColors.lastMove,
        ValueKey(
          algebraic == last.from ? 'highlight-last-from' : 'highlight-last-to',
        ),
      ));
    }
    final guide = state.guideOverlay;
    if (guide != null) {
      if (guide.zone.contains(algebraic) &&
          algebraic != guide.from &&
          algebraic != guide.to) {
        marks.add(_tint(_guideZone, ValueKey('highlight-guide-zone-$algebraic')));
      }
      if (algebraic == guide.from) {
        marks.add(_tint(_guideFrom, const ValueKey('highlight-guide-from')));
      }
      if (algebraic == guide.to) {
        marks.add(_tint(_guideTo, const ValueKey('highlight-guide-to')));
      }
    }
    if (showSetup) {
      if (state.setupDiff.missing.contains(algebraic)) {
        marks.add(_tint(_missing, ValueKey('highlight-missing-$algebraic')));
      }
      if (state.setupDiff.extra.contains(algebraic)) {
        marks.add(_tint(_extra, ValueKey('highlight-extra-$algebraic')));
      }
    }
    if (algebraic == selected) {
      marks.add(_tint(AppColors.validMove, const ValueKey('highlight-selected')));
    }
    return marks;
  }

  Widget _tint(Color color, Key key) {
    return IgnorePointer(
      child: ColoredBox(key: key, color: color),
    );
  }

  Offset _center(BoardGeometry geometry, String algebraic) {
    final coords = screenCoordsFromAlgebraic(
      flipped: state.flipped,
      algebraic: algebraic,
    );
    final size = geometry.square;
    return Offset(
      geometry.boardRect.left + (coords.$2 + 0.5) * size,
      geometry.boardRect.top + (coords.$1 + 0.5) * size,
    );
  }
}

String _glyph(List<List<String>> matrix, String algebraic) {
  if (algebraic.length < 2 || matrix.length != 8) return '';
  final col = algebraic.codeUnitAt(0) - 97;
  final rank = int.tryParse(algebraic.substring(1)) ?? 0;
  final row = 8 - rank;
  if (row < 0 || row > 7 || col < 0 || col > 7) return '';
  if (matrix[row].length <= col) return '';
  return matrix[row][col];
}

class _PulsingError extends StatelessWidget {
  const _PulsingError({required this.animation});

  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        final t = animation.value;
        final fill = Color.lerp(
          const Color(0x66B42318),
          const Color(0xE6FF5A4A),
          t,
        )!;
        final edge = Color.lerp(
          AppPalette.recovery,
          const Color(0xFFFFD0C8),
          t,
        )!;
        return DecoratedBox(
          key: const ValueKey('highlight-error'),
          decoration: BoxDecoration(
            color: fill,
            border: Border.fromBorderSide(BorderSide(color: edge, width: 3)),
          ),
        );
      },
    );
  }
}

class _SetupOverlay extends StatelessWidget {
  const _SetupOverlay({required this.diff});

  final SetupDiff diff;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return GlassSurface(
      key: const ValueKey('setup-overlay'),
      borderRadius: const BorderRadius.all(Radius.circular(16)),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            l10n.setupModePiecePlacementTitle,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
          ),
          if (diff.missing.isNotEmpty)
            _SetupRow(
              color: _missing,
              squares: diff.missing,
              squareKeyPrefix: 'setup-missing',
            ),
          if (diff.extra.isNotEmpty)
            _SetupRow(
              color: _extra,
              squares: diff.extra,
              squareKeyPrefix: 'setup-extra',
            ),
        ],
      ),
    );
  }
}

class _SetupRow extends StatelessWidget {
  const _SetupRow({
    required this.color,
    required this.squares,
    required this.squareKeyPrefix,
  });

  final Color color;
  final List<String> squares;
  final String squareKeyPrefix;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        children: [
          Container(
            width: 14,
            height: 14,
            decoration: BoxDecoration(
              color: color,
              borderRadius: const BorderRadius.all(Radius.circular(3)),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Wrap(
              spacing: 8,
              children: [
                for (final square in squares)
                  Text(
                    square,
                    key: ValueKey('$squareKeyPrefix-$square'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                          color: color,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _PromotionPicker extends StatelessWidget {
  const _PromotionPicker({
    required this.geometry,
    required this.square,
    required this.fen,
    required this.flipped,
    required this.onSelect,
  });

  final BoardGeometry geometry;
  final String? square;
  final String fen;
  final bool flipped;
  final ValueChanged<String>? onSelect;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final white = _promotingWhite(fen, square);
    final choices = <({String letter, String label, String glyph})>[
      (letter: 'q', label: l10n.gamePromotionQueen, glyph: white ? 'Q' : 'q'),
      (letter: 'r', label: l10n.gamePromotionRook, glyph: white ? 'R' : 'r'),
      (letter: 'b', label: l10n.gamePromotionBishop, glyph: white ? 'B' : 'b'),
      (letter: 'n', label: l10n.gamePromotionKnight, glyph: white ? 'N' : 'n'),
    ];
    const cardWidth = 248.0;
    const cardHeight = 92.0;
    final origin = _origin(cardWidth, cardHeight);
    return Positioned(
      left: origin.dx,
      top: origin.dy,
      width: cardWidth,
      height: cardHeight,
      child: GlassSurface(
        key: const ValueKey('promotion-picker'),
        borderRadius: const BorderRadius.all(Radius.circular(18)),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Material(
          type: MaterialType.transparency,
          child: Row(
            children: [
              for (final choice in choices)
                Expanded(
                  child: InkWell(
                    key: ValueKey('promotion-${choice.letter}'),
                    onTap: () => onSelect?.call(choice.letter),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        ChessPieceArt(
                          fenGlyph: choice.glyph,
                          squareSide: 36,
                          algebraic: square ?? 'e8',
                        ),
                        Text(
                          choice.label,
                          key: ValueKey('promotion-label-${choice.letter}'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelLarge,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Offset _origin(double cardWidth, double cardHeight) {
    final side = geometry.side;
    final target = square;
    if (target == null || target.length < 2) {
      return Offset((side - cardWidth) / 2, (side - cardHeight) / 2);
    }
    final coords = screenCoordsFromAlgebraic(
      flipped: flipped,
      algebraic: target,
    );
    if (coords.$1 < 0 || coords.$2 < 0) {
      return Offset((side - cardWidth) / 2, (side - cardHeight) / 2);
    }
    final size = geometry.square;
    final squareLeft = geometry.boardRect.left + coords.$2 * size;
    final squareTop = geometry.boardRect.top + coords.$1 * size;
    var left = squareLeft + size / 2 - cardWidth / 2;
    left = left.clamp(0.0, math.max(0.0, side - cardWidth));
    var top = squareTop - cardHeight - 6;
    if (top < 0) {
      top = math.min(squareTop + size + 6, math.max(0.0, side - cardHeight));
    }
    return Offset(left, top);
  }
}

bool _promotingWhite(String fen, String? square) {
  if (square != null) {
    final glyph = _glyph(boardFromPlacementFen(fen), square);
    if (glyph.isNotEmpty) return pieceIsWhiteFromFen(glyph);
  }
  final parts = fen.split(' ');
  if (parts.length > 1 && parts[1].startsWith('b')) return false;
  return true;
}

class _ErrorArrowPainter extends CustomPainter {
  const _ErrorArrowPainter({
    required this.from,
    required this.to,
    required this.color,
  });

  final Offset from;
  final Offset to;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (from == to) return;
    final shaft = Paint()
      ..color = color
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(from, to, shaft);
    final angle = math.atan2(to.dy - from.dy, to.dx - from.dx);
    const length = 14.0;
    final head = Paint()
      ..color = color
      ..strokeWidth = 4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      to,
      Offset(
        to.dx - length * math.cos(angle - 0.45),
        to.dy - length * math.sin(angle - 0.45),
      ),
      head,
    );
    canvas.drawLine(
      to,
      Offset(
        to.dx - length * math.cos(angle + 0.45),
        to.dy - length * math.sin(angle + 0.45),
      ),
      head,
    );
  }

  @override
  bool shouldRepaint(_ErrorArrowPainter oldDelegate) {
    return from != oldDelegate.from ||
        to != oldDelegate.to ||
        color != oldDelegate.color;
  }
}
