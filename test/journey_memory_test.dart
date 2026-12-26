import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';

void main() {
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
