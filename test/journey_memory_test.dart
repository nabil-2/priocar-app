import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

void main() {
  test(
    'a resumed charging visit keeps its constraint and canonical title',
    () async {
      String? state;
      Future<PlaceLibrary> library() async {
        final db = PlaceLibrary(
          read: () async => state,
          write: (data) async {
            state = data;
            return true;
          },
        );
        addTearDown(db.dispose);
        await db.ready;
        return db;
      }

      const p = Place(
        'Privater Name',
        LatLng(53.54, 10),
        originalName: 'Station',
        addressPoint: LatLng(53.542, 10.001),
        chargingStop: true,
      );
      final first = await library();
      expect(await first.unfinished(p, via: [p]), isTrue);
      expect(state, isNot(contains('Privater Name')));
      final recovered = await library();
      for (final stop in [
        recovered.unfinishedDestination!,
        ...recovered.unfinishedVia,
      ]) {
        expect(stop.chargingStop, isTrue);
        expect(stop.name, 'Station');
        expect(stop.addressPoint, p.addressPoint);
        expect(stop.point, p.point);
      }
      const gate = Place(
        'Ein Termin',
        LatLng(53.551, 9.9924),
        originalName: 'Eingang',
        addressPoint: LatLng(53.552, 9.993),
        parkingStop: true,
      );
      expect(await recovered.unfinished(gate, via: [gate, p]), isTrue);
      expect(state, isNot(contains('Ein Termin')));
      final resumed = await library();
      for (final stop in [
        resumed.unfinishedDestination!,
        resumed.unfinishedVia.first,
      ]) {
        expect(stop.parkingStop, isTrue);
        expect(stop.chargingStop, isFalse);
        expect(stop.name, 'Eingang');
        expect(stop.addressPoint, gate.addressPoint);
        expect(stop.point, gate.point);
      }
      expect(resumed.unfinishedVia.last.chargingStop, isTrue);
    },
  );

  test(
    'a long waypoint title cannot erase the interrupted trip at restart',
    () async {
      String? state;
      Future<PlaceLibrary> load() async {
        final library = PlaceLibrary(
          read: () async => state,
          write: (data) async {
            state = data;
            return true;
          },
        );
        addTearDown(library.dispose);
        await library.ready;
        return library;
      }

      final first = await load();
      const goal = Place('Hafen', LatLng(53.5, 10), fuelStop: true);
      final waypoint = Place(
        'A' * 511 + '🚙 extra',
        const LatLng(53.52, 10),
        restStop: true,
      );
      expect(await first.unfinished(goal, via: [waypoint]), isTrue);
      final restored = await load();
      expect(restored.unfinishedDestination?.point, goal.point);
      expect(restored.unfinishedVia.single.name, 'A' * 511 + '🚙');
      expect(restored.unfinishedVia.single.point, waypoint.point);
      expect(restored.unfinishedVia.single.restStop, isTrue);
      expect(restored.unfinishedVia.single.fuelStop, isFalse);
      expect(restored.unfinishedDestination?.restStop, isFalse);
      expect(restored.unfinishedDestination?.fuelStop, isTrue);
    },
  );
}
