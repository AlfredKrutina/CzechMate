import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_theme.dart';
import 'game_share_metrics.dart';

/// Swipeable Strava-style cards. Poster is 9:16, the others are 4:5.
enum ShareCardTemplate { glass, obsidian, editorial, poster }

/// Blocks the player can hide before the PNG export.
enum ShareCardToggle {
  resultAndEco,
  eloAndAccuracy,
  evalGraph,
  finalPosition,
  highlights,
  timeAndLength,
  watermark,
}

class ShareGameSummary {
  const ShareGameSummary({
    required this.whiteName,
    required this.blackName,
    required this.result,
    required this.eco,
    required this.openingName,
    required this.timeControl,
    required this.length,
    required this.finalFen,
  });

  final String whiteName;
  final String blackName;
  final String result;
  final String eco;
  final String openingName;
  final String timeControl;
  final Duration length;
  final String finalFen;
}

/// Share Studio. PNG export captures the visible card through [RepaintBoundary].
class ShareStudioSheet extends StatefulWidget {
  const ShareStudioSheet({
    super.key,
    required this.metrics,
    required this.game,
    this.onClose,
  });

  final GameShareMetrics metrics;
  final ShareGameSummary game;
  final VoidCallback? onClose;

  static ValueKey<String> templateKey(ShareCardTemplate template) =>
      ValueKey('share-template-${template.name}');

  static ValueKey<String> toggleKey(ShareCardToggle toggle) =>
      ValueKey('share-toggle-${toggle.name}');

  static ValueKey<String> sectionKey(ShareCardToggle toggle) =>
      ValueKey('share-section-${toggle.name}');

  static ValueKey<String> dotKey(int index) => ValueKey('share-dot-$index');

  static const Key pagesKey = Key('share-studio-pages');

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

  Future<void> _exportPng() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    try {
      final boundary =
          _boundaries[_index].currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return;
      final raster = await boundary.toImage(pixelRatio: 2);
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
                        aspectRatio:
                            template == ShareCardTemplate.poster ? 9 / 16 : 4 / 5,
                        child: _ShareCard(
                          key: ShareStudioSheet.templateKey(template),
                          template: template,
                          metrics: widget.metrics,
                          game: widget.game,
                          enabled: _on,
                          copy: copy,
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
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      children: [
                        for (final toggle in ShareCardToggle.values)
                          SwitchListTile(
                            key: ShareStudioSheet.toggleKey(toggle),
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
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton.icon(
                        onPressed: _exporting ? null : _exportPng,
                        icon: const Icon(Icons.ios_share),
                        label: Text(copy.sharePng),
                      ),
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
  });

  final ShareCardTemplate template;
  final GameShareMetrics metrics;
  final ShareGameSummary game;
  final Set<ShareCardToggle> enabled;
  final _ShareCopy copy;

  bool _has(ShareCardToggle toggle) => enabled.contains(toggle);

  @override
  Widget build(BuildContext context) {
    final colors = _CardColors.of(template, game.result);
    final accuracy = metrics.accuracyPercent.toStringAsFixed(1);
    final showGraph = _has(ShareCardToggle.evalGraph);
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
                    game.result,
                    maxLines: 1,
                    style: TextStyle(
                      color: colors.ink,
                      fontSize: template == ShareCardTemplate.poster ? 40 : 28,
                      fontWeight: FontWeight.w700,
                      height: 1,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${game.whiteName}  ·  ${game.blackName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.ink, fontSize: 13),
                  ),
                  Text(
                    '${game.eco}  ${game.openingName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: colors.muted, fontSize: 12),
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
          if (showGraph)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: KeyedSubtree(
                  key: ShareStudioSheet.sectionKey(ShareCardToggle.evalGraph),
                  child: CustomPaint(
                    painter: EvalCurvePainter(
                      points: metrics.evalCurve,
                      onLight: colors.light,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            )
          else
            const Spacer(),
          if (_has(ShareCardToggle.finalPosition)) ...[
            KeyedSubtree(
              key: ShareStudioSheet.sectionKey(ShareCardToggle.finalPosition),
              child: SizedBox(
                width: 96,
                height: 96,
                child: CustomPaint(
                  painter: MiniBoardPainter(
                    fen: game.finalFen,
                    glass: colors.glass,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
          ],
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
                  '${game.timeControl}  ·  ${formatShareDuration(game.length)}',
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
          ink: const Color(0xFFF2F4F7),
          muted: const Color(0xFFA3A9B2),
          accent: AppPalette.gold,
          light: false,
          glass: false,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: <Color>[
                glow.withValues(alpha: 0.40),
                AppPalette.obsidian,
                const Color(0xFF07090C),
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
  const EvalCurvePainter({required this.points, required this.onLight});

  final List<EvalCurvePoint> points;
  final bool onLight;

  static const double _cap = 600;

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
  const MiniBoardPainter({required this.fen, required this.glass});

  final String fen;
  final bool glass;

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

  @override
  bool shouldRepaint(MiniBoardPainter oldDelegate) =>
      oldDelegate.fen != fen || oldDelegate.glass != glass;
}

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
