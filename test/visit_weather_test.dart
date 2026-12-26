import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/visit_weather.dart';

void main() {
  test(
    'outside temperature and paired wind require current consent and age',
    () {
      final at = DateTime.utc(2026, 1, 1);
      var consent = true;
      final sample = VisitWeather(
        observed: at,
        allowed: () => consent,
        airC: 3,
        windSpeedMps: 7,
        windFromDeg: 340,
      );
      expect(sample.paired, isTrue);
      expect(sample.ambient(at), 3);
      expect(sample.ambient(at.add(const Duration(minutes: 16))), isNull);
      expect(sample.usable(at.subtract(const Duration(seconds: 1))), isFalse);
      consent = false;
      expect(sample.usable(at), isFalse);
      expect(sample.ambient(at), isNull);
      expect(
        VisitWeather(observed: at, allowed: () => true, windFromDeg: 90).paired,
        isFalse,
      );
    },
  );
}
