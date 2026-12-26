import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/map.dart';
import 'package:priobike/drive/itinerary_page.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';
import 'package:priobike/main.dart';

const office = Place('Büro', LatLng(53.5, 9.91));
const replacement = Place('Neues Büro', LatLng(53.6, 9.92));

class _Drive extends Drive {
  _Drive() : super(places: PlaceLibrary.memory());
  bool running = false;
  int started = 0;
  bool foreground = true;
  @override
  bool get visible => foreground;
  @override
  void active(bool active) => foreground = active;
  @override
  bool get located => here != null;
  final navigated = <Place>[];
  @override
  Future<String?> navigate(Place goal) async {
    navigated.add(goal);
    return null;
  }

  @override
  bool get tripActive => running;
  @override
  Future<bool> startTrip() async => running = true;
  @override
  void stopTrip({bool native = false}) => running = false;
  @override
  void externalTripStarted() {
    started++;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const commute = MethodChannel('priocar/commute');
  const links = MethodChannel('plugins.flutter.io/url_launcher');
  late _Drive drive;
  final urls = <String>[];
  final pins = <Object?>[];
  late String status;
  void setup() {
    drive = _Drive();
    urls.clear();
    pins.clear();
    status = 'pending';
    messenger.setMockMethodCallHandler(commute, (call) async {
      if (call.method == 'tripReady') return status;
      if (call.method == 'pin') {
        pins.add(call.arguments);
        return true;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(links, (call) async {
      urls.add((call.arguments as Map)['url']);
      return true;
    });
    addTearDown(() {
      drive.dispose();
      messenger.setMockMethodCallHandler(commute, null);
      messenger.setMockMethodCallHandler(links, null);
    });
  }

  test(
    'preferred entrance survives reload and is dropped with old work assignment',
    () async {
      String? json;
      final library = PlaceLibrary(
        read: () async => null,
        write: (data) async {
          json = data;
          return true;
        },
      );
      const pin = (point: LatLng(53.5012, 9.918), preferred: true);
      await library.save(office, tag: PlaceTag.work);
      await library.configureCommute(library.saved.single, CommuteMode.maps);
      await library.save(office, tag: PlaceTag.work, entrance: pin);
      expect(library.saved.single.commute, isNull);
      await library.configureCommute(
        library.saved.single,
        CommuteMode.standard,
      );
      await library.record(library.saved.single.atEntrance);
      await library.record(office);
      final restored = PlaceLibrary(read: () async => json);
      await restored.ready;
      final target = restored.frequent.single;
      expect(target.visits, 2);
      expect(target.defaultTarget.point, pin.point);
      expect(target.commute, CommuteMode.standard);
      expect(target.original.point, office.point);
      await library.save(replacement, tag: PlaceTag.work);
      expect(library.find(office)?.entrance, isNull);
      expect(
        library.tagged(PlaceTag.work)?.defaultTarget.point,
        replacement.point,
      );
      expect(library.tagged(PlaceTag.work)?.commute, isNull);
      restored.dispose();
      library.dispose();
    },
  );

  test(
    'retired routing choice keeps the address but requires new consent',
    () async {
      final restored = PlaceLibrary(
        read: () async =>
            '{"enabled":true,"items":[{"saved":true,"tag":"work",'
            '"name":"Büro","lat":53.5,"lon":9.91,"commute":"google"}]}',
      );
      addTearDown(restored.dispose);
      await restored.ready;
      final entry = restored.tagged(PlaceTag.work)!;
      expect(entry.defaultTarget.point, office.point);
      expect(entry.commute, isNull);
    },
  );

  test(
    'confirmation follows only one assigned address and survives reload',
    () async {
      String? json;
      final places = PlaceLibrary(
        read: () async => null,
        write: (data) async {
          json = data;
          return true;
        },
      );
      await places.save(office, tag: PlaceTag.work);
      final old = places.tagged(PlaceTag.work)!;
      expect(old.commute, isNull);
      await places.configureCommute(old, CommuteMode.mapsWithTrip);
      await places.save(office, tag: PlaceTag.work, label: 'Kontor');
      await places.record(office);
      await places.clearHistory();
      final restored = PlaceLibrary(read: () async => json);
      await restored.ready;
      expect(restored.tagged(PlaceTag.work)!.commute, CommuteMode.mapsWithTrip);
      await places.save(replacement, tag: PlaceTag.work);
      expect(await places.configureCommute(old, CommuteMode.standard), isFalse);
      expect(places.tagged(PlaceTag.work)!.commute, isNull);
      expect(places.find(office)!.commute, isNull);
      await places.unsave(replacement);
      expect(places.tagged(PlaceTag.work), isNull);
      places.dispose();
      restored.dispose();
    },
  );

  testWidgets('shortcut setup works in motion and pins only the tag', (
    tester,
  ) async {
    setup();
    drive
      ..here = hamburg
      ..kmh = 36;
    await drive.places.save(office, tag: PlaceTag.work);
    await tester.pumpWidget(MaterialApp(home: SettingsPage(drive)));
    await tester.pumpAndSettle();
    for (final item in [
      'Kurzbefehle',
      'Zur Arbeit',
      'Externe Google-Maps-App',
      'Fahrtanzeige vor Maps starten',
      'Speichern',
      'Zum Startbildschirm hinzufügen',
    ]) {
      final label = find.text(item);
      await tester.ensureVisible(label);
      await tester.pumpAndSettle();
      await tester.tap(label);
      await tester.pumpAndSettle();
    }
    expect(pins, ['work']);
    expect(
      drive.places.tagged(PlaceTag.work)!.commute,
      CommuteMode.mapsWithTrip,
    );
    expect(urls, isEmpty);
  });

  testWidgets(
    'externally opening after permission waits for service, no repeat history',
    (tester) async {
      setup();
      final selection = PhoneDestination(drive, office);
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TripBeforeMaps(selection))),
      );
      final context = tester.element(find.byType(TripBeforeMaps));
      await tester.tap(find.byType(Checkbox));
      await tester.pump();
      unawaited(selection.openMaps(context));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(drive.running, isTrue);
      expect(urls, isEmpty);
      status = 'ready';
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(
        Uri.parse(urls.single).queryParameters['destination'],
        '53.5,9.91',
      );
      expect(drive.started, 1);
      selection.started();
      await tester.pump();
      expect(drive.places.recent.single.visits, 1);
    },
  );

  testWidgets(
    'failed or superseded startup cannot silently open external Maps',
    (tester) async {
      setup();
      final selection = PhoneDestination(drive, office)..tripBeforeMaps = true;
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: TripBeforeMaps(selection))),
      );
      final context = tester.element(find.byType(TripBeforeMaps));
      var current = true;
      unawaited(selection.openMaps(context, stillCurrent: () => current));
      await tester.pump();
      current = false;
      await tester.pump(const Duration(milliseconds: 220));
      expect(urls, isEmpty);
      expect(drive.running, isFalse);
      status = 'failed';
      unawaited(selection.openMaps(context));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await tester.pumpAndSettle();
      expect(urls, isEmpty);
      await tester.tap(find.text('Ohne Anzeige fortfahren'));
      await tester.pumpAndSettle();
      expect(urls, hasLength(1));
      expect(drive.running, isFalse);
      expect(drive.started, 0);
    },
  );

  testWidgets(
    'resuming a single charger preserves its entrance through a bookmark edit',
    (tester) async {
      setup();
      const charger = Place(
        'Büro',
        LatLng(53.502, 9.91),
        addressPoint: LatLng(53.5, 9.91),
        chargingStop: true,
      );
      await drive.places.unfinished(charger);
      const shares = MethodChannel('priocar/maps_share');
      messenger.setMockMethodCallHandler(shares, (call) async => null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') return 1;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(shares, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      });
      await tester.pumpWidget(PrioCar(drive));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Route fortsetzen'));
      await tester.pumpAndSettle();
      await drive.places.save(
        office,
        entrance: (point: const LatLng(53.501, 9.91), preferred: true),
      );
      await tester.pumpAndSettle();
      final plan = tester.widget<ItineraryPage>(find.byType(ItineraryPage));
      final stop = plan.initialStops.single;
      expect(stop.point, charger.point);
      expect(stop.addressPoint, office.point);
      expect(stop.chargingStop, isTrue);
      expect(find.textContaining('Ladestopp'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'standard shortcut arriving before Flutter resumes starts once and only in the foreground',
    (tester) async {
      setup();
      await drive.places.save(office, tag: PlaceTag.work);
      await drive.places.configureCommute(
        drive.places.tagged(PlaceTag.work)!,
        CommuteMode.standard,
      );
      const shares = MethodChannel('priocar/maps_share');
      messenger.setMockMethodCallHandler(shares, (call) async => null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') return 1;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(shares, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      });
      await tester.pumpWidget(PrioCar(drive));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Fahrt & Daten'));
      await tester.pumpAndSettle();
      final state =
          tester.state(find.byType(Dashboard, skipOffstage: false))
              as WidgetsBindingObserver;
      void launch() {
        unawaited(
          messenger.handlePlatformMessage(
            commute.name,
            commute.codec.encodeMethodCall(const MethodCall('launch', 'work')),
            (_) {},
          ),
        );
      }

      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      launch();
      await tester.pump();
      state.didChangeAppLifecycleState(AppLifecycleState.hidden);
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.text('Kurzbefehle'), findsOneWidget);
      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      launch();
      await tester.pump();
      expect(drive.navigated, isEmpty);
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      drive.here = const LatLng(53.497, 9.91);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(drive.navigated.single.point, office.point);
      expect(urls, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'launcher resolves current assignment and asks again after a move',
    (tester) async {
      setup();
      await drive.places.save(office, tag: PlaceTag.work);
      await drive.places.configureCommute(
        drive.places.tagged(PlaceTag.work)!,
        CommuteMode.maps,
      );
      const shares = MethodChannel('priocar/maps_share');
      messenger.setMockMethodCallHandler(shares, (call) async => null);
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') return 1;
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(shares, null);
        messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
      });
      await tester.pumpWidget(PrioCar(drive));
      await tester.pumpAndSettle();
      Future<void> launch() async {
        unawaited(
          messenger.handlePlatformMessage(
            commute.name,
            commute.codec.encodeMethodCall(const MethodCall('launch', 'work')),
            (_) {},
          ),
        );
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byTooltip('Fahrt & Daten'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Kurzbefehle'));
      await tester.pumpAndSettle();
      // An unconfirmed editor must survive a shortcut tap from the launcher.
      await tester.tap(find.text('Zur Arbeit'));
      await tester.pumpAndSettle();
      await launch();
      expect(find.text('Speichern'), findsOneWidget);
      expect(urls, isEmpty);
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      // From the passive shortcut page both preferences routes can be popped.
      await launch();
      expect(find.text('Kurzbefehle'), findsNothing);
      expect(
        Uri.parse(urls.single).queryParameters['destination'],
        '53.5,9.91',
      );
      await drive.places.save(replacement, tag: PlaceTag.work);
      await launch();
      expect(find.text('Bestätigen und starten'), findsOneWidget);
      expect(urls, hasLength(1));
      await tester.tap(find.text('Abbrechen'));
      await tester.pumpAndSettle();
      await drive.places.unsave(replacement);
      await launch();
      expect(find.text('Arbeit festlegen'), findsOneWidget);
      expect(urls, hasLength(1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets(
    'large print keeps provider choice, disclosure and cancellation reachable',
    (tester) async {
      setup();
      await tester.binding.setSurfaceSize(const Size(318, 550));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(() {
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        return tester.binding.setSurfaceSize(null);
      });
      await drive.places.save(office, tag: PlaceTag.work);
      await tester.pumpWidget(
        MaterialApp(
          theme: driveTheme(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => resolveCommute(
                  context,
                  drive,
                  PlaceTag.work,
                  current: () => true,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(String text) async {
        final item = find.text(text);
        await tester.ensureVisible(item);
        await tester.pumpAndSettle();
        await tester.tap(item);
        await tester.pumpAndSettle();
      }

      await tap('Open');
      expect(find.byType(RadioListTile<CommuteMode>), findsNWidgets(2));
      expect(find.text('Standardroute'), findsOneWidget);
      await tap('Externe Google-Maps-App');
      expect(find.textContaining('GPS bleibt aktiv'), findsOneWidget);
      await tap('Fahrtanzeige vor Maps starten');
      await tap('Abbrechen');
      expect(drive.places.tagged(PlaceTag.work)!.commute, isNull);
      expect(tester.takeException(), isNull);
      expect(urls, isEmpty);
      expect(pins, isEmpty);
    },
  );
}
