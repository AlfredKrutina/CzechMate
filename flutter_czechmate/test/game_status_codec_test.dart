import 'dart:convert';

import 'package:czechmate/core/models/game_snapshot.dart';
import 'package:czechmate/core/models/game_status_models.dart';
import 'package:czechmate/core/utils/fen_from_board.dart';
import 'package:czechmate/core/utils/game_snapshot_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('board_state', () {
    test('parses all eight wire values and an unknown fallback', () {
      const wires = <String, BoardRuntimeState>{
        'idle': BoardRuntimeState.idle,
        'setup_required': BoardRuntimeState.setupRequired,
        'playing': BoardRuntimeState.playing,
        'tutorial': BoardRuntimeState.tutorial,
        'error_recovery': BoardRuntimeState.errorRecovery,
        'promotion_pending': BoardRuntimeState.promotionPending,
        'paused': BoardRuntimeState.paused,
        'finished': BoardRuntimeState.finished,
      };
      for (final entry in wires.entries) {
        final status = gameStatus({'board_state': entry.key.toUpperCase()});
        expect(status.boardStateExplicit, isTrue, reason: entry.key);
        expect(status.boardRuntime, entry.value, reason: entry.key);
      }
      final unknown = gameStatus({'board_state': 'sideways'});
      expect(unknown.boardStateExplicit, isTrue);
      expect(unknown.boardState, 'sideways');
      expect(unknown.boardRuntime, BoardRuntimeState.unknown);
    });

    test('maps legacy game_state when board_state is absent', () {
      const legacy = <String, BoardRuntimeState>{
        'finished': BoardRuntimeState.finished,
        'promotion': BoardRuntimeState.promotionPending,
        'promotion_pending': BoardRuntimeState.promotionPending,
        'error': BoardRuntimeState.errorRecovery,
        'paused': BoardRuntimeState.paused,
        'tutorial': BoardRuntimeState.tutorial,
        'setup': BoardRuntimeState.setupRequired,
        'waiting_for_board_setup': BoardRuntimeState.setupRequired,
        'active': BoardRuntimeState.playing,
        'playing': BoardRuntimeState.playing,
        'idle': BoardRuntimeState.idle,
        '': BoardRuntimeState.idle,
      };
      for (final entry in legacy.entries) {
        final status = gameStatus({'game_state': entry.key});
        expect(status.boardStateExplicit, isFalse, reason: entry.key);
        expect(status.boardRuntime, entry.value, reason: entry.key);
      }
      expect(
        gameStatus({
          'game_state': 'active',
          'error_state': {'active': true},
        }).boardRuntime,
        BoardRuntimeState.errorRecovery,
      );
      expect(
        gameStatus({
          'game_state': 'idle',
          'board_setup_tutorial': true,
        }).boardRuntime,
        BoardRuntimeState.tutorial,
      );
      expect(
        gameStatus({
          'game_state': '',
          'puzzle': {'setup_active': true},
        }).boardRuntime,
        BoardRuntimeState.setupRequired,
      );
      expect(
        gameStatus({
          'game_state': 'idle',
          'opening_training': {'active': true},
        }).boardRuntime,
        BoardRuntimeState.tutorial,
      );
      expect(
        gameStatus({
          'game_state': 'idle',
          'opening_training': {'setup_phase': true},
        }).boardRuntime,
        BoardRuntimeState.setupRequired,
      );
      final explicitWins = gameStatus({
        'game_state': 'active',
        'board_state': 'playing',
        'error_state': {'active': true, 'piece': 'Q'},
      });
      expect(explicitWins.boardRuntime, BoardRuntimeState.playing);
      expect(explicitWins.errorState?.piece, 'Q');
    });
  });

  group('fen, error piece, setup_diff and guide', () {
    test('real fen wins over the board estimate and over a root fen', () {
      const real = '4k3/8/8/8/8/8/4P3/4K3 w - - 0 12';
      final snap = decode(frame(
        gameFields({
          'fen': real,
          'board_state': 'playing',
        }),
        board: pawnOnA2(),
        extra: {'fen': '8/8/8/8/8/8/8/8 b - - 0 1'},
      ));
      expect(snap.status.fen, real);
      expect(fenFromSnapshot(snap), real);
      expect(fenFromSnapshot(snap), isNot(startsWith('8/8/8/8/8/8/P7/8')));
    });

    test('empty status fen absorbs the root fen, otherwise the board is estimated', () {
      const rootFen = '4k3/8/8/8/8/8/8/4K3 b - - 0 3';
      final absorbed = decode(frame(
        gameFields({'fen': '   '}),
        extra: {'fen': rootFen},
      ));
      expect(absorbed.status.fen, rootFen);
      expect(fenFromSnapshot(absorbed), rootFen);

      final estimated = decode(frame(
        gameFields({'current_player': 'Black'}),
        board: pawnOnA2(),
      ));
      expect(estimated.status.fen, isNull);
      expect(
        fenFromSnapshot(estimated),
        '8/8/8/8/8/8/P7/8 b - - 0 1',
      );
      expect(optionalStatusFen('{"fen":1}'), isNull);
      expect(optionalStatusFen('n' * 121), isNull);
    });

    test('error_state.piece, setup_diff and guide parse and fall back to the root', () {
      final onStatus = decode(frame(gameFields({
        'board_state': 'error_recovery',
        'error_state': {
          'active': true,
          'piece': 'B',
          'invalid_pos': 'e4',
        },
        'setup_diff': {
          'missing': ['E2', 'zz', 'e4'],
          'extra': ['a1', ''],
        },
        'guide': {
          'kind': 'move',
          'from': 'E2',
          'to': 'e4',
          'zone': ['d5', 'no'],
          'message_key': 'put_back',
        },
      }), extra: {
        'error_state': {'piece': 'N'},
        'setup_diff': {
          'missing': ['h8'],
        },
        'guide': {'kind': 'ignored'},
      }));
      expect(onStatus.status.errorState?.piece, 'B');
      expect(onStatus.status.errorState?.active, isTrue);
      expect(onStatus.status.setupDiff?.missing, ['e2', 'e4']);
      expect(onStatus.status.setupDiff?.extra, ['a1']);
      expect(onStatus.status.guide?.kind, 'move');
      expect(onStatus.status.guide?.from, 'e2');
      expect(onStatus.status.guide?.to, 'e4');
      expect(onStatus.status.guide?.zone, ['d5']);
      expect(onStatus.status.guide?.messageKey, 'put_back');

      final fromRoot = decode(frame(
        gameFields({
          'error_state': {'active': true, 'piece': ''},
        }),
        extra: {
          'board_state': 'setup_required',
          'error_state': {'active': false, 'piece': 'N'},
          'setup_diff': {
            'missing': ['c3'],
            'extra': ['c4'],
          },
          'guide': {
            'kind': 'zone',
            'zone': ['a1', 'h8'],
            'message_key': 'clear',
          },
        },
      ));
      expect(fromRoot.status.boardState, 'setup_required');
      expect(fromRoot.status.boardStateExplicit, isTrue);
      expect(fromRoot.status.boardRuntime, BoardRuntimeState.setupRequired);
      expect(fromRoot.status.errorState?.active, isTrue);
      expect(fromRoot.status.errorState?.piece, 'N');
      expect(fromRoot.status.setupDiff?.missing, ['c3']);
      expect(fromRoot.status.setupDiff?.extra, ['c4']);
      expect(fromRoot.status.guide?.kind, 'zone');
      expect(fromRoot.status.guide?.zone, ['a1', 'h8']);
      expect(fromRoot.status.guide?.messageKey, 'clear');
    });

    test('codec repairs a broken error_state and keeps state_version', () {
      final board = jsonEncode(emptyBoard());
      final broken = '{"state_version":9,"board":$board,"timestamp":1,'
          '"status":{"game_state":"idle","current_player":"White",'
          '"move_count":0,"in_check":false,'
          '"error_state":{"active":false,"restore_state":{"snapshot_loaded":true}},'
          '"history":{"moves":[]},"captured":{}}';
      final snap = GameSnapshotCodec.decodeRepairingAndNormalizing(broken);
      expect(snap.stateVersion, 9);
      expect(snap.status.errorState?.active, isFalse);
      expect(snap.status.restoreState?.snapshotLoaded, isTrue);
      expect(snap.status.boardRuntime, BoardRuntimeState.idle);

      final bytes = GameSnapshotCodec.decodeBytes(utf8.encode(jsonEncode(frame(
        gameFields({'board_state': 'paused'}),
      ))));
      expect(bytes.status.boardRuntime, BoardRuntimeState.paused);
      expect(bytes.stateVersion, 3);
    });
  });

  test('parses board_new_game_mode and board_new_game_tc', () {
    final status = gameStatus({
      'board_new_game_mode': 2,
      'board_new_game_tc': 8,
    });
    expect(status.boardNewGameMode, 2);
    expect(status.boardNewGameTc, 8);
    final echoed = status.withBoardNewGameConfig(mode: 0, timeControlType: 1);
    expect(echoed.boardNewGameMode, 0);
    expect(echoed.boardNewGameTc, 1);
    expect(echoed.moveCount, status.moveCount);
    final absent = gameStatus(const {});
    expect(absent.boardNewGameMode, isNull);
    expect(absent.boardNewGameTc, isNull);
  });
}

Map<String, dynamic> gameFields([Map<String, dynamic> extra = const {}]) {
  return {
    'game_state': 'active',
    'current_player': 'White',
    'move_count': 1,
    'in_check': false,
    ...extra,
  };
}

GameStatus gameStatus(Map<String, dynamic> extra) {
  return GameStatus.fromJson(gameFields(extra));
}

List<List<String>> emptyBoard() =>
    List.generate(8, (_) => List.filled(8, ''));

List<List<String>> pawnOnA2() {
  final board = emptyBoard();
  board[6][0] = 'P';
  return board;
}

Map<String, dynamic> frame(
  Map<String, dynamic> status, {
  List<List<String>>? board,
  Map<String, dynamic>? extra,
}) {
  return {
    'state_version': 3,
    'board': board ?? emptyBoard(),
    'timestamp': 10,
    'status': status,
    'history': {'moves': <dynamic>[]},
    'captured': {
      'white_captured': <dynamic>[],
      'black_captured': <dynamic>[],
    },
    ...?extra,
  };
}

GameSnapshot decode(Map<String, dynamic> root) {
  return GameSnapshotCodec.decodeRepairingAndNormalizing(jsonEncode(root));
}
