import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/dashboard_panel.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/map.dart';
import 'package:priobike/drive/offline_page.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';

class _TestDrive extends Drive {
  _TestDrive() : super(places: PlaceLibrary.memory());
  @override
  bool get located => here != null;
  @override
  bool get offlineMode => true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const store = MethodChannel('priocar/offline');
  const goal = Place('Museum', LatLng(52.52, 13.41));
  const box = {'south': 52.48, 'north': 52.56, 'east': 13.45, 'west': 13.37};
  const valid = {
    'source': 'OpenFreeMap',
    'bulk': true,
    'tileCount': 123,
    'tiles': 12000000,
    'roads': 303000000,
    'total': 315000000,
    'free': 3400000000,
    'valid': true,
  };
  late Drive drive;
  late Map<String, Object?> area;
  late Map<String, Object> status;
  late Future<Object> Function(Map where) estimate;
  MethodChannel? native;
  final commands = <MethodCall>[];
  final requests = <MethodCall>[];
  final moves = <MethodCall>[];

  setUp(() {
    drive = _TestDrive();
    area = {
      'id': 'a',
      'name': 'Hamburg',
      'state': 'ready',
      'updated': 1700000000000,
      'sourceDate': '2023-11-12',
      'roadsDate': '2023-11-10',
      'done': 12000000,
      'total': 12000000,
      'size': 12000000,
      ...box,
    };
    status = {
      'used': 315000000,
      'free': 3400000000,
      'wifiOnly': true,
      'bulk': true,
      'autoUpdate': false,
      'updateDays': 30,
      'preferOffline': false,
      'online': true,
      'wifi': true,
      'areas': [area],
    };
    estimate = (_) async => valid;
    messenger.setMockMethodCallHandler(store, (call) async {
      requests.add(call);
      if (call.method == 'status') return status;
      final data = call.arguments as Map;
      if (call.method == 'estimate') return estimate(data);
      commands.add(call);
      switch (call.method) {
        case 'download':
          return 'new';
        case 'rename':
          area['name'] = data['name'];
        case 'settings':
          status.addAll(data.cast<String, Object>());
        case 'update' || 'resume':
          area['state'] = 'downloading';
        case 'pause':
          area['state'] = 'paused';
        case 'delete':
          status['areas'] = [];
        case 'cancel':
          area['state'] = 'ready';
        default:
          fail('Unexpected ${call.method}');
      }
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      call,
    ) async {
      if (call.method == 'resize') {
        final data = call.arguments as Map;
        return {'width': data['width'], 'height': data['height']};
      }
      if (call.method != 'create') return null;
      final data = call.arguments as Map;
      expect(data['viewType'], 'priocar/offline-map');
      native = MethodChannel("priocar/offline-map/${data['id']}");
      messenger.setMockMethodCallHandler(native!, (call) async {
        moves.add(call);
        return null;
      });
      return data['hybrid'] == true ? null : 1;
    });
  });
  tearDown(() {
    drive.dispose();
    for (final channel in [store, SystemChannels.platform_views, ?native]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
    native = null;
    commands.clear();
    requests.clear();
    moves.clear();
  });

  Future<void> start(
    WidgetTester t, {
    Place? target,
    Size size = const Size(380, 780),
    bool settings = false,
    double scale = 1,
  }) async {
    await t.binding.setSurfaceSize(size);
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        theme: driveTheme(settings ? Brightness.light : Brightness.dark),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: settings
            ? SettingsPage(drive)
            : OfflinePage(drive, destination: target),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> visible(WidgetTester t, [Map<String, double> b = box]) async {
    final channel = native!;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(
        MethodCall('onBounds', {
          ...b,
          'lat': 52.52,
          'lon': 13.41,
          'zoom': 11.0,
        }),
      ),
      (_) {},
    );
    await t.pump();
    await t.pump(const Duration(milliseconds: 330));
    await t.pump();
  }

  testWidgets(
    'settings opt in separately for updates, metered and local only',
    (t) async {
      status['areas'] = [];
      await start(t, settings: true);
      await tap(t, find.text('Offlinekarten'));
      expect(find.text('Noch keine Offlinekarten'), findsOneWidget);
      expect(commands, isEmpty);
      await tap(t, find.text('Nur über WLAN'));
      await tap(t, find.text('Zurück'));
      expect(commands, isEmpty);
      await tap(t, find.text('Nur über WLAN'));
      await tap(t, find.text('Zulassen'));
      expect(commands.single.arguments, {'wifiOnly': false});
      expect(find.text('Intervall'), findsNothing);
      await tap(t, find.text('Automatisch aktualisieren'));
      expect(commands.last.arguments, {'autoUpdate': true});
      expect(find.text('Alle 30 Tage'), findsOneWidget);
      await tap(t, find.text('Intervall'));
      await tap(
        t,
        find.widgetWithText(CheckedPopupMenuItem<int>, 'Wöchentlich'),
      );
      expect(commands.last.arguments, {'updateDays': 7});
      await tap(t, find.text('Intervall'));
      await tap(t, find.widgetWithText(CheckedPopupMenuItem<int>, 'Täglich'));
      expect(commands.last.arguments, {'updateDays': 1});
      await tap(t, find.text('Automatisch aktualisieren'));
      expect(commands.last.arguments, {'autoUpdate': false});
      expect(find.text('Intervall'), findsNothing);
      await tap(t, find.text('Nur offline suchen und routen'));
      expect(commands.last.arguments, {'preferOffline': true});
    },
  );

  testWidgets('poll, pause, resume, cancel update and explicitly delete', (
    t,
  ) async {
    await start(t);
    expect(find.text('315 MB belegt · 3,4 GB frei'), findsOneWidget);
    expect(find.textContaining('Geladen am'), findsOneWidget);
    expect(find.textContaining('OpenFreeMap · 12.11.2023'), findsOneWidget);
    expect(find.textContaining('BRouter · 10.11.2023'), findsOneWidget);
    await tap(t, find.byTooltip('Optionen für Hamburg'));
    await tap(t, find.text('Umbenennen'));
    await t.enterText(find.byType(TextFormField), '  Hafen  ');
    await tap(t, find.text('Speichern'));
    expect(commands.last.arguments, {'id': 'a', 'name': 'Hafen'});
    await tap(t, find.byTooltip('Optionen für Hafen'));
    await tap(t, find.text('Aktualisieren'));
    expect(commands.last.method, 'update');
    area['done'] = 3000000;
    await t.pump(const Duration(milliseconds: 1200));
    await t.pump();
    expect(find.text('3,0 MB von 12 MB'), findsOneWidget);
    await tap(t, find.byTooltip('Pausieren'));
    expect(commands.last.method, 'pause');
    final count = requests.length;
    await t.pump(const Duration(seconds: 3));
    expect(requests, hasLength(count));
    await tap(t, find.byTooltip('Fortsetzen'));
    expect(commands.last.method, 'resume');
    await tap(t, find.byTooltip('Optionen für Hafen'));
    await tap(t, find.text('Aktualisierung abbrechen'));
    expect(find.textContaining('bleibt verfügbar'), findsOneWidget);
    await tap(t, find.text('Abbrechen'));
    expect(commands.last.method, 'cancel');
    expect(find.text('Offline verfügbar'), findsOneWidget);
    await tap(t, find.byTooltip('Optionen für Hafen'));
    await tap(t, find.text('Löschen'));
    await tap(t, find.text('Löschen'));
    expect(commands.last.method, 'delete');
    expect(find.text('Noch keine Offlinekarten'), findsOneWidget);
  });

  testWidgets(
    'waiting for WLAN, failed download retry and first install cancellation',
    (t) async {
      area.addAll({'state': 'waiting', 'updated': 0, 'done': 0});
      status['wifi'] = false;
      await start(t);
      expect(find.text('Wartet auf WLAN'), findsOneWidget);
      area.addAll({'state': 'error', 'error': 'Download unterbrochen'});
      await t.pump(const Duration(milliseconds: 1100));
      await t.pump();
      expect(find.text('Download unterbrochen'), findsOneWidget);
      await tap(t, find.byTooltip('Erneut versuchen'));
      expect(commands.last.method, 'resume');
      await tap(t, find.byTooltip('Optionen für Hamburg'));
      await tap(t, find.text('Download abbrechen'));
      expect(find.textContaining('aus der Downloadliste'), findsOneWidget);
      await tap(t, find.text('Abbrechen'));
      expect(commands.last.method, 'cancel');
    },
  );

  testWidgets('destination preview opens its map without starting a route', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 530));
    addTearDown(() => t.binding.setSurfaceSize(null));
    drive.here = hamburg;
    final selection = PhoneDestination(drive, goal);
    await t.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: DestinationPanel(
              selection,
              onDismiss: () {},
              onStart: () => fail('unexpected route'),
              onSwitch: (_) {},
              onCompare: () {},
              onMaps: () {},
              onGps: () {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(find.textContaining('OSRM'), findsNothing);
    expect(find.textContaining('Offline-Route'), findsOneWidget);
    await tap(t, find.byTooltip('Offlinekarte für dieses Ziel'));
    await visible(t);
    expect(find.byTooltip('Mein Standort'), findsOneWidget);
    final params =
        t.widget<AndroidView>(find.byType(AndroidView)).creationParams as Map;
    expect(params['lat'], 52.52);
    await tap(t, find.byTooltip('Mein Standort'));
    expect((moves.last.arguments as Map)['lat'], hamburg.latitude);
    expect(selection.used, isFalse);
    expect(commands, isEmpty);
    await t.pageBack();
    await t.pumpAndSettle();
  });

