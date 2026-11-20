import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chess/chess.dart' as chess;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Square feed post, or a vertical story.
enum ShareGifAspect { square, stories }

/// `x1` is 0.8 s per ply. `x2` is half of that.
enum ShareGifTempo {
  x1(80),
  x2(40);

  const ShareGifTempo(this.delayHundredths);
  final int delayHundredths;
}

class GameGifExportRequest {
  const GameGifExportRequest({
    required this.sanMoves,
    this.startFen,
    this.aspect = ShareGifAspect.square,
    this.tempo = ShareGifTempo.x1,
    this.showEvalBar = false,
    this.showClosingCard = false,
    this.whiteEvalCp = const <double?>[],
    this.resultLabel,
    this.squarePixels = 28,
  });

  /// SAN plies from [startFen], or from the initial position when it is null.
  final List<String> sanMoves;
  final String? startFen;
  final ShareGifAspect aspect;
  final ShareGifTempo tempo;
  final bool showEvalBar;
  final bool showClosingCard;

  /// White eval in centipawns. Index 0 is the position before ply 1.
  final List<double?> whiteEvalCp;
  final String? resultLabel;

  /// Edge of one square. Clamped to 4–48 so a share card stays small.
  final int squarePixels;
}

class GifFrameLayout {
  const GifFrameLayout({
    required this.width,
    required this.height,
    required this.square,
    required this.originX,
    required this.originY,
    required this.barWidth,
  });

  final int width;
  final int height;
  final int square;
  final int originX;
  final int originY;
  final int barWidth;

  (int x, int y) squareCenter(String algebraic) {
    final file = algebraic.codeUnitAt(0) - 97;
    final rank = int.parse(algebraic[1]);
    final x = originX + file * square + square ~/ 2;
    final y = originY + (8 - rank) * square + square ~/ 2;
    return (x, y);
  }
}

/// Animated replay built with `chess` and encoded with `image`.
class GameGifExporter {
  const GameGifExporter._();

  static GifFrameLayout layoutFor(GameGifExportRequest request) {
    final square = request.squarePixels.clamp(4, 48);
    final board = square * 8;
    final bar = request.showEvalBar ? square : 0;
    final side = board + square;
    final height = request.aspect == ShareGifAspect.square
        ? side
        : (side * 16) ~/ 9;
    final originX = ((side - bar - board) / 2).floor() + bar;
    final originY = ((height - board) / 2).floor();
    return GifFrameLayout(
      width: side,
      height: height,
      square: square,
      originX: originX,
      originY: originY,
      barWidth: bar,
    );
  }

