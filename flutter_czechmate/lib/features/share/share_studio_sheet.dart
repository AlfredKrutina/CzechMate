import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/localization/context_l10n.dart';
import '../../l10n/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/fen_board_parser.dart';
import '../game/report/export_board_preview.dart';
import 'game_gif_exporter.dart';
import 'game_share_metrics.dart';
import 'share_pgn.dart';

/// Swipeable Strava-style cards. Aspect is chosen separately.
enum ShareCardTemplate { glass, obsidian, editorial, poster }

/// Feed, portrait, or story frame for the share card and the replay.
enum ShareCardAspect { square, portrait, story }

/// Blocks the player can hide before the PNG export.
enum ShareCardToggle {
  /// The result and ECO value.
  ///
  /// One case of `ShareCardToggle`.
  resultAndEco,
  /// The Elo and accuracy value.
  ///
  /// One case of `ShareCardToggle`.
  eloAndAccuracy,
  /// The eval graph value.
  ///
  /// One case of `ShareCardToggle`.
  evalGraph,
  /// The final position value.
  ///
  /// One case of `ShareCardToggle`.
  finalPosition,
  /// The highlights value.
  ///
  /// One case of `ShareCardToggle`.
  highlights,
  /// The time and length value.
  ///
  /// One case of `ShareCardToggle`.
  timeAndLength,
  /// The watermark value.
  ///
  /// One case of `ShareCardToggle`.
  watermark,
}

/// Share game summary.
///
/// Public operations include `ShareGameSummary`.
class ShareGameSummary {
  /// Creates a `ShareGameSummary`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [whiteName],
  /// [blackName], [result], [eco], [openingName], [timeControl], and 2 more
  /// arguments.
  const ShareGameSummary({
    required this.whiteName,
    required this.blackName,
    required this.result,
    required this.eco,
    required this.openingName,
    required this.timeControl,
    required this.length,
    required this.finalFen,
    this.dateLabel = '',
    this.pgnDate = '',
    this.reasonLabel = '',
    this.resultCode = '',
    this.sans = const [],
    this.whiteClock = '',
    this.blackClock = '',
    this.whiteCaptured = '',
    this.blackCaptured = '',
    this.lastFrom,
    this.lastTo,
  });

  /// The white name.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String whiteName;
  /// The black name.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String blackName;
  /// The result.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String result;
  /// The ECO.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String eco;
  /// The opening name.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String openingName;
  /// The time control.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String timeControl;
  /// The length.
  ///
  /// Final field. The value is fixed after initialization. Type `Duration`.
  final Duration length;
  /// The final FEN.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String finalFen;

  /// Local date, or empty.
  final String dateLabel;

  /// PGN `YYYY.MM.DD`, or empty.
  final String pgnDate;

  /// Localized end reason, such as mat or resignation.
  final String reasonLabel;

  /// `1-0`, `0-1`, `1/2-1/2`, or `*`.
  final String resultCode;

  /// SAN or UCI plies in order.
  final List<String> sans;

  /// Remaining white time, `m:ss`.
  final String whiteClock;

  /// Remaining black time, `m:ss`.
  final String blackClock;

  /// Pieces White has captured.
  final String whiteCaptured;

  /// Pieces Black has captured.
  final String blackCaptured;

  /// Last-move origin.
  final String? lastFrom;

  /// Last-move destination.
  final String? lastTo;
}

/// Share Studio. PNG export captures the visible card through [RepaintBoundary].
class ShareStudioSheet extends StatefulWidget {
  /// Creates a `ShareStudioSheet`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [key], [metrics],
  /// [game], [onClose].
  const ShareStudioSheet({
    super.key,
    required this.metrics,
    required this.game,
    this.onClose,
  });

  /// The metrics.
  ///
  /// Final field. The value is fixed after initialization. Type `GameShareMetrics`.
  final GameShareMetrics metrics;
  /// The game.
  ///
  /// Final field. The value is fixed after initialization. Type `ShareGameSummary`.
  final ShareGameSummary game;
  /// The on close.
  ///
  /// Final field. The value is fixed after initialization. Type `VoidCallback?`.
  final VoidCallback? onClose;

  /// Fills the template for key.
  ///
  /// Takes [name]. Returns `ValueKey<String>`.
  static ValueKey<String> templateKey(ShareCardTemplate template) =>
      ValueKey('share-template-${template.name}');

