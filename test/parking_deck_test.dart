import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/parking_deck.dart';
import 'package:priobike/drive/parking_deck_page.dart';
import 'package:priobike/drive/places.dart';

const garage = LatLng(53.5, 10);

class _Drive extends Drive {
  _Drive() : super(places: PlaceLibrary.memory()) {
    here = garage;
    accuracy = 5;
  }
  @override
  bool get located => true;
  @override
  bool get parked => true;
}

class _Missing extends ParkingSensors {
  @override
  Future<bool> start() async => false;
  @override
  Future<void> stop() async {}
}

class _Window extends ParkingSensors {
  int stopped = 0;
  @override
  Future<bool> start() async => true;
  @override
  Future<void> stop() async {
    stopped++;
  }
}

void main() {
  DeckSurvey measure({
    double rise = 3,
    double pitch = 8,
    double speed = 8,
    double turn = 6,
    List<double> floors = const [3],
    bool returnDown = false,
  }) {
    final s = DeckSurvey(floors);
    int t = 0;
    double y = 0;
    void add(double h, double angle, double rate, double kmh) {
      t += 1000;
      y += rate;
      s.sample({
        'ms': t,
        'pressure': 1000 * math.exp(-h / 8434),
        'pitch': angle,
        'yaw': y,
      }, kmh);
    }

    for (int i = 0; i < 5; i++) {
      add(0, 0, 0, 0);
    }
    for (int i = 1; i <= 10; i++) {
      add(rise * i / 10, pitch, turn, speed);
    }
    if (returnDown) {
      for (int i = 1; i <= 10; i++) {
        add(rise * (10 - i) / 10, -pitch, turn, speed);
      }
    }
    for (int i = 0; i < 6; i++) {
      add(returnDown ? 0 : rise, 0, 0, 0);
    }
    return s;
  }

  test('a curved ramp and pressure must agree in magnitude and sign', () {
    expect(measure().possible, [1]);
    expect(measure(rise: -3, pitch: -8).possible, [-1]);
    expect(measure(rise: 1.5, pitch: 4, floors: [1.5, 3]).possible, [1]);
    expect(measure(returnDown: true).possible, isEmpty);
    expect(measure(pitch: 0).possible, isEmpty);
    expect(measure(speed: 0).possible, isEmpty);
    expect(measure(turn: 0).possible, isEmpty);
    expect(measure(rise: 12).possible, isEmpty);
    expect(measure(rise: -3).possible, isEmpty);
  });
  test(
    'no pressure-only or missing-channel claim and no motion after parking',
    () {
      final s = DeckSurvey([3]);
      s.sample({'ms': 1000, 'pressure': 1000}, null);
      expect(s.finished, isTrue);
      expect(s.possible, isEmpty);
      final complete = measure();
      complete.sample({'ms': 22000, 'pressure': 970}, null);
      expect(complete.possible, [1]);
      expect(deckHeights('1,5 3 3'), [1.5, 3, 3]);
      expect(() => deckHeights('2 NaN'), throwsFormatException);
    },
  );
  test('north-up local bearing includes correct direction', () {
    expect(parkingDirection(garage, const LatLng(53.5, 10.01)).degrees, 90);
    expect(parkingDirection(garage, const LatLng(53.49, 10)).degrees, 180);
    expect(parkingDirection(garage, garage).meters, 0);
  });
  test(
    'restart, opt-in label, automatic departure and clearing share parking history',
    () async {
      String? data;
      Future<PlaceLibrary> load() async {
        final library = PlaceLibrary(
          read: () async => data,
          write: (s) async {
            data = s;
            return true;
          },
        );
        addTearDown(library.dispose);
        await library.ready;
        return library;
      }

      final first = await load();
      const details = ParkingNote(
        accuracy: 5,
        label: 'Blau',
        note: 'Säule 2',
        entrance: true,
      );
      const confirmed = DeckLabel(garage, 1, 'Blau');
      expect(
        await first.parkAt(garage, note: details, remember: confirmed),
        isTrue,
      );
      final restored = await load();
      expect(restored.parkingNote?.note, 'Säule 2');
      expect(restored.parkedAt, isNotNull);
      expect(restored.deckLabel?.matches(garage, 1), isTrue);
      expect(restored.deckLabel?.matches(garage, -1), isFalse);
      expect(restored.deckLabel?.matches(const LatLng(53.51, 10), 1), isFalse);
      await restored.parkAt(null, departure: true);
      expect(restored.parkingNote, isNull);
      expect(restored.deckLabel?.name, 'Blau');
      await restored.parkAt(null);
      expect(restored.deckLabel, isNull);
      await restored.parkAt(garage, note: details, remember: confirmed);
      await restored.clearHistory();
      expect(data, isNot(contains('Blau')));
      await restored.parkAt(garage, note: details, remember: confirmed);
      await restored.setHistoryEnabled(false);
      expect((await load()).lastParking, isNull);
      expect(data, isNot(contains('Säule')));
    },
  );
  testWidgets(
    'no sensors still allows saving the entrance and returning locally',
    (tester) async {
      final d = _Drive();
      addTearDown(d.dispose);
      await tester.pumpWidget(
        MaterialApp(home: ParkingDeckPage(d, sensors: _Missing())),
      );
      await tester.enterText(find.byType(TextField).first, '3');
      final start = find.text('An der Einfahrt messen');
      await tester.ensureVisible(start);
      await tester.tap(start);
      await tester.pumpAndSettle();
      expect(find.textContaining('Sensoren nicht verfügbar'), findsOneWidget);
      final save = find.text('Punkt und Notiz speichern');
      await tester.scrollUntilVisible(
        save,
        180,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(d.places.lastParking?.point, garage);
      expect(find.text('Zurück zur Einfahrt'), findsOneWidget);
    },
  );

  testWidgets('background ends a live sensor session and drops the estimate', (
    tester,
  ) async {
    final d = _Drive();
    addTearDown(d.dispose);
    final window = _Window();
    await tester.pumpWidget(
      MaterialApp(home: ParkingDeckPage(d, sensors: window)),
    );
    await tester.enterText(find.byType(TextField).first, '3');
    final start = find.text('An der Einfahrt messen');
    await tester.ensureVisible(start);
    await tester.tap(start);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(window.stopped, 1);
    expect(find.textContaining('Messung unterbrochen'), findsOneWidget);
    expect(d.places.lastParking, isNull);
  });
}
