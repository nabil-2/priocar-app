import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/door_arrival.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final time = DateTime.utc(2026, 1, 5, 11);
  DoorWindow predict(List<DoorSample> rows) => doorWindow(
    samples: rows,
    facility: 'a',
    arrival: time,
    walkBand: 1,
    walkMinutes: 5,
    searchMinutes: 2,
    exitMinutes: 3,
    extraSearch: 4,
    extraExit: 2,
    extraWalk: 2,
  );
  test('first visit uses complete scenarios', () {
    expect(predict([]), (low: 10, typical: 10, high: 18, local: 0, related: 0));
  });
  test(
    'learns joint times by Hamburg weekday and period, ignores unrelated walks',
    () {
      const a = DoorSample('a', 1, 2, 1, 19, 1, 5);
      const b = DoorSample('a', 1, 2, 1, 1, 19, 5);
      const other = DoorSample('a', 1, 1, 1, 1, 1, 5);
      const different = DoorSample('a', 1, 2, 7, 90, 90, 90);
      expect(predict([a]).typical, 10);
      expect(predict([a, b, a, b, a, b, other, different]), (
        low: 10,
        typical: 25,
        high: 25,
        local: 6,
        related: 7,
      ));
    },
  );
  test('invalid history, bound retention and delete', () async {
    SharedPreferences.setMockInitialValues({DoorJournal.key: 'bad'});
    expect(await DoorJournal.load(), isEmpty);
    expect(
      await DoorJournal.append(const DoorSample('a', 1, 1, 8, -1, 2, 3)),
      isFalse,
    );
    for (int i = 0; i < 161; i++) {
      expect(
        await DoorJournal.append(DoorSample('a', 1, 1, 8, i, 2, 3)),
        isTrue,
      );
    }
    final rows = await DoorJournal.load();
    expect(rows.length, 160);
    expect(rows.last.search, 1);
    expect(await DoorJournal.clear(), isTrue);
    expect(await DoorJournal.load(), isEmpty);
  });
}
