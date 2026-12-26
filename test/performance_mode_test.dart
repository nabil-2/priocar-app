import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GpsOff extends GeolocatorPlatform {
  @override
  Future<bool> isLocationServiceEnabled() async => false;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => const Stream.empty();
}

Drive _drive() =>
    Drive(services: RouteService(), places: PlaceLibrary.memory());

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late GeolocatorPlatform original;
  late Drive d;

  setUp(() {
    original = GeolocatorPlatform.instance;
    GeolocatorPlatform.instance = _GpsOff();
    SharedPreferences.setMockInitialValues({});
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    d = _drive();
  });
  tearDown(() {
    GeolocatorPlatform.instance = original;
    messenger.setMockMessageHandler('flutter/assets', null);
  });

  final title = find.text('Leistungsmodus');
  final tile = find.widgetWithText(SwitchListTile, 'Leistungsmodus');
  Future<void> settings(WidgetTester t, {required bool enabled}) async {
    await d.start();
    await t.pumpWidget(MaterialApp(theme: driveTheme(), home: SettingsPage(d)));
    final note = find.textContaining('3D bleibt in beiden Modi');
    await t.scrollUntilVisible(note, 150);
    expect(note, findsOneWidget);
    await t.scrollUntilVisible(title, -150);
    await Scrollable.ensureVisible(t.element(title), alignment: .45);
    await t.pumpAndSettle();
    expect(title.hitTestable(), findsOneWidget);
    expect(d.performanceMode, enabled);
    expect(t.widget<SwitchListTile>(tile).value, enabled);
    expect(find.text('3D-Gebäude'), findsOneWidget);
    expect(
      find.textContaining(enabled ? 'Höhere Bildrate' : 'Weniger Grafiklast'),
      findsOneWidget,
    );
  }

  testWidgets(
    'the default switch can be disabled on a landscape head unit and restored after restart',
    (t) async {
      t.view.physicalSize = const Size(800, 360);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      await settings(t, enabled: true);
      await t.tap(title);
      await t.pumpAndSettle();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('performanceMode'), isFalse);
      expect(t.widget<SwitchListTile>(tile).value, isFalse);
      expect(find.textContaining('seltenere GPS-Abfragen'), findsOneWidget);

      await t.pumpWidget(const SizedBox.shrink());
      d.dispose();
      d = _drive();
      await settings(t, enabled: false);
      await t.tap(title);
      await t.pumpAndSettle();
      expect(d.performanceMode, isTrue);
      expect(t.widget<SwitchListTile>(tile).value, isTrue);
      expect(prefs.getBool('performanceMode'), isTrue);
      await t.pumpWidget(const SizedBox.shrink());
      d.dispose();
    },
  );

  testWidgets('large text on a compact phone keeps both states reachable', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 570);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.65;
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    SharedPreferences.setMockInitialValues({'performanceMode': false});
    await settings(t, enabled: false);
    await t.tap(title);
    await t.pumpAndSettle();
    expect(title.hitTestable(), findsOneWidget);
    expect(t.widget<SwitchListTile>(tile).value, isTrue);
    await t.pumpWidget(const SizedBox.shrink());
    d.dispose();
  });

  testWidgets(
    'traffic setup keeps keys separate, validates format and removes only on confirmation',
    (t) async {
      const channel = MethodChannel('priocar/traffic');
      const device = MethodChannel('priocar/device');
      final protected = <bool>[];
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return call.method == 'save';
      });
      messenger.setMockMethodCallHandler(device, (call) async {
        if (call.method == 'secure') protected.add(call.arguments as bool);
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        messenger.setMockMethodCallHandler(device, null);
      });
      await d.start();
      await t.pumpAndSettle();
      calls.clear();
      final prefs = await SharedPreferences.getInstance();
      final existing = prefs.getKeys();
      await t.pumpWidget(
        MaterialApp(theme: driveTheme(), home: TrafficSettingsPage(d)),
      );
      expect(find.text('Offene Verkehrsdaten'), findsOneWidget);
      expect(find.textContaining('Ohne Schlüssel in Hamburg'), findsOneWidget);
      expect(find.text('TomTom einrichten').hitTestable(), findsOneWidget);
      await t.tap(find.text('TomTom einrichten'));
      await t.pumpAndSettle();
      final input = find.byType(TextField);
      expect(find.textContaining('Kosten entstehen'), findsOneWidget);
      expect(protected, [true]);
      final field = t.widget<TextField>(input);
      expect(field.obscureText, isTrue);
      expect(field.autocorrect, isFalse);
      expect(field.enableSuggestions, isFalse);
      expect(field.enableIMEPersonalizedLearning, isFalse);
      await t.enterText(input, 'invalid');
      await t.tap(find.text('Speichern und aktivieren'));
      await t.pumpAndSettle();
      expect(calls, isEmpty);
      await t.enterText(input, 'test-only-fake-input');
      await t.tap(find.text('Speichern und aktivieren'));
      await t.pumpAndSettle();
      expect(protected, [true, false]);
      expect(d.traffic && d.tomTom, isTrue);
      expect(find.text('TomTom Traffic'), findsOneWidget);
      expect(prefs.getKeys(), {...existing, 'traffic'});
      expect(prefs.getBool('traffic'), isTrue);
      for (final choice in ['Abbrechen', 'Löschen']) {
        await t.tap(find.text('TomTom-Schlüssel löschen'));
        await t.pumpAndSettle();
        await t.tap(find.text(choice));
        await t.pumpAndSettle();
        expect(d.tomTom, choice == 'Abbrechen');
      }
      expect(calls, ['save', 'clear']);
      expect(find.text('Offene Verkehrsdaten'), findsOneWidget);
      expect(d.traffic, isTrue);
      await t.pumpWidget(const SizedBox.shrink());
      d.dispose();
    },
  );

  testWidgets(
    'traffic remains enabled across all map types and restores with terrain',
    (t) async {
      await settings(t, enabled: true);
      expect(d.baseMap, BaseMap.standard);
      expect(d.showTraffic, isFalse);
      for (final label in ['Verkehrslage', 'Satellit', 'Standard', 'Gelände']) {
        final item = find.text(label).last;
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        await t.tap(item);
        await t.pumpAndSettle();
        expect(d.showTraffic, isTrue);
        expect(d.showTerrain, label == 'Gelände');
        expect(d.showSatellite, label == 'Satellit');
      }
      await t.pumpWidget(const SizedBox.shrink());
      d.dispose();
      d = _drive();
      await settings(t, enabled: true);
      expect(d.showTraffic, isTrue);
      expect(d.baseMap, BaseMap.terrain);
      d.offlineMode = true;
      expect(d.showTerrain || d.showTraffic, isFalse);
      d.offlineMode = false;
      expect(d.showTerrain && d.showTraffic, isTrue);
      await t.pumpWidget(const SizedBox.shrink());
      d.dispose();
    },
  );

  testWidgets(
    'a switch made during startup wins over the previous preference',
    (t) async {
      SharedPreferences.setMockInitialValues({'performanceMode': true});
      final starting = d.start();
      d.setPerformanceMode(false);
      d.setBuildings3d(false);
      d.setBaseMap(BaseMap.satellite);
      d.setTraffic(true);
      await starting;
      expect(d.performanceMode, isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('performanceMode'), isFalse);
      expect(prefs.getBool('buildings3d'), isFalse);
      expect(d.buildings3d, isFalse);
      expect(prefs.getString('baseMap'), 'satellite');
      expect(prefs.getBool('traffic'), isTrue);
      d.dispose();
    },
  );
}