  /// Toggles key.
  ///
  /// Takes [name]. Returns `ValueKey<String>`.
  static ValueKey<String> toggleKey(ShareCardToggle toggle) =>
      ValueKey('share-toggle-${toggle.name}');

  /// Sections key.
  ///
  /// Takes [name]. Returns `ValueKey<String>`.
  static ValueKey<String> sectionKey(ShareCardToggle toggle) =>
      ValueKey('share-section-${toggle.name}');

  /// Dots key.
  ///
  /// Takes [index]. Returns `ValueKey<String>`.
  static ValueKey<String> dotKey(int index) => ValueKey('share-dot-$index');

  /// The pages key.
  ///
  /// Compile-time constant. Type `Key`.
  static const Key pagesKey = Key('share-studio-pages');

  /// Opens.
  ///
  /// Takes [context], [metrics], [game]. Returns `Future<void>`. Asynchronous. The
  /// future completes when the work finishes, and uncaught errors propagate to the
  /// caller. Changes the navigator stack.
  static Future<void> open(
    BuildContext context, {
    required GameShareMetrics metrics,
    required ShareGameSummary game,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final height = MediaQuery.sizeOf(sheetContext).height * 0.94;
        return SizedBox(
          height: height,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            child: ShareStudioSheet(
              metrics: metrics,
              game: game,
              onClose: () => Navigator.of(sheetContext).pop(),
            ),
          ),
        );
      },
    );
  }

  /// Creates the mutable state paired with this widget.
  @override
  State<ShareStudioSheet> createState() => _ShareStudioSheetState();
}

