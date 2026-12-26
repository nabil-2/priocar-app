import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/car_profiles.dart';
import 'package:priobike/drive/drive.dart' show Vehicle;
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const facts = (make: 'A', model: 'E', year: 2024);
  CarProfile car(String alias, {double height = 1.95}) => CarProfile(
    alias: alias,
    facts: facts,
    height: height,
    power: CarPower.electric,
    reserve: 8,
    slow: 12,
    fast: 22,
    plug: 'CCS',
    body: Vehicle.arrow,
  );
  test(
    'unknown, contradictory or identical facts never imply a unique vehicle',
    () {
      final all = [car('Kurz'), car('Aufbau', height: 2.4)];
      expect(profileMatches(noFacts, all), isEmpty);
      expect(
        profileMatches((make: 'a', model: ' E ', year: null), all),
        hasLength(2),
      );
      expect(profileMatches((make: 'A', model: 'E', year: 2023), all), isEmpty);
      expect(profileMatches((make: 'A', model: 'F', year: null), all), isEmpty);
      expect(
        carFacts({'vin': 'unknown', 'license': 'ignore', 'year': -12}),
        noFacts,
      );
      expect(all.first.typical(85), 17);
    },
  );
  test(
    'local choice retains roof dimensions independently of the model, editable and deletable',
    () async {
      SharedPreferences.setMockInitialValues({});
      final a = car('Aufbau', height: 2.3);
      expect(await ProfileBook([a, car('aufbau')], null).save(), isFalse);
      expect(await ProfileBook([a], a.alias).save(), isTrue);
      expect((await ProfileBook.load()).chosen?.height, 2.3);
      expect(await ProfileBook([car('Aufbau')], null).save(), isTrue);
      expect((await ProfileBook.load()).chosen, isNull);
      expect(await ProfileBook([], null).save(), isTrue);
      expect((await ProfileBook.load()).cars, isEmpty);
    },
  );
}