  testWidgets(
    'world overview opens selected city at city scale without automatic download',
    (t) async {
      await t.runAsync(
        () => drive.places.save(const Place('Hamburg Zentrum', hamburg)),
      );
      await start(t);
      await tap(t, find.text('Bereich auswählen'));
      expect(find.text('Ort suchen'), findsOneWidget);
      expect(commands, isEmpty);
      await tap(t, find.text('Ort suchen'));
      await tap(t, find.text('Hamburg Zentrum'));
      expect(moves.last.method, 'move');
      final args = moves.last.arguments as Map;
      expect(args['lat'], hamburg.latitude);
      expect(args['lon'], hamburg.longitude);
      expect(args['zoom'], inInclusiveRange(7.5, 9.0));
      expect(commands, isEmpty);
      await t.pageBack();
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'zoom during a city flight keeps its target and waits for settled bounds',
    (t) async {
      await t.runAsync(
        () => drive.places.save(const Place('Hamburg Zentrum', hamburg)),
      );
      await start(t);
      await tap(t, find.text('Bereich auswählen'));
      await visible(t, {'north': 64, 'south': -64, 'west': -150, 'east': 150});
      await tap(t, find.text('Ort suchen'));
      await tap(t, find.text('Hamburg Zentrum'));
      final flight = moves.last.arguments as Map;
      for (final step in [1, 2]) {
        await tap(t, find.byTooltip('Vergrößern'));
        expect(moves.last.arguments, {
          'lat': hamburg.latitude,
          'lon': hamburg.longitude,
          'zoom': (flight['zoom'] as double) + step,
        });
      }
      expect(requests.where((c) => c.method == 'estimate'), isEmpty);
      expect(commands, isEmpty);
      // A drag interrupts the animation. The next zoom follows the actual
      // map centre after that gesture rather than the old flight target.
      await visible(t);
      expect(requests.where((c) => c.method == 'estimate'), hasLength(1));
      await tap(t, find.byTooltip('Vergrößern'));
      expect(moves.last.arguments, {'lat': 52.52, 'lon': 13.41, 'zoom': 12.0});
      expect(find.text('Ca. 315 MB laden'), findsNothing);
      await t.pageBack();
      await t.pumpAndSettle();
    },
  );

  testWidgets(
    'one tap downloads all tiles for the selected city and shared roads',
    (t) async {
      const city = {
        'south': 53.30,
        'north': 53.79,
        'west': 9.55,
        'east': 10.48,
      };
      status.addAll({'online': false, 'wifi': false});
      area['sourceDate'] = null;
      estimate = (_) async => {
        ...valid,
        'tileCount': 12345,
        'tiles': 1100000000,
        'total': 1403000000,
      };
      await start(t, target: const Place('Hamburg Stadt', hamburg));
      await visible(t, city);
      expect(find.text('OpenFreeMap · 12.345 Kacheln'), findsOneWidget);
      expect(find.textContaining('frei · Nur über WLAN'), findsOneWidget);
      expect(find.textContaining('nächsten ungetakteten'), findsNothing);
      expect(find.text('Karte 1,1 GB · Straßendaten 303 MB'), findsOneWidget);
      expect(find.textContaining('150 × 150 km'), findsOneWidget);
      expect(commands, isEmpty);
      await tap(t, find.text('Ca. 1,4 GB laden'));
      expect(commands.single.method, 'download');
      expect(commands.single.arguments, {...city, 'name': 'Hamburg Stadt'});
      expect(find.textContaining('OpenFreeMap · unbekannt'), findsOneWidget);
    },
  );

  testWidgets(
    'public build only offers manual updates, even if an old preference was set',
    (t) async {
      status.addAll({'bulk': false, 'autoUpdate': true});
      await start(t);
      await t.ensureVisible(find.text('Nur über WLAN'));
      await t.pumpAndSettle();
      expect(find.text('Automatisch aktualisieren'), findsNothing);
      expect(find.text('Intervall'), findsNothing);
      expect(commands, isEmpty);
      await t.drag(find.byType(ListView), const Offset(0, 800));
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('Optionen für Hamburg'));
      await tap(t, find.text('Aktualisieren'));
      expect(commands.single.method, 'update');
      await tap(t, find.byTooltip('Pausieren'));
    },
  );