  /// GIF89a bytes. Throws [FormatException] on an illegal SAN ply.
  static Uint8List build(GameGifExportRequest request) {
    final layout = layoutFor(request);
    final game = request.startFen == null
        ? chess.Chess()
        : chess.Chess.fromFEN(request.startFen!);
    final frames = <img.Image>[
      _renderPosition(game, layout, _evalAt(request, 0), request.showEvalBar),
    ];
    for (var i = 0; i < request.sanMoves.length; i++) {
      final san = request.sanMoves[i];
      if (!game.move(san)) {
        throw FormatException('Illegal SAN: $san');
      }
      frames.add(
        _renderPosition(
          game,
          layout,
          _evalAt(request, i + 1),
          request.showEvalBar,
        ),
      );
    }
    if (request.showClosingCard) {
      frames.add(_renderClosing(layout, request.resultLabel));
    }

    final delay = request.tempo.delayHundredths;
    final encoder = img.GifEncoder(
      delay: delay,
      repeat: 0,
      numColors: 32,
      quantizerType: img.QuantizerType.octree,
      dither: img.DitherKernel.none,
    );
    for (final frame in frames) {
      encoder.addFrame(frame, duration: delay);
    }
    final bytes = encoder.finish();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('GIF encoder returned no bytes');
    }
    return bytes;
  }

  /// Writes a temp GIF and opens the system share sheet.
  static Future<void> share(
    GameGifExportRequest request, {
    String? text,
  }) async {
    final bytes = build(request);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/czechmate-replay.gif');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles(
      <XFile>[
        XFile(
          file.path,
          mimeType: 'image/gif',
          name: 'czechmate-replay.gif',
        ),
      ],
      text: text ?? 'CzechMate',
    );
  }

  static double? _evalAt(GameGifExportRequest request, int index) {
    if (index < 0 || index >= request.whiteEvalCp.length) return null;
    return request.whiteEvalCp[index];
  }

  static img.Image _blank(GifFrameLayout layout) {
    final image = img.Image(width: layout.width, height: layout.height, numChannels: 3);
    img.fill(image, color: img.ColorRgb8(11, 13, 17));
    return image;
  }

  static img.Image _renderPosition(
    chess.Chess game,
    GifFrameLayout layout,
    double? whiteEvalCp,
    bool showEvalBar,
  ) {
    final image = _blank(layout);
    if (showEvalBar && layout.barWidth > 0) {
      _paintEvalBar(image, layout, whiteEvalCp);
    }
    const files = 'abcdefgh';
    const ranks = '87654321';
    final inset = math.max(1, layout.square ~/ 5);
    for (var rank = 0; rank < 8; rank++) {
      for (var file = 0; file < 8; file++) {
        final x = layout.originX + file * layout.square;
        final y = layout.originY + rank * layout.square;
        final light = (file + rank).isEven;
        img.fillRect(
          image,
          x1: x,
          y1: y,
          x2: x + layout.square - 1,
          y2: y + layout.square - 1,
          color: light
              ? img.ColorRgb8(238, 217, 181)
              : img.ColorRgb8(181, 136, 99),
        );
        final piece = game.get('${files[file]}${ranks[rank]}');
        if (piece == null) continue;
        final white = piece.color == chess.Color.WHITE;
        img.fillRect(
          image,
          x1: x + inset,
          y1: y + inset,
          x2: x + layout.square - 1 - inset,
          y2: y + layout.square - 1 - inset,
          color: white
              ? img.ColorRgb8(255, 255, 255)
              : img.ColorRgb8(0, 0, 0),
        );
      }
    }
    return image;
  }

  static void _paintEvalBar(
    img.Image image,
    GifFrameLayout layout,
    double? whiteEvalCp,
  ) {
    final clamped = (whiteEvalCp ?? 0).clamp(-800, 800);
    final whiteShare = (clamped + 800) / 1600;
    final board = layout.square * 8;
    final whiteHeight = (board * whiteShare).round().clamp(0, board);
    img.fillRect(
      image,
      x1: 0,
      y1: layout.originY,
      x2: layout.barWidth - 1,
      y2: layout.originY + board - 1,
      color: img.ColorRgb8(16, 16, 16),
    );
    if (whiteHeight <= 0) return;
    img.fillRect(
      image,
      x1: 0,
      y1: layout.originY + board - whiteHeight,
      x2: layout.barWidth - 1,
      y2: layout.originY + board - 1,
      color: img.ColorRgb8(242, 244, 247),
    );
  }

  static img.Image _renderClosing(GifFrameLayout layout, String? resultLabel) {
    final image = _blank(layout);
    final bandTop = layout.height ~/ 2 - layout.square;
    img.fillRect(
      image,
      x1: layout.square,
      y1: bandTop,
      x2: layout.width - layout.square,
      y2: bandTop + layout.square * 2,
      color: img.ColorRgb8(226, 182, 87),
    );
    final label = (resultLabel == null || resultLabel.isEmpty) ? 'CzechMate' : resultLabel;
    img.drawString(
      image,
      label,
      font: img.arial14,
      y: bandTop + layout.square ~/ 2,
      color: img.ColorRgb8(11, 13, 17),
    );
    return image;
  }
}
