import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/rail_connection.dart';

void main() {
  final date = DateTime.utc(2026, 1, 1);
  final out = enteredTrains('23:30 23:42 1 A\n23:45 23:55 0 B', date);
  final back = enteredTrains('24:10 24:35 0 C', date);
  RailJourney trip({
    List<RailConnection>? trips,
    bool closed = false,
    bool stepFree = false,
    int visit = 10,
  }) => RailJourney(
    gate: DateTime.utc(2026, 1, 1, 22, 22),
    until: DateTime.utc(2026, 1, 1, 23, 50),
    access: 8,
    finish: 2,
    returnWalk: 3,
    exitWalk: 10,
    visit: visit,
    price: 300,
    stepFree: stepFree,
    closure: closed,
    outbound: trips ?? out,
    inbound: back,
  );
  test('after midnight and last feasible train', () {
    expect(serviceTime(date, '25:04:00'), DateTime.utc(2026, 1, 2, 0, 4));
    expect(serviceTime(date, '48:01'), isNull);
    expect(() => enteredTrains('23:45 00:01 1 A', date), throwsFormatException);
    final t = trip();
    expect(t.catchChance(out.first, 5, .3), closeTo(.7, .0001));
    expect(t.options(0).first.out.label, 'A');
    expect(t.options(1).single.out.label, 'B');
    expect(t.options(16), isEmpty);
    expect(trip(visit: 25).options(1), isEmpty);
    expect(trip(closed: true).options(0), isEmpty);
  });
  test(
    'discard skipped, cancelled, inaccessible, invalid transfers. Allow valid replacement',
    () {
      RailConnection copy({
        bool skip = false,
        bool off = false,
        bool lift = true,
        bool changes = true,
        bool bus = false,
      }) => RailConnection(
        label: 'test',
        depart: out.first.depart,
        arrive: out.first.arrive,
        changes: 2,
        skipped: skip,
        cancelled: off,
        accessible: lift,
        transfersValid: changes,
        replacement: bus,
      );
      final t = trip(
        trips: [
          copy(skip: true),
          copy(off: true),
          copy(lift: false),
          copy(changes: false),
          copy(bus: true),
        ],
        stepFree: true,
      );
      expect(t.options(0).single.out.replacement, isTrue);
      expect(frontier(trip().options(0)).length, 2);
      final first = trip().options(0).first;
      final high = RailOption(
        first.out,
        first.back,
        first.door,
        first.exit,
        first.price + 500,
        first.walk,
      );
      expect(frontier([first, high]), [first]);
    },
  );
}
