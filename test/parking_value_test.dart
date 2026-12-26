import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/parking_value.dart';

void main() {
  ParkingValue offer(
    int? price,
    int drive, {
    int delay = 0,
    double risk = 0,
    int stay = 60,
  }) => ParkingValue(
    parking: price,
    car: 200,
    ticket: 0,
    drive: drive,
    search: 5,
    outbound: 2,
    back: 3,
    delay: delay,
    risk: risk,
    deadline: 30,
    stay: stay,
  );
  test('a certain delay cannot win based on the impossible early case', () {
    final late = offer(1, 7, delay: 5, risk: 1, stay: 13);
    final possible = offer(100, 8, delay: 5, risk: .8, stay: 13);
    expect(late.possible, isFalse);
    expect(possible.possible, isTrue);
    expect(comparisonBadges(late, [late, possible]), isEmpty);
  });

  test('12 minutes and €2 break even at €10 per hour', () {
    final a = offer(300, 32), b = offer(500, 20);
    expect(switchValue(a, b), closeTo(10, .01));
    expect(a.weighted(10, 0), b.weighted(10, 0));
    expect(
      comparisonBadges(b, [a, b]),
      containsAll(['Schnellste Ankunft', 'Höchste Terminchance']),
    );
    expect(comparisonBadges(a, [a, b]), ['Günstigste Wahl']);
  });
  test('expected excess is evaluated before averaging outcomes', () {
    final a = offer(300, 20, delay: 12, risk: .25);
    expect(a.expected, 30);
    expect(a.overdue, 2.25);
    expect(a.onTime, .75);
    expect(a.weighted(0, 60), 725);
  });
  test('infeasible or missing prices do not win', () {
    final a = offer(50, 5, stay: 9), b = offer(null, 15), c = offer(250, 10);
    expect(comparisonBadges(a, [a, b, c]), isEmpty);
    expect(
      comparisonBadges(c, [a, b, c], time: 10),
      contains('Günstigster bekannter Preis'),
    );
    expect(
      comparisonBadges(c, [a, b, c], time: 10),
      isNot(contains('Niedrigste gewichtete Kosten')),
    );
    expect(switchValue(b, c), isNull);
  });
}
