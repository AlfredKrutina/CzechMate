import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:chess/chess.dart' as chess;
import 'package:image/image.dart' as img;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Square feed post, a 4:5 portrait, or a vertical story.
enum ShareGifAspect { square, stories, portrait }

/// `x1` is 0.8 s per ply. `x2` is half of that. `x05` is twice as slow.
enum ShareGifTempo {
  /// One-times speed.
  x1(80),

  /// Double speed.
  x2(40),

  /// Half speed.
  x05(160);

  /// Creates a `ShareGifTempo`.
  const ShareGifTempo(this.delayHundredths);

  /// Frame delay in 1/100 s.
  final int delayHundredths;
}

/// Wood or slate squares for the animated board.
enum ShareBoardSkin { wood, slate }

/// Game GIF export request.
class GameGifExportRequest {
  /// Creates a `GameGifExportRequest`.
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
    this.blackAtBottom = false,
    this.boardSkin = ShareBoardSkin.wood,
  });

  /// SAN or UCI plies from [startFen], or from the initial position.
  final List<String> sanMoves;

  /// The start FEN.
  final String? startFen;

  /// The aspect.
  final ShareGifAspect aspect;

  /// The tempo.
  final ShareGifTempo tempo;

  /// The show eval bar.
  final bool showEvalBar;

  /// The show closing card.
  final bool showClosingCard;

  /// White eval in centipawns. Index 0 is the position before ply 1.
  final List<double?> whiteEvalCp;

  /// The result label.
  final String? resultLabel;

  /// Edge of one square. Clamped to 4–48 so a share card stays small.
  final int squarePixels;

  /// Draws Black's side along the bottom edge.
  final bool blackAtBottom;

  /// Square colors.
  final ShareBoardSkin boardSkin;

  /// Uses square.
  GameGifExportRequest withSquare(int squarePixels) {
    return GameGifExportRequest(
      sanMoves: sanMoves,
      startFen: startFen,
      aspect: aspect,
      tempo: tempo,
      showEvalBar: showEvalBar,
      showClosingCard: showClosingCard,
      whiteEvalCp: whiteEvalCp,
      resultLabel: resultLabel,
      squarePixels: squarePixels,
      blackAtBottom: blackAtBottom,
      boardSkin: boardSkin,
    );
  }
}

/// GIF frame layout.
class GifFrameLayout {
  /// Creates a `GifFrameLayout`.
  const GifFrameLayout({
    required this.width,
    required this.height,
    required this.square,
    required this.originX,
    required this.originY,
    required this.barWidth,
    this.blackAtBottom = false,
    this.captionY = 1,
    this.footerY = 0,
    this.gutter = 0,
  });

  /// The width.
  final int width;

  /// The height.
  final int height;

  /// The square.
  final int square;

  /// The origin x.
  final int originX;

  /// The origin y.
  final int originY;

  /// The bar width.
  final int barWidth;

  /// Black pieces sit on the bottom rank.
  final bool blackAtBottom;

  /// Top of the move caption.
  final int captionY;

  /// Top of the footer brand.
  final int footerY;

  /// Coordinate gutter around the board.
  final int gutter;

  /// Center of [algebraic] in this frame.
  (int x, int y) squareCenter(String algebraic) {
    var file = algebraic.codeUnitAt(0) - 97;
    var rank = int.parse(algebraic[1]);
    if (blackAtBottom) {
      file = 7 - file;
      rank = 9 - rank;
    }
    final x = originX + file * square + square ~/ 2;
    final y = originY + (8 - rank) * square + square ~/ 2;
    return (x, y);
  }
}

/// Animated replay built with `chess` and encoded with `image`.
class GameGifExporter {
  const GameGifExporter._();

