import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/signal_push.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'a blocked WebSocket upgrade ends cleanly, even on early cancel',
    () async {
      // The test binding rejects HTTP upgrades before a broker can respond.
      final values = <Map<String, dynamic>>[];
      final early = hamburgSignalChanges(2421).listen(values.add);
      await early.cancel();
      await expectLater(hamburgSignalChanges(2421), emitsDone);
      expect(values, isEmpty);
    },
  );

  testWidgets('a blocked upgrade has no pending tasks on widget disposal', (
    t,
  ) async {
    await t.pumpWidget(const SizedBox.shrink());
    var ended = false;
    final values = <Map<String, dynamic>>[];
    final early = hamburgSignalChanges(2421).listen(values.add);
    unawaited(early.cancel());
    hamburgSignalChanges(2421).listen(values.add, onDone: () => ended = true);
    await t.pump();
    expect(ended, isTrue);
    expect(values, isEmpty);
  });
}