class _ShareStudioSheetState extends State<ShareStudioSheet> {
  final PageController _page = PageController();
  final List<GlobalKey> _boundaries = List<GlobalKey>.generate(
    ShareCardTemplate.values.length,
    (_) => GlobalKey(),
  );
  final Set<ShareCardToggle> _on = {...ShareCardToggle.values};
  int _index = 0;
  bool _exporting = false;
  ShareCardAspect _aspect = ShareCardAspect.portrait;
  ShareBoardSkin _skin = ShareBoardSkin.wood;
  bool _whiteBottom = true;
  ShareGifTempo _tempo = ShareGifTempo.x1;
  int _gifDone = 0;
  int _gifTotal = 0;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  void _go(int index) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    _page.animateToPage(
      index,
      duration: reduce ? Duration.zero : const Duration(milliseconds: 320),
      curve: Curves.easeOutCubic,
    );
  }

  double get _frameAspect {
    return switch (_aspect) {
      ShareCardAspect.square => 1,
      ShareCardAspect.portrait => 4 / 5,
      ShareCardAspect.story => 9 / 16,
    };
  }

  ShareGifAspect get _gifAspect {
    return switch (_aspect) {
      ShareCardAspect.square => ShareGifAspect.square,
      ShareCardAspect.portrait => ShareGifAspect.portrait,
      ShareCardAspect.story => ShareGifAspect.stories,
    };
  }

  (Color, Color) get _squareColors {
    return switch (_skin) {
      ShareBoardSkin.wood => (const Color(0xFFEED9B5), const Color(0xFFB58863)),
      ShareBoardSkin.slate => (const Color(0xFFC5CED6), const Color(0xFF5C6B73)),
    };
  }

  String _pgnText() {
    final game = widget.game;
    final code = game.resultCode.trim().isNotEmpty
        ? game.resultCode
        : game.result;
    return buildSharePgn(
      white: game.whiteName,
      black: game.blackName,
      result: code,
      moves: game.sans,
      eco: game.eco,
      opening: game.openingName,
      date: game.pgnDate,
      timeControl: game.timeControl,
    );
  }

  void _snack(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<void> _exportGif() async {
    if (_exporting) return;
    final l10n = context.l10n;
    if (widget.game.sans.isEmpty) {
      _snack(l10n.shareStudioNoMoves);
      return;
    }
    setState(() {
      _exporting = true;
      _gifDone = 0;
      _gifTotal = widget.game.sans.length + 1;
    });
    try {
      await GameGifExporter.share(
        GameGifExportRequest(
          sanMoves: widget.game.sans,
          aspect: _gifAspect,
          tempo: _tempo,
          showEvalBar: _on.contains(ShareCardToggle.evalGraph),
          showClosingCard: true,
          whiteEvalCp: [
            for (final point in widget.metrics.evalCurve) point.whiteCp,
          ],
          resultLabel: widget.game.resultCode.trim().isNotEmpty
              ? widget.game.resultCode
              : widget.game.result,
          squarePixels: 28,
          blackAtBottom: !_whiteBottom,
          boardSkin: _skin,
        ),
        text: 'CzechMate',
        onProgress: (done, total) {
          if (!mounted) return;
          setState(() {
            _gifDone = done;
            _gifTotal = total;
          });
        },
      );
    } catch (_) {
      if (mounted) _snack(l10n.shareStudioGifFailed);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _sharePgn() async {
    if (_exporting) return;
    final l10n = context.l10n;
    if (widget.game.sans.isEmpty) {
      _snack(l10n.shareStudioNoMoves);
      return;
    }
    setState(() => _exporting = true);
    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/czechmate-game.pgn');
      await file.writeAsBytes(utf8.encode(_pgnText()), flush: true);
      if (!mounted) return;
      await Share.shareXFiles(
        <XFile>[
          XFile(
            file.path,
            mimeType: 'application/x-chess-pgn',
            name: 'czechmate-game.pgn',
          ),
        ],
        text: l10n.sharePgnSubject,
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _copyPgn() async {
    final l10n = context.l10n;
    await Clipboard.setData(ClipboardData(text: _pgnText()));
    if (!mounted) return;
    _snack(l10n.shareStudioCopiedPgn);
  }

  Future<void> _copyFen() async {
    final l10n = context.l10n;
    await Clipboard.setData(ClipboardData(text: widget.game.finalFen));
    if (!mounted) return;
    _snack(l10n.shareStudioCopiedFen);
  }

  Future<void> _exportPng() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _boundaries[_index].currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return;
      final raster = await boundary.toImage(pixelRatio: 3);
      if (!mounted) return;
      final data = await raster.toByteData(format: ui.ImageByteFormat.png);
      if (data == null || !mounted) return;
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/czechmate-share.png');
      await file.writeAsBytes(data.buffer.asUint8List(), flush: true);
      if (!mounted) return;
      await Share.shareXFiles(
        <XFile>[
          XFile(
            file.path,
            mimeType: 'image/png',
            name: 'czechmate-share.png',
          ),
        ],
        text: 'CzechMate',
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final copy = _ShareCopy.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: AppPalette.obsidian,
      child: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      copy.title,
                      style: AppType.tabular(
                        Theme.of(context).textTheme.titleMedium ??
                            const TextStyle(fontSize: 18),
                      ).copyWith(color: scheme.onSurface),
                    ),
                  ),
                  Text(
                    copy.page(_index, ShareCardTemplate.values.length),
                    style: AppType.tabular(
                      TextStyle(color: scheme.onSurfaceVariant, fontSize: 13),
                    ),
                  ),
                  if (widget.onClose != null)
                    IconButton(
                      onPressed: widget.onClose,
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
            Expanded(
              flex: 5,
              child: PageView.builder(
                key: ShareStudioSheet.pagesKey,
                controller: _page,
                itemCount: ShareCardTemplate.values.length,
                onPageChanged: (index) => setState(() => _index = index),
                itemBuilder: (context, index) {
                  final template = ShareCardTemplate.values[index];
                  return Center(
                    child: RepaintBoundary(
                      key: _boundaries[index],
                      child: AspectRatio(
                        aspectRatio: _frameAspect,
                        child: _ShareCard(
                          key: ShareStudioSheet.templateKey(template),
                          template: template,
                          metrics: widget.metrics,
                          game: widget.game,
                          enabled: _on,
                          copy: copy,
                          whiteBottom: _whiteBottom,
                          squares: _squareColors,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                for (var i = 0; i < ShareCardTemplate.values.length; i++)
                  IconButton(
                    key: ShareStudioSheet.dotKey(i),
                    visualDensity: VisualDensity.compact,
                    tooltip: copy.templateName(ShareCardTemplate.values[i]),
                    onPressed: () => _go(i),
                    icon: Icon(
                      Icons.circle,
                      size: i == _index ? 9 : 6,
                      color: i == _index ? AppPalette.gold : AppPalette.offline,
                    ),
                  ),
              ],
            ),
            Expanded(
              flex: 4,
              child: Column(
                children: [
                  if (_exporting && _gifTotal > 0)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          LinearProgressIndicator(
                            value: _gifTotal == 0
                                ? null
                                : (_gifDone / _gifTotal).clamp(0, 1),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            context.l10n.shareStudioGifWorking(
                              _gifDone,
                              _gifTotal,
                            ),
                            style: TextStyle(
                              color: scheme.onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  SizedBox(
                    height: 42,
                    child: _StudioChoices(
                      l10n: context.l10n,
                      template: ShareCardTemplate.values[_index],
                      aspect: _aspect,
                      skin: _skin,
                      whiteBottom: _whiteBottom,
                      tempo: _tempo,
                      onTemplate: (template) => _go(template.index),
                      onAspect: (value) => setState(() => _aspect = value),
                      onSkin: (value) => setState(() => _skin = value),
                      onWhiteBottom: (value) =>
                          setState(() => _whiteBottom = value),
                      onTempo: (value) => setState(() => _tempo = value),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      children: [
                        for (final toggle in ShareCardToggle.values)
                          SwitchListTile(
                            key: ShareStudioSheet.toggleKey(toggle),
                            visualDensity: VisualDensity.compact,
                            value: _on.contains(toggle),
                            activeThumbColor: AppPalette.gold,
                            title: Text(copy.toggleLabel(toggle)),
                            onChanged: (value) {
                              setState(() {
                                if (value) {
                                  _on.add(toggle);
                                } else {
                                  _on.remove(toggle);
                                }
                              });
                            },
                          ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: Column(
                      children: [
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            onPressed: _exporting ? null : _exportPng,
                            icon: const Icon(Icons.ios_share),
                            label: Text(copy.sharePng),
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          alignment: WrapAlignment.center,
                          children: [
                            OutlinedButton(
                              onPressed: _exporting ? null : _exportGif,
                              child: Text(context.l10n.shareStudioShareGif),
                            ),
                            OutlinedButton(
                              onPressed: _exporting ? null : _sharePgn,
                              child: Text(context.l10n.shareStudioSharePgn),
                            ),
                            TextButton(
                              onPressed: _exporting ? null : _copyPgn,
                              child: Text(context.l10n.shareStudioCopyPgn),
                            ),
                            TextButton(
                              onPressed: _exporting ? null : _copyFen,
                              child: Text(context.l10n.shareStudioCopyFen),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ShareCard extends StatelessWidget {
  const _ShareCard({
    super.key,
    required this.template,
    required this.metrics,
    required this.game,
    required this.enabled,
    required this.copy,
    required this.whiteBottom,
    required this.squares,
  });

  final ShareCardTemplate template;
  final GameShareMetrics metrics;
  final ShareGameSummary game;
  final Set<ShareCardToggle> enabled;
  final _ShareCopy copy;
  final bool whiteBottom;
  final (Color, Color) squares;

  bool _has(ShareCardToggle toggle) => enabled.contains(toggle);

  @override
  Widget build(BuildContext context) {
    final colors = _CardColors.of(template, game.result);
    final accuracy = metrics.accuracyPercent.toStringAsFixed(1);
    final showGraph = _has(ShareCardToggle.evalGraph);
    final showBoard = _has(ShareCardToggle.finalPosition);
    final l10n = context.l10n;
    final clocks = [
      if (game.whiteClock.isNotEmpty) game.whiteClock,
      if (game.blackClock.isNotEmpty) game.blackClock,
    ].join(' – ');
    return Container(
      decoration: colors.decoration,
      clipBehavior: Clip.antiAlias,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            copy.templateName(template),
            style: TextStyle(
              color: colors.accent,
              fontSize: 11,
              letterSpacing: 1.8,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (_has(ShareCardToggle.resultAndEco)) ...[
            const SizedBox(height: 8),
            KeyedSubtree(
              key: ShareStudioSheet.sectionKey(ShareCardToggle.resultAndEco),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${game.eco}  ${game.openingName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.muted, fontSize: 12),
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Flexible(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: colors.accent.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: colors.accent.withValues(alpha: 0.7),
                            ),
                          ),
                          child: Text(
                            game.result,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: colors.ink,
                              fontSize: template == ShareCardTemplate.poster
                                  ? 22
                                  : 18,
                              fontWeight: FontWeight.w800,
                              height: 1,
                            ),
                          ),
                        ),
                      ),
                      if (game.resultCode.isNotEmpty &&
                          game.resultCode != game.result) ...[
                        const SizedBox(width: 8),
                        Text(
                          game.resultCode,
                          style: TextStyle(
                            color: colors.accent,
                            fontWeight: FontWeight.w800,
                            fontFeatures: AppType.tabularFeatures,
                          ),
                        ),
                      ],
                      const SizedBox(width: 8),
                      Text(
                        l10n.shareStudioMoveCount(metrics.moves.length),
                        style: TextStyle(color: colors.muted, fontSize: 12),
                      ),
                    ],
                  ),
                  if (game.reasonLabel.isNotEmpty &&
                      game.reasonLabel != game.result)
                    Text(
                      game.reasonLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: colors.muted, fontSize: 12),
                    ),
                  if (game.dateLabel.isNotEmpty)
                    Text(
                      game.dateLabel,
                      style: TextStyle(color: colors.muted, fontSize: 11),
                    ),
                  const SizedBox(height: 4),
                  Text(
                    '${game.whiteName}${_cap(game.whiteCaptured)}  ·  ${game.blackName}${_cap(game.blackCaptured)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.ink, fontSize: 13),
                  ),
                ],
              ),
            ),
          ],
          if (_has(ShareCardToggle.eloAndAccuracy)) ...[
            const SizedBox(height: 10),
            KeyedSubtree(
              key: ShareStudioSheet.sectionKey(ShareCardToggle.eloAndAccuracy),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${metrics.performanceElo}',
                    style: TextStyle(
                      color: colors.ink,
                      fontSize: template == ShareCardTemplate.editorial ? 44 : 32,
                      fontWeight: FontWeight.w700,
                      height: 0.9,
                      letterSpacing: -1.2,
                      fontFeatures: AppType.tabularFeatures,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '$accuracy%',
                      style: TextStyle(
                        color: colors.accent,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        fontFeatures: AppType.tabularFeatures,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (showGraph || showBoard)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  children: [
                    if (showGraph)
                      Expanded(
                        child: KeyedSubtree(
                          key: ShareStudioSheet.sectionKey(
                            ShareCardToggle.evalGraph,
                          ),
                          child: CustomPaint(
                            painter: EvalCurvePainter(
                              points: metrics.evalCurve,
                              onLight: colors.light,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    if (showBoard)
                      Expanded(
                        flex: showGraph ? 3 : 1,
                        child: KeyedSubtree(
                          key: ShareStudioSheet.sectionKey(
                            ShareCardToggle.finalPosition,
                          ),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final side = constraints.maxWidth <
                                      constraints.maxHeight
                                  ? constraints.maxWidth
                                  : constraints.maxHeight;
                              return Center(
                                child: SizedBox(
                                  width: side,
                                  height: side,
                                  child: ExportBoardPreview(
                                    cells: boardFromPlacementFen(game.finalFen),
                                    flip: !whiteBottom,
                                    lightSquare: squares.$1,
                                    darkSquare: squares.$2,
                                    padding: 0,
                                    highlightFrom: game.lastFrom,
                                    highlightTo: game.lastTo,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            )
          else
            const Spacer(),
          if (_has(ShareCardToggle.highlights))
            KeyedSubtree(
              key: ShareStudioSheet.sectionKey(ShareCardToggle.highlights),
              child: Text(
                '!! ${metrics.brilliant}    ?! ${metrics.inaccuracy}    ? ${metrics.mistake}    ?? ${metrics.blunder}',
                style: TextStyle(
                  color: colors.ink,
                  fontSize: 12,
                  fontFeatures: AppType.tabularFeatures,
                ),
              ),
            ),
          if (_has(ShareCardToggle.timeAndLength))
            KeyedSubtree(
              key: ShareStudioSheet.sectionKey(ShareCardToggle.timeAndLength),
              child: Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  clocks.isEmpty
                      ? '${game.timeControl}  ·  ${formatShareDuration(game.length)}'
                      : '${game.timeControl}  ·  ${formatShareDuration(game.length)}  ·  $clocks',
                  style: TextStyle(color: colors.muted, fontSize: 12),
                ),
              ),
            ),
          if (_has(ShareCardToggle.watermark))
            KeyedSubtree(
              key: ShareStudioSheet.sectionKey(ShareCardToggle.watermark),
              child: Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  'CzechMate',
                  style: TextStyle(
                    color: colors.accent,
                    fontSize: 12,
                    letterSpacing: 1.4,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

String _cap(String glyphs) => glyphs.isEmpty ? '' : ' $glyphs';

class _StudioChoices extends StatelessWidget {
  const _StudioChoices({
    required this.l10n,
    required this.template,
    required this.aspect,
    required this.skin,
    required this.whiteBottom,
    required this.tempo,
    required this.onTemplate,
    required this.onAspect,
    required this.onSkin,
    required this.onWhiteBottom,
    required this.onTempo,
  });

  final AppLocalizations l10n;
  final ShareCardTemplate template;
  final ShareCardAspect aspect;
  final ShareBoardSkin skin;
  final bool whiteBottom;
  final ShareGifTempo tempo;
  final ValueChanged<ShareCardTemplate> onTemplate;
  final ValueChanged<ShareCardAspect> onAspect;
  final ValueChanged<ShareBoardSkin> onSkin;
  final ValueChanged<bool> onWhiteBottom;
  final ValueChanged<ShareGifTempo> onTempo;

  @override
  Widget build(BuildContext context) {
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      children: [
        _chip(l10n.shareStudioStyleGlass, template == ShareCardTemplate.glass,
            () => onTemplate(ShareCardTemplate.glass)),
        _chip(l10n.shareStudioStyleWood, template == ShareCardTemplate.poster,
            () => onTemplate(ShareCardTemplate.poster)),
        _chip(
          l10n.shareStudioStyleMinimal,
          template == ShareCardTemplate.editorial,
          () => onTemplate(ShareCardTemplate.editorial),
        ),
        _chip(l10n.shareStudioAspectSquare, aspect == ShareCardAspect.square,
            () => onAspect(ShareCardAspect.square)),
        _chip(
          l10n.shareStudioAspectPortrait,
          aspect == ShareCardAspect.portrait,
          () => onAspect(ShareCardAspect.portrait),
        ),
        _chip(l10n.shareStudioAspectStory, aspect == ShareCardAspect.story,
            () => onAspect(ShareCardAspect.story)),
        _chip(l10n.shareStudioBoardWood, skin == ShareBoardSkin.wood,
            () => onSkin(ShareBoardSkin.wood)),
        _chip(l10n.shareStudioBoardSlate, skin == ShareBoardSkin.slate,
            () => onSkin(ShareBoardSkin.slate)),
        _chip(l10n.shareStudioWhiteBottom, whiteBottom, () => onWhiteBottom(true)),
        _chip(l10n.shareStudioBlackBottom, !whiteBottom,
            () => onWhiteBottom(false)),
        _chip(l10n.shareStudioTempoHalf, tempo == ShareGifTempo.x05,
            () => onTempo(ShareGifTempo.x05)),
        _chip(l10n.shareStudioTempoNormal, tempo == ShareGifTempo.x1,
            () => onTempo(ShareGifTempo.x1)),
        _chip(l10n.shareStudioTempoFast, tempo == ShareGifTempo.x2,
            () => onTempo(ShareGifTempo.x2)),
      ],
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        visualDensity: VisualDensity.compact,
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        onSelected: (_) => onTap(),
      ),
    );
  }
}

class _CardColors {
  const _CardColors({
    required this.ink,
    required this.muted,
    required this.accent,
    required this.decoration,
    required this.light,
    required this.glass,
  });

  final Color ink;
  final Color muted;
  final Color accent;
  final BoxDecoration decoration;
  final bool light;
  final bool glass;

  static _CardColors of(ShareCardTemplate template, String result) {
    final glow = _glow(result);
    switch (template) {
      case ShareCardTemplate.glass:
        return _CardColors(
          ink: const Color(0xFFF7F4EC),
          muted: const Color(0xD9F7F4EC),
          accent: AppPalette.gold,
          light: false,
          glass: true,
          decoration: BoxDecoration(
            color: const Color(0x00000000),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0x66FFFFFF)),
          ),
        );
      case ShareCardTemplate.obsidian:
        return _CardColors(
          ink: const Color(0xFFF2F4F7),
          muted: const Color(0xFFA3A9B2),
          accent: AppPalette.gold,
          light: false,
          glass: false,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: RadialGradient(
              center: const Alignment(0.85, -0.9),
              radius: 1.15,
              colors: <Color>[
                glow.withValues(alpha: 0.55),
                AppPalette.obsidian,
              ],
            ),
          ),
        );
      case ShareCardTemplate.editorial:
        return const _CardColors(
          ink: Color(0xFF161616),
          muted: Color(0xFF5C564C),
          accent: Color(0xFF8A5A12),
          light: true,
          glass: false,
          decoration: BoxDecoration(
            color: Color(0xFFF7F3EA),
            borderRadius: BorderRadius.all(Radius.circular(20)),
          ),
        );
      case ShareCardTemplate.poster:
        return _CardColors(
          ink: const Color(0xFF2A1A0C),
          muted: const Color(0xFF6A4524),
          accent: const Color(0xFF8A5A12),
          light: true,
          glass: false,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: const LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                Color(0xFFF3E0C2),
                Color(0xFFD7A45A),
                Color(0xFF8C5A2B),
              ],
            ),
          ),
        );
    }
  }

  static Color _glow(String result) {
    switch (result) {
      case '1-0':
        return AppPalette.gold;
      case '0-1':
        return AppPalette.ble;
      case '1/2-1/2':
        return AppPalette.emerald;
      default:
        return AppPalette.gold;
    }
  }
}

/// Eval curve. The fill runs from the zero line through a green–gold–red ramp.
class EvalCurvePainter extends CustomPainter {
  /// Creates a `EvalCurvePainter`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [points],
  /// [onLight].
  const EvalCurvePainter({required this.points, required this.onLight});

  /// The points.
  ///
  /// Final field. The value is fixed after initialization. Type
  /// `List<EvalCurvePoint>`.
  final List<EvalCurvePoint> points;
  /// The on light.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool onLight;

  static const double _cap = 600;

  /// Paints.
  ///
  /// Takes [canvas], [size]. Synchronous. Returns immediately when `points.isEmpty
  /// || size.width <= 0 || size.height <= 0`.
  @override
  void paint(Canvas canvas, Size size) {
    final zeroY = size.height / 2;
    final axis = Paint()
      ..color = onLight ? const Color(0x33161616) : const Color(0x33FFFFFF)
      ..strokeWidth = 1;
    canvas.drawLine(Offset(0, zeroY), Offset(size.width, zeroY), axis);
    if (points.isEmpty || size.width <= 0 || size.height <= 0) return;

    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final t = points.length == 1 ? 0.5 : i / (points.length - 1);
      final x = size.width * t;
      final capped = points[i].whiteCp.clamp(-_cap, _cap);
      final y = size.height * (1 - ((capped + _cap) / (2 * _cap)));
      if (i == 0) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }

    final fill = Path.from(path)
      ..lineTo(size.width, zeroY)
      ..lineTo(0, zeroY)
      ..close();
    final shader = const LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: <Color>[
        Color(0xFF3DDC97),
        Color(0xFFE2B657),
        Color(0xFFB42318),
      ],
    ).createShader(Offset.zero & size);
    canvas.drawPath(fill, Paint()..shader = shader);
    canvas.drawPath(
      path,
      Paint()
        ..shader = shader
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  /// Reports whether repaint.
  ///
  /// Takes [oldDelegate]. Returns `bool`. Returns immediately when
  /// `oldDelegate.points[i] != points[i]`.
  @override
  bool shouldRepaint(EvalCurvePainter oldDelegate) {
    if (oldDelegate.onLight != onLight ||
        oldDelegate.points.length != points.length) {
      return true;
    }
    for (var i = 0; i < points.length; i++) {
      if (oldDelegate.points[i] != points[i]) return true;
    }
    return false;
  }
}

/// Tiny final position. Pieces are discs so the card does not need a chess font.
class MiniBoardPainter extends CustomPainter {
  /// Creates a `MiniBoardPainter`.
  ///
  /// Can be a compile-time constant when every argument is constant. Arguments
  /// declared with `this.` are stored on the new instance. Takes [fen], [glass].
  const MiniBoardPainter({required this.fen, required this.glass});

  /// The FEN.
  ///
  /// Final field. The value is fixed after initialization. Type `String`.
  final String fen;
  /// The glass.
  ///
  /// Final field. The value is fixed after initialization. Type `bool`.
  final bool glass;

  /// Paints.
  ///
  /// Takes [canvas], [size]. Synchronous.
  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.shortestSide / 8;
    final rows = fen.split(' ').first.split('/');
    for (var rank = 0; rank < 8; rank++) {
      for (var file = 0; file < 8; file++) {
        final light = (file + rank).isEven;
        final rect = Rect.fromLTWH(file * cell, rank * cell, cell, cell);
        final paint = Paint()
          ..color = light
              ? (glass ? const Color(0x99F4E4C4) : const Color(0xFFEED9B5))
              : (glass ? const Color(0x99B58863) : const Color(0xFFB58863));
        canvas.drawRect(rect, paint);
        final piece = _pieceAt(rows, file, rank);
        if (piece == null) continue;
        final white = piece == piece.toUpperCase();
        final pawn = piece.toLowerCase() == 'p';
        canvas.drawCircle(
          rect.center,
          cell * (pawn ? 0.22 : 0.32),
          Paint()
            ..color = white
                ? (glass ? const Color(0xF2FFFFFF) : const Color(0xFFF7F4EC))
                : (glass ? const Color(0xF2111317) : const Color(0xFF1A1C22)),
        );
      }
    }
  }

  String? _pieceAt(List<String> rows, int file, int rank) {
    if (rows.length != 8) return null;
    var cursor = 0;
    for (final char in rows[rank].split('')) {
      final skip = int.tryParse(char);
      if (skip != null) {
        cursor += skip;
        continue;
      }
      if (cursor == file) return char;
      cursor += 1;
    }
    return null;
  }

  /// Reports whether repaint.
  ///
  /// Takes [oldDelegate]. Returns `bool`.
  @override
  bool shouldRepaint(MiniBoardPainter oldDelegate) =>
      oldDelegate.fen != fen || oldDelegate.glass != glass;
}

/// Formats share duration.
///
/// Takes [duration]. Returns `String`.
String formatShareDuration(Duration duration) {
  final safe = duration.isNegative ? Duration.zero : duration;
  final hours = safe.inHours;
  final minutes = safe.inMinutes.remainder(60);
  final seconds = safe.inSeconds.remainder(60).toString().padLeft(2, '0');
  if (hours > 0) {
    return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
  }
  return '$minutes:$seconds';
}

class _ShareCopy {
  const _ShareCopy({
    required this.title,
    required this.sharePng,
    required this.templates,
    required this.toggles,
  });

  final String title;
  final String sharePng;
  final Map<ShareCardTemplate, String> templates;
  final Map<ShareCardToggle, String> toggles;

  static _ShareCopy of(BuildContext context) {
    final code = Localizations.maybeLocaleOf(context)?.languageCode;
    return code == 'en' ? en : cs;
  }

  String templateName(ShareCardTemplate template) => templates[template]!;

  String toggleLabel(ShareCardToggle toggle) => toggles[toggle]!;

  String page(int index, int count) => '${index + 1} / $count';

  static const cs = _ShareCopy(
    title: 'Sdílet partii',
    sharePng: 'Sdílet PNG',
    templates: {
      ShareCardTemplate.glass: 'SKLO',
      ShareCardTemplate.obsidian: 'OBSIDIAN',
      ShareCardTemplate.editorial: 'EDITORIAL',
      ShareCardTemplate.poster: 'PLAKÁT',
    },
    toggles: {
      ShareCardToggle.resultAndEco: 'Výsledek a zahájení',
      ShareCardToggle.eloAndAccuracy: 'Odhadované Elo a přesnost',
      ShareCardToggle.evalGraph: 'Křivka převahy',
      ShareCardToggle.finalPosition: 'Finální pozice',
      ShareCardToggle.highlights: 'Skvělé tahy a hrubky',
      ShareCardToggle.timeAndLength: 'Tempo a délka',
      ShareCardToggle.watermark: 'Vodoznak CzechMate',
    },
  );

  static const en = _ShareCopy(
    title: 'Share game',
    sharePng: 'Share PNG',
    templates: {
      ShareCardTemplate.glass: 'GLASS',
      ShareCardTemplate.obsidian: 'OBSIDIAN',
      ShareCardTemplate.editorial: 'EDITORIAL',
      ShareCardTemplate.poster: 'POSTER',
    },
    toggles: {
      ShareCardToggle.resultAndEco: 'Result and opening',
      ShareCardToggle.eloAndAccuracy: 'Estimated Elo and accuracy',
      ShareCardToggle.evalGraph: 'Eval curve',
      ShareCardToggle.finalPosition: 'Final position',
      ShareCardToggle.highlights: 'Brilliants and blunders',
      ShareCardToggle.timeAndLength: 'Time control and length',
      ShareCardToggle.watermark: 'CzechMate watermark',
    },
  );
}