  /// Lays out for.
  static GifFrameLayout layoutFor(GameGifExportRequest request) {
    final square = request.squarePixels.clamp(4, 48);
    final board = square * 8;
    final bar = request.showEvalBar ? square : 0;
    final gutter = square >= 16 ? math.max(8, square ~/ 2) : 0;
    const header = 16;
    const footer = 14;
    final coreW = bar + gutter + board + gutter;
    final coreH = header + gutter + board + gutter + footer;
    final target = switch (request.aspect) {
      ShareGifAspect.square => 1.0,
      ShareGifAspect.portrait => 4 / 5,
      ShareGifAspect.stories => 9 / 16,
    };
    var width = coreW;
    var height = coreH;
    if (width / height > target) {
      height = (width / target).ceil();
    } else {
      width = (height * target).ceil();
    }
    if (width < coreW) width = coreW;
    if (height < coreH) height = coreH;
    final padX = width - coreW;
    final padY = height - coreH;
    final originX = padX ~/ 2 + bar + gutter;
    final originY = padY ~/ 2 + header + gutter;
    return GifFrameLayout(
      width: width,
      height: height,
      square: square,
      originX: originX,
      originY: originY,
      barWidth: bar,
      blackAtBottom: request.blackAtBottom,
      captionY: padY ~/ 2 + 1,
      footerY: math.max(0, padY ~/ 2 + coreH - 13),
      gutter: gutter,
    );
  }

  /// Largest square that keeps the whole animation under about 1.5 megapixels.
  static int memorySafeSquare(GameGifExportRequest request) {
    final frames = math.max(
      1,
      request.sanMoves.length + 1 + (request.showClosingCard ? 1 : 0),
    );
    var square = request.squarePixels.clamp(4, 32);
    while (square > 4) {
      final layout = layoutFor(request.withSquare(square));
      if (layout.width * layout.height * frames <= 1500000) break;
      square -= 2;
    }
    return square;
  }

  /// GIF89a bytes. Throws [FormatException] on an illegal SAN ply.
  ///
  /// Pure Dart (`chess` + `image`) so [buildAsync] can run it inside an isolate.
  static Uint8List build(GameGifExportRequest request, {SendPort? progress}) {
    final sized = request.withSquare(memorySafeSquare(request));
    final layout = layoutFor(sized);
    final game = sized.startFen == null
        ? chess.Chess()
        : chess.Chess.fromFEN(sized.startFen!);
    final delay = sized.tempo.delayHundredths;
    final total =
        sized.sanMoves.length + 1 + (sized.showClosingCard ? 1 : 0);
    var done = 0;
    void tick() {
      done += 1;
      progress?.send(<int>[done, total]);
    }

    final encoder = img.GifEncoder(
      delay: delay,
      repeat: 0,
      numColors: 64,
      quantizerType: img.QuantizerType.octree,
      dither: img.DitherKernel.none,
    );
    void addFrame(img.Image frame, {required bool hold}) {
      final holdDelay = math.max(delay * 3, 150);
      encoder.addFrame(frame, duration: hold ? holdDelay : delay);
      tick();
    }

    final noMoves = sized.sanMoves.isEmpty;
    addFrame(
      _renderPosition(
        game,
        layout,
        _evalAt(sized, 0),
        sized.showEvalBar,
        caption: 'CzechMate',
        skin: sized.boardSkin,
      ),
      hold: noMoves && !sized.showClosingCard,
    );
    for (var i = 0; i < sized.sanMoves.length; i++) {
      final san = sized.sanMoves[i];
      if (!_play(game, san)) {
        throw FormatException('Illegal SAN: $san');
      }
      final last = i == sized.sanMoves.length - 1;
      addFrame(
        _renderPosition(
          game,
          layout,
          _evalAt(sized, i + 1),
          sized.showEvalBar,
          caption: _plyLabel(i, san, last ? sized.resultLabel : null),
          skin: sized.boardSkin,
        ),
        hold: last,
      );
    }
    if (sized.showClosingCard) {
      final card = _renderClosing(layout, sized.resultLabel);
      encoder.addFrame(card, duration: math.max(delay * 4, 200));
      tick();
    }
    final bytes = encoder.finish();
    if (bytes == null || bytes.isEmpty) {
      throw StateError('GIF encoder returned no bytes');
    }
    return bytes;
  }

  /// Encodes [request] off the UI isolate.
  ///
  /// [onProgress] receives completed frames and the frame total.
  static Future<Uint8List> buildAsync(
    GameGifExportRequest request, {
    void Function(int done, int total)? onProgress,
  }) async {
    if (onProgress == null) {
      final message = _gifIsolateMessage(request);
      return Isolate.run(() => _encodeGifIsolateMessage(message));
    }
    final port = ReceivePort();
    final message = _gifIsolateMessage(request)..['progress'] = port.sendPort;
    final sub = port.listen((msg) {
      if (msg is List && msg.length >= 2 && msg[0] is int && msg[1] is int) {
        onProgress(msg[0] as int, msg[1] as int);
      }
    });
    try {
      return await Isolate.run(() => _encodeGifIsolateMessage(message));
    } finally {
      await sub.cancel();
      port.close();
    }
  }

