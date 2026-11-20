import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:czechmate/core/models/game_snapshot.dart';
import 'package:czechmate/core/models/game_status_models.dart';
import 'package:czechmate/core/utils/game_snapshot_codec.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('decodes golden snapshot without errors', () async {
    final jsonString = await rootBundle.loadString('assets/snapshot_golden.json');
    
    // Parse
    final dynamic jsonMap = jsonDecode(jsonString);
    final snapshot = GameSnapshot.fromJson(jsonMap as Map<String, dynamic>);
    
    expect(snapshot.stateVersion, 1);
    expect(snapshot.board.length, 8);
    expect(snapshot.board[0].length, 8);
    expect(snapshot.status.gameState, 'active');
    expect(snapshot.status.currentPlayer, 'White');
    expect(snapshot.status.isTimerRunning, true);
    expect(snapshot.status.whiteTime, 300);
    expect(snapshot.status.brightness, 50);
    expect(snapshot.status.guidedCaptureHintsEnabled, true);
    
    final normalized = snapshot.normalizingBoardRowsFromFirmwareExportIfNeeded();
    expect(normalized.board.length, 8);

    final viaCodec = GameSnapshotCodec.decodeRepairingAndNormalizing(jsonString);
    expect(viaCodec.stateVersion, snapshot.stateVersion);
    expect(viaCodec.status.gameState, 'active');
    expect(viaCodec.status.boardStateExplicit, isFalse);
    expect(viaCodec.status.boardRuntime, BoardRuntimeState.playing);
    expect(viaCodec.board[0][0], normalized.board[0][0]);
  });
}