  testWidgets(
    'public estimates show the native limit, allow a smaller area and reuse routing data',
    (t) async {
      status['bulk'] = false;
      const message = 'Bereich zu groß. Bitte näher heranzoomen.';
      estimate = (_) async => {
        ...valid,
        'bulk': false,
        'valid': false,
        'error': message,
        'tileCount': 3210,
      };
      await start(t, target: goal);
      final params =
          t.widget<AndroidView>(find.byType(AndroidView)).creationParams as Map;
      expect(params['zoom'], greaterThan(10.0));
      await visible(t);
      expect(find.text(message), findsOneWidget);
      expect(find.textContaining('50 MB Kartendaten'), findsOneWidget);
      expect(find.textContaining('150 × 150 km'), findsNothing);
      await tap(t, find.text('Herunterladen'));
      expect(commands, isEmpty);
      estimate = (_) async => {
        ...valid,
        'bulk': false,
        'total': 12000000,
        'roads': 0,
      };
      await visible(t);
      expect(find.text('Karte 12 MB · Straßendaten vorhanden'), findsOneWidget);
      await tap(t, find.text('Ca. 12 MB laden'));
      expect(commands.single.method, 'download');
    },
  );

  testWidgets('only current map bounds determine size, name and download', (
    t,
  ) async {
    await start(t, target: goal);
    final params =
        t.widget<AndroidView>(find.byType(AndroidView)).creationParams as Map;
    expect(params['lat'], 52.52);
    expect(params['lon'], 13.41);
    expect(moves.first.method, 'bounds');
    expect(commands, isEmpty);
    final old = Completer<Object>();
    estimate = (_) => old.future;
    await visible(t);
    estimate = (_) async => valid;
    final second = {...box, 'north': 52.57};
    await visible(t, second);
    old.complete({...valid, 'valid': false, 'error': 'Veraltet'});
    await t.pumpAndSettle();
    expect(find.text('Veraltet'), findsNothing);
    expect(find.text('Karte 12 MB · Straßendaten 303 MB'), findsOneWidget);
    final channel = native!;
    await messenger.handlePlatformMessage(
      channel.name,
      channel.codec.encodeMethodCall(const MethodCall('moving')),
      (_) {},
    );
    await t.pump();
    expect(find.text('Ca. 315 MB laden'), findsNothing);
    await visible(t, second);
    await tap(t, find.text('Museum'));
    await t.enterText(find.byType(TextFormField), 'Zentrum');
    await tap(t, find.text('Speichern'));
    await tap(t, find.text('Ca. 315 MB laden'));
    expect(commands.single.method, 'download');
    expect(commands.single.arguments, {...second, 'name': 'Zentrum'});
    expect(find.text('Offlinekarten'), findsOneWidget);
  });