  /// Writes a temp GIF and opens the system share sheet.
  static Future<void> share(
    GameGifExportRequest request, {
    String? text,
    void Function(int done, int total)? onProgress,
  }) async {
    final bytes = await buildAsync(request, onProgress: onProgress);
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

  static bool _play(chess.Chess game, String token) {
    if (game.move(token)) return true;
    final uci = RegExp(r'^([a-h][1-8])([a-h][1-8])([qrbnQRBN])?$')
        .firstMatch(token.trim());
    if (uci == null) return false;
    final map = <String, dynamic>{
      'from': uci.group(1),
      'to': uci.group(2),
    };
    final promo = uci.group(3);
    if (promo != null) map['promotion'] = promo.toLowerCase();
    return game.move(map);
  }

  static String _plyLabel(int plyIndex, String san, String? result) {
    final n = plyIndex + 1;
    final moveNo = (n + 1) ~/ 2;
    final label = n.isOdd ? '$moveNo. $san' : '$moveNo... $san';
    if (result == null || result.isEmpty) return label;
    return '$label   $result';
  }

  static img.Image _blank(GifFrameLayout layout) {
    final image = img.Image(
      width: layout.width,
      height: layout.height,
      numChannels: 3,
    );
    img.fill(image, color: img.ColorRgb8(16, 18, 22));
    return image;
  }

  static img.Image _renderPosition(
    chess.Chess game,
    GifFrameLayout layout,
    double? whiteEvalCp,
    bool showEvalBar, {
    required String caption,
    required ShareBoardSkin skin,
  }) {
    final image = _blank(layout);
    if (showEvalBar && layout.barWidth > 0) {
      _paintEvalBar(image, layout, whiteEvalCp);
    }
    final last = game.history.isEmpty ? null : game.history.last.move;
    final from = last?.fromAlgebraic;
    final to = last?.toAlgebraic;
    const files = 'abcdefgh';
    const ranks = '87654321';
    final light = skin == ShareBoardSkin.wood
        ? img.ColorRgb8(238, 217, 181)
        : img.ColorRgb8(197, 206, 214);
    final dark = skin == ShareBoardSkin.wood
        ? img.ColorRgb8(181, 136, 99)
        : img.ColorRgb8(92, 107, 115);
    final inset = math.max(1, layout.square ~/ 5);
    for (var rank = 0; rank < 8; rank++) {
      for (var file = 0; file < 8; file++) {
        final visualFile = layout.blackAtBottom ? 7 - file : file;
        final visualRank = layout.blackAtBottom ? 7 - rank : rank;
        final x = layout.originX + visualFile * layout.square;
        final y = layout.originY + visualRank * layout.square;
        final algebraic = '${files[file]}${ranks[rank]}';
        final isLight = (file + rank).isEven;
        final marked = algebraic == from || algebraic == to;
        img.fillRect(
          image,
          x1: x,
          y1: y,
          x2: x + layout.square - 1,
          y2: y + layout.square - 1,
          color: marked
              ? (isLight
                  ? img.ColorRgb8(244, 214, 140)
                  : img.ColorRgb8(214, 168, 74))
              : (isLight ? light : dark),
        );
        final piece = game.get(algebraic);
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
              : img.ColorRgb8(12, 14, 18),
        );
        if (layout.square >= 22) {
          img.drawString(
            image,
            piece.type.toUpperCase(),
            font: img.arial14,
            x: x + 2,
            y: y + 1,
            color: white
                ? img.ColorRgb8(40, 32, 24)
                : img.ColorRgb8(245, 240, 230),
          );
        }
      }
    }
    if (layout.gutter >= 8 && layout.square >= 16) {
      _paintCoordinates(image, layout);
    }
    img.drawString(
      image,
      caption,
      font: img.arial14,
      x: 6,
      y: layout.captionY,
      color: img.ColorRgb8(226, 182, 87),
    );
    img.drawString(
      image,
      'CzechMate',
      font: img.arial14,
      x: 6,
      y: layout.footerY,
      color: img.ColorRgb8(168, 164, 154),
    );
    return image;
  }

  static void _paintCoordinates(img.Image image, GifFrameLayout layout) {
    const files = 'abcdefgh';
    const ranks = '87654321';
    final ink = img.ColorRgb8(214, 206, 190);
    for (var i = 0; i < 8; i++) {
      final visual = layout.blackAtBottom ? 7 - i : i;
      final fileX = layout.originX + visual * layout.square;
      final rankY = layout.originY + visual * layout.square;
      img.drawString(
        image,
        files[i],
        font: img.arial14,
        x: fileX + 1,
        y: layout.originY + layout.square * 8 + 1,
        color: ink,
      );
      img.drawString(
        image,
        ranks[i],
        font: img.arial14,
        x: layout.originX - layout.gutter,
        y: rankY + 1,
        color: ink,
      );
    }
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
    final barX = layout.originX - layout.gutter - layout.barWidth;
    img.fillRect(
      image,
      x1: math.max(0, barX),
      y1: layout.originY,
      x2: math.max(0, barX) + layout.barWidth - 1,
      y2: layout.originY + board - 1,
      color: img.ColorRgb8(16, 16, 16),
    );
    if (whiteHeight <= 0) return;
    img.fillRect(
      image,
      x1: math.max(0, barX),
      y1: layout.originY + board - whiteHeight,
      x2: math.max(0, barX) + layout.barWidth - 1,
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
    final label =
        (resultLabel == null || resultLabel.isEmpty) ? 'CzechMate' : resultLabel;
    img.drawString(
      image,
      label,
      font: img.arial14,
      x: layout.square,
      y: bandTop + math.max(0, layout.square ~/ 2 - 6),
      color: img.ColorRgb8(16, 18, 22),
    );
    img.drawString(
      image,
      'CzechMate',
      font: img.arial14,
      x: 6,
      y: layout.footerY,
      color: img.ColorRgb8(226, 182, 87),
    );
    return image;
  }
}

Map<String, Object?> _gifIsolateMessage(GameGifExportRequest request) {
  return <String, Object?>{
    'san': request.sanMoves,
    'fen': request.startFen,
    'aspect': request.aspect.index,
    'tempo': request.tempo.index,
    'bar': request.showEvalBar,
    'close': request.showClosingCard,
    'eval': <Object?>[for (final value in request.whiteEvalCp) value],
    'result': request.resultLabel,
    'sq': request.squarePixels,
    'flip': request.blackAtBottom,
    'skin': request.boardSkin.index,
  };
}

Uint8List _encodeGifIsolateMessage(Map<String, Object?> message) {
  final evalRaw = message['eval'];
  final evals = <double?>[];
  if (evalRaw is List) {
    for (final value in evalRaw) {
      evals.add(value is num ? value.toDouble() : null);
    }
  }
  final sanRaw = message['san'];
  final progress = message['progress'];
  final skinIndex = (message['skin'] as int?) ?? 0;
  final skin = skinIndex >= 0 && skinIndex < ShareBoardSkin.values.length
      ? ShareBoardSkin.values[skinIndex]
      : ShareBoardSkin.wood;
  final tempoIndex = (message['tempo'] as int?) ?? 0;
  final aspectIndex = (message['aspect'] as int?) ?? 0;
  return GameGifExporter.build(
    GameGifExportRequest(
      sanMoves: sanRaw is List
          ? sanRaw.map((e) => '$e').toList()
          : const <String>[],
      startFen: message['fen'] as String?,
      aspect: ShareGifAspect
          .values[aspectIndex.clamp(0, ShareGifAspect.values.length - 1)],
      tempo: ShareGifTempo
          .values[tempoIndex.clamp(0, ShareGifTempo.values.length - 1)],
      showEvalBar: message['bar'] == true,
      showClosingCard: message['close'] == true,
      whiteEvalCp: evals,
      resultLabel: message['result'] as String?,
      squarePixels: (message['sq'] as int?) ?? 28,
      blackAtBottom: message['flip'] == true,
      boardSkin: skin,
    ),
    progress: progress is SendPort ? progress : null,
  );
}