  testWidgets(
    'bounds, size, free space and server failures cannot queue an invalid download',
    (t) async {
      await start(t);
      await tap(t, find.text('Bereich auswählen'));
      final params =
          t.widget<AndroidView>(find.byType(AndroidView)).creationParams as Map;
      expect(params['lat'], 0.0);
      expect(params['lon'], 0.0);
      expect(params['zoom'], 0.0);
      await visible(t, {'north': 64, 'south': -64, 'west': -150, 'east': 150});
      expect(find.text('Ort suchen'), findsOneWidget);
      expect(find.text('Herunterladen'), findsNothing);
      expect(commands, isEmpty);
      await visible(t, {...box, 'east': 181});
      expect(requests.where((c) => c.method == 'estimate'), isEmpty);
      estimate = (_) async => {
        ...valid,
        'valid': false,
        'error': 'Ausschnitt zu groß. Bitte näher heranzoomen.',
      };
      await visible(t);
      expect(
        find.text('Ausschnitt zu groß. Bitte näher heranzoomen.'),
        findsOneWidget,
      );
      estimate = (_) async => {...valid, 'free': 1000};
      await visible(t);
      expect(find.textContaining('Zu wenig Speicherplatz'), findsOneWidget);
      await tap(t, find.text('Herunterladen'));
      expect(commands, isEmpty);
      estimate = (_) async =>
          throw PlatformException(code: 'estimate', message: 'Karte fehlt');
      await visible(t);
      expect(find.text('Karte fehlt'), findsOneWidget);
      await tap(t, find.byTooltip('Vergrößern'));
      expect(moves.last.method, 'move');
      expect((moves.last.arguments as Map)['zoom'], 12.0);
      expect(commands, isEmpty);
      await t.pageBack();
      await t.pumpAndSettle();
    },
  );

  for (final size in [const Size(320, 530), const Size(510, 290)]) {
    testWidgets('narrow sizing, large labels and attribution in $size', (
      t,
    ) async {
      area['name'] =
          'Hamburg Innenstadt und Hafen City mit Bergedorf und Altona';
      await start(t, size: size, scale: 1.55, target: goal);
      await visible(t);
      expect(find.text('© OpenStreetMap'), findsOneWidget);
      await tap(t, find.text('Ca. 315 MB laden'));
      expect(commands.single.method, 'download');
      expect(t.takeException(), isNull);
    });
  }
}
