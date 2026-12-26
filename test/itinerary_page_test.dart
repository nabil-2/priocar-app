import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:priobike/drive/charge_page.dart';
import 'package:priobike/drive/charge_ports.dart';
import 'package:priobike/drive/charge_register.dart';
import 'package:priobike/drive/city_visit.dart';
import 'package:priobike/drive/visit_tools.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/cameras.dart';
import 'package:priobike/drive/itinerary_page.dart';
import 'package:priobike/drive/journey_planner.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/route.dart';
import 'package:priobike/drive/sheets.dart';

import 'preview_platform.dart';

const _origin = LatLng(53.5, 10);
const _first = Place('Museum', LatLng(53.51, 10));
const _goal = Place('Hafen', LatLng(53.52, 10));
const _extra = Place('Theater', LatLng(53.53, 10));

class _Service extends RouteService {
  _Service({super.client});
  final requests = <List<Place>>[];
  Completer<void>? wait;
  bool fail = false;

  @override
  Future<({DriveRoute route, List<double> arrivals})> itinerary(
    LatLng here,
    List<Place> stops, {
    bool Function()? active,
  }) async {
    requests.add(stops);
    await wait?.future;
    if (fail) throw const RouteException('Keine durchgehende Route.');
    final route = DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'duration': stops.length * 120,
          'distance': stops.length * 1000,
          'geometry': {
            'coordinates': [
              [here.longitude, here.latitude],
              for (final stop in stops)
                [stop.point.longitude, stop.point.latitude],
            ],
          },
        },
      ],
    });
    return (
      route: route,
      arrivals: [
        for (var i = 1; i <= stops.length; i++)
          i * route.totalMeters / stops.length,
      ],
    );
  }
}

class _Drive extends Drive {
  _Drive(_Service service)
    : super(services: service, places: PlaceLibrary.memory()) {
    here = _origin;
    accuracy = 4;
  }
  @override
  bool get located => here != null;

  @override
  bool get warnings => cameraIndex != null || camerasFailed;

  @override
  CameraIndex? cameraIndex;
  @override
  bool get parked => !moving;
  bool moving = false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = PreviewPlatform();
  final channels = platform.channels;
  final frames = platform.frames;
  setUp(platform.install);
  tearDown(platform.remove);
  late _Drive d;
  late _Service service;
  PlannedTrip? accepted;

  Future<void> tap(WidgetTester t, Finder target) async {
    await Scrollable.ensureVisible(t.element(target), alignment: .5);
    await t.pumpAndSettle();
    await t.tap(target);
    await t.pumpAndSettle();
  }

  Future<void> open(
    WidgetTester t,
    List<Place> stops, {
    bool gps = true,
    http.Client? client,
    VoidCallback? onGps,
    Future<PlannedTrip?> Function(BuildContext, JourneyDraft)? compare,
  }) async {
    service = _Service(client: client);
    d = _Drive(service);
    if (!gps) d.here = null;
    accepted = null;
    addTearDown(d.dispose);
    await d.places.save(_first);
    await d.places.save(_goal);
    await d.places.save(_extra);
    await t.pumpWidget(
      MaterialApp(
        theme: driveTheme(),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Open'),
              onPressed: () async {
                accepted = await Navigator.push<PlannedTrip>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ItineraryPage(
                      d,
                      stops,
                      onCompare: compare,
                      onGps: onGps,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    await tap(t, find.text('Open'));
  }

  testWidgets(
    'city, matched and register visits keep the door, label and pause on recheck',
    (t) async {
      // Keep the shared FOSSGIS pacer on a single fake clock, just as
      // successive requests run on one event loop in a real session.
      for (final source in ['city', 'matched', 'register']) {
        const home = Place(
          'Mein Leseplatz',
          LatLng(53.52, 10),
          originalName: 'Bibliothek',
        );
        const station = Place('CCS', LatLng(53.519, 10));
        const evse = 'DE*ABC*E123';
        final site = RegisterSite(
          stationId: '1234567',
          address: 'Ladepark',
          point: station.point,
          stationKw: 125,
          maintenance: false,
          ports: 1,
          sockets: const [RegisterSocket(1, 'CCS Combo 2', 100, evse: evse)],
          meters: 115,
        );
        var walks = 0;
        await open(
          t,
          const [home],
          client: MockClient((req) async {
            expect(req.url.host, 'routing.openstreetmap.de');
            expect(req.url.path, startsWith('/routed-foot/'));
            final outward = walks++ % 2 == 0;
            final line = [
              [10.0, 53.519],
              [10.0, 53.52],
            ];
            return http.Response(
              jsonEncode({
                'code': 'Ok',
                'routes': [
                  {
                    'duration': outward ? 480 : 162,
                    'distance': 190,
                    'geometry': {
                      'coordinates': outward ? line : line.reversed.toList(),
                    },
                  },
                ],
              }),
              200,
            );
          }),
        );
        Future<VisitTools> preview() async {
          await tap(t, find.text('Route ansehen'));
          await tap(t, find.byTooltip('Details anzeigen'));
          return t.widget<VisitTools>(find.byType(VisitTools));
        }

        Future<VisitChange?> charger(VisitTools tools) {
          final navigator = Navigator.of(t.element(find.byType(VisitTools)));
          // Simulate the municipal endpoint only. Use the actual visit flow,
          // both pedestrian requests and the planner's own change handler.
          return navigator.push<VisitChange>(
            MaterialPageRoute(
              builder: (_) => ChargePage(
                tools.session,
                lookup: (p) async {
                  expect(p, home.point);
                  return [site];
                },
                load: (point, {required current}) async {
                  expect(point, home.point);
                  return [
                    ChargePort(
                      22,
                      station,
                      'C_CCS_2',
                      'AVAILABLE',
                      DateTime.now(),
                      115,
                      streamName: 'Ladepunkt $evse',
                    ),
                  ];
                },
              ),
            ),
          );
        }

        Future<void> check() async {
          await t.pumpAndSettle();
          if (source != 'register') {
            await tap(t, find.text('Ladepunkte suchen'));
          }
          if (source != 'city') {
            await tap(t, find.text('Laderegister Deutschland'));
            expect(
              find.textContaining('Hamburg · Frei gemeldet'),
              source == 'matched' ? findsOneWidget : findsNothing,
            );
            await tap(t, find.text('Zuteilung prüfen'));
            await t.enterText(find.byType(TextField), '85');
            await tap(t, find.text('Annahme übernehmen'));
            expect(
              find.textContaining('Zuteilung angenommen 85,0 kW'),
              findsOneWidget,
            );
          }
          await tap(t, find.text('Tarif, Leistung und Wege prüfen').first);
        }

        final tools = await preview();
        final pending = charger(tools);
        await check();
        d.moving = true;
        d.notifyListeners();
        await t.pumpAndSettle();
        expect(find.text('Wege berechnen'), findsNothing);
        expect(find.text('Zum Bearbeiten bitte anhalten.'), findsWidgets);
        await tap(t, find.text('Schließen'));
        d.moving = false;
        d.notifyListeners();
        await t.pumpAndSettle();
        await tap(t, find.text('Tarif, Leistung und Wege prüfen').first);
        final fields = find.byType(TextField);
        if (source != 'city') {
          expect(t.widget<TextField>(fields.at(4)).enabled, isFalse);
          expect(t.widget<TextField>(fields.at(4)).controller!.text, '100,0');
          expect(t.widget<TextField>(fields.at(5)).controller!.text, '85,0');
          expect(t.widget<TextField>(fields.at(5)).enabled, isFalse);
        }
        for (final (i, value) in [
          '60',
          '20',
          '70',
          '100',
          '100',
          '100',
          '30',
          '4',
          '2',
          '0,45',
          '20',
          '0,10',
        ].indexed) {
          if ((i == 4 || i == 5) && source != 'city') continue;
          await t.ensureVisible(fields.at(i));
          await t.enterText(fields.at(i), value);
        }
        t.testTextInput.hide();
        // Dialog actions stay fixed while the fields scroll.
        await t.tap(find.text('Wege berechnen'));
        await t.pump(const Duration(milliseconds: 350));
        await t.pumpAndSettle();
        if (source == 'register') {
          expect(find.text('Zum Laden dort parken'), findsNothing);
          await tap(t, find.text('Ohne Live-Status einplanen'));
          await tap(t, find.text('Abbrechen'));
          await tap(t, find.text('Ohne Live-Status einplanen'));
          await tap(t, find.text('Trotzdem einplanen'));
        } else {
          await tap(t, find.text('Zum Laden dort parken'));
        }
        final change = (await pending)!;
        expect(change.parking, 6);
        expect(change.walking, 8);
        expect(change.minutes, 41);
        expect(change.basePause, 30);
        expect(walks, 2);
        tools.onChange(change);
        await t.pumpAndSettle();
        expect(find.textContaining('Ladestopp'), findsWidgets);

        final next = await preview();
        final s = next.session;
        expect(s.plan.stops.single.name, home.name);
        expect(s.plan.stops.single.originalName, home.originalName);
        expect(s.plan.stops.single.addressPoint, home.point);
        expect(s.plan.stops.single.point, station.point);
        expect(s.plan.stops.single.chargingStop, isTrue);
        expect(s.draft.extras, (parking: 6, walking: 8, reserve: 0));
        final saved = s.draft.visits.single;
        final locked = saved.edit(locked: true);
        expect(locked.identity, same(saved.identity));
        expect(locked.basePause, 30);
        expect(locked.edit(minutes: 15).basePause, isNull);
        expect(JourneyVisit(saved.place).identity, isNot(same(saved.identity)));
        final slot = JourneySlot.fromLegs(s.draft, DateTime.utc(2026, 1, 1), [
          120,
        ])!;
        expect(slot.ready.difference(slot.arrivals.single).inMinutes, 14);
        final second = charger(next);
        await check();
        expect(t.widget<TextField>(fields.at(6)).controller!.text, '30');
        await tap(t, find.text('Abbrechen'));
        await t.pageBack();
        await t.pumpAndSettle();
        expect(await second, isNull);
        await tap(t, find.text('Starten'));
        expect(accepted!.stops.single.chargingStop, isTrue);
        expect(accepted!.route, s.plan.route);
        expect(service.requests.length, 2);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'offline catalogues need no live routing and close their controls while moving',
    (t) async {
      await open(t, const [_goal]);
      d.offlineMode = true;
      final r = DriveRoute.fromOsrm({
        'code': 'Ok',
        'routes': [
          {
            'duration': 100,
            'geometry': {
              'coordinates': [
                [10, 53.518],
                [10, 53.52],
              ],
            },
          },
        ],
      });
      final s = CityVisit(
        d,
        PlannedTrip(
          route: r,
          arrivals: [r.totalMeters],
          stops: const [_goal],
          origin: r.points.first,
          customOrigin: true,
          preferences: d.routePreferences,
        ),
        JourneyDraft([JourneyVisit(_goal)]),
        d.routing.revision,
      );
      expect(s.available, isFalse);
      final nav = Navigator.of(t.element(find.byType(ItineraryPage)));
      var queries = 0;
      final pending = nav.push<VisitChange>(
        MaterialPageRoute(
          builder: (_) => ChargePage(
            s,
            local: true,
            load: (_, {required current}) async =>
                fail('Unexpected network request'),
            lookup: (p) async {
              expect(p, _goal.point);
              queries++;
              return [
                RegisterSite(
                  stationId: '1234567',
                  address: 'Ladepark',
                  point: p,
                  stationKw: 22,
                  maintenance: false,
                  ports: 1,
                  sockets: const [RegisterSocket(1, 'Typ 2 · Kabel', 11)],
                  meters: 90,
                ),
              ];
            },
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('Ladepunkte suchen'), findsNothing);
      await tap(t, find.text('Laderegister Deutschland'));
      await tap(t, find.text('Zuteilung prüfen'));
      expect(find.text('Annahme anzeigen'), findsOneWidget);
      expect(find.text('Annahme übernehmen'), findsNothing);
      d.moving = true;
      d.notifyListeners();
      await t.pumpAndSettle();
      expect(find.text('Annahme anzeigen'), findsNothing);
      d.moving = false;
      d.notifyListeners();
      await t.pumpAndSettle();
      expect(find.text('Annahme anzeigen'), findsNothing);
      expect(find.text('Schließen'), findsOneWidget);
      await tap(t, find.text('Schließen'));
      await t.pageBack();
      await t.pumpAndSettle();
      await t.pageBack();
      await t.pumpAndSettle();
      expect(await pending, isNull);
      expect(queries, 1);
      expect(service.requests, isEmpty);
    },
  );

  testWidgets(
    'one-tap start sends the edited order once without opening a preview',
    (t) async {
      await open(t, const [_first, _goal]);
      expect(find.text('Starten').hitTestable(), findsOneWidget);
      expect(find.text('Route ansehen').hitTestable(), findsOneWidget);
      expect(service.requests, isEmpty);
      await tap(t, find.text('Starten'));
      expect(accepted!.stops, [_first, _goal]);
      expect(service.requests.single, [_first, _goal]);
      expect(frames, isEmpty);
    },
  );

  testWidgets('a restored rest must be replaced before routing or reversing', (
    t,
  ) async {
    const rest = Place('Wiese Ost', LatLng(53.531, 10.06), restStop: true);
    await open(t, const [
      _first,
      rest,
    ], compare: (_, _) => throw StateError('unverified'));
    expect(find.textContaining('Rastplatz im Routenplaner'), findsOneWidget);
    expect(
      t
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.swap_vert_rounded),
          )
          .onPressed,
      isNull,
    );
    expect(
      t
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Starten'))
          .onPressed,
      isNull,
    );
    for (final label in [
      'Rastplatz suchen',
      'Tankstopp hinzufügen',
      'Routen vergleichen',
      'Abfahrt planen',
    ]) {
      final tile = find.widgetWithText(ListTile, label);
      expect(t.widget<ListTile>(tile).onTap, isNull);
    }
    expect(service.requests, isEmpty);
  });

  testWidgets(
    'reverse endpoints pins the former position while keeping all intermediate visits',
    (t) async {
      await open(t, const [_first, _extra, _goal]);
      await tap(t, find.byTooltip('Start und Ziel tauschen'));
      d.here = const LatLng(53.55, 10.1);
      d.notifyListeners();
      await t.pumpAndSettle();
      expect(find.text('Standort beim Tausch'), findsOneWidget);
      await tap(t, find.text('Starten'));
      expect(accepted!.origin, _goal.point);
      expect(accepted!.customOrigin, isTrue);
      expect(accepted!.stops.map((p) => p.point), [
        _first.point,
        _extra.point,
        _origin,
      ]);
      expect(d.needsApproach(accepted!), isTrue);
    },
  );

  testWidgets(
    'a destination keeps its own parking and walking times across swaps',
    (t) async {
      await open(t, const [_first, _goal]);
      await tap(t, find.text('Abfahrt planen'));
      await tap(t, find.byTooltip('Parken'));
      await tap(t, find.text('10 Min.'));
      await tap(t, find.byTooltip('Fußweg'));
      await tap(t, find.text('5 Min.'));
      final confirm = find.text('Zeiten und Fixierungen übernehmen');
      await t.scrollUntilVisible(confirm, 180);
      await tap(t, confirm);
      for (final (park, walk) in [(0, 0), (10, 5)]) {
        await tap(t, find.byTooltip('Start und Ziel tauschen'));
        await tap(t, find.text('Abfahrt planen'));
        expect(find.text('Parken · $park Min. ▾'), findsOneWidget);
        expect(find.text('Fußweg · $walk Min. ▾'), findsOneWidget);
        await t.pageBack();
        await t.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'add from the map edits the current plan and invalidates only its outdated route',
    (t) async {
      await open(t, const [_goal]);
      await tap(t, find.text('Route ansehen'));
      expect(find.byTooltip('Route bearbeiten'), findsOneWidget);
      expect(find.textContaining('Ankunft ca.'), findsWidgets);
      await tap(t, find.byTooltip('Zwischenstopp hinzufügen'));
      await tap(t, find.text(_first.name));
      expect(service.requests, hasLength(1));
      await tap(t, find.text('Starten'));
      expect(service.requests, hasLength(2));
      expect(accepted!.stops.map((p) => p.name), [_first.name, _goal.name]);
    },
  );

  testWidgets(
    'returning from the preview reuses the calculated plan on direct start',
    (t) async {
      await open(t, const [_first, _goal]);
      await tap(t, find.text('Route ansehen'));
      await tap(t, find.byTooltip('Route bearbeiten'));
      await tap(t, find.text('Starten'));
      expect(service.requests, hasLength(1));
      expect(accepted!.stops, [_first, _goal]);
    },
  );

  testWidgets(
    'location remains an explicit choice and does not lose the itinerary',
    (t) async {
      var requests = 0;
      await open(t, const [_goal], gps: false, onGps: () => requests++);
      await tap(t, find.text('Starten'));
      expect(requests, 0);
      expect(service.requests, isEmpty);
      await tap(t, find.text('Standort verwenden'));
      expect(requests, 1);
      d.here = _origin;
      d.notifyListeners();
      await t.pumpAndSettle();
      await tap(t, find.text('Starten'));
      expect(accepted!.stops, [_goal]);
    },
  );

  testWidgets(
    'start stays visible in portrait, landscape and with larger text',
    (t) async {
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.65;
      t.view.physicalSize = const Size(320, 570);
      await open(t, const [_first, _extra, _goal]);
      for (final preview in [false, true]) {
        if (preview) await tap(t, find.text('Route ansehen'));
        for (final size in const [
          Size(320, 570),
          Size(640, 320),
          Size(915, 412),
          Size(384, 780),
        ]) {
          t.view.physicalSize = size;
          await t.pumpAndSettle();
          expect(find.text('Starten').hitTestable(), findsOneWidget);
          expect(t.takeException(), isNull);
        }
      }
      await tap(t, find.text('Starten'));
      expect(accepted!.stops, [_first, _extra, _goal]);
    },
  );

  testWidgets(
    'empty itinerary accepts a destination and permits drag reordering',
    (t) async {
      await open(t, const []);
      expect(find.text('Ziel wählen'), findsOneWidget);
      await tap(t, find.text('Route ansehen'));
      expect(service.requests, isEmpty);
      await tap(t, find.text('Ziel wählen'));
      await tap(t, find.text(_first.name));
      await tap(t, find.text('Ziel anhängen'));
      await tap(t, find.text(_goal.name));
      final first = find.byIcon(Icons.drag_handle).first;
      final last = find.byIcon(Icons.drag_handle).last;
      final delta = t.getCenter(last) - t.getCenter(first);
      final drag = await t.startGesture(t.getCenter(first));
      await t.pump();
      // Move through the insertion threshold between adjacent rows.
      for (var n = 0; n < 8; n++) {
        await drag.moveBy(delta / 8);
        await t.pump(const Duration(milliseconds: 32));
      }
      await t.pumpAndSettle();
      await drag.up();
      await t.pumpAndSettle();
      await tap(t, find.text('Route ansehen'));
      expect(service.requests.single.map((p) => p.name), ['Hafen', 'Museum']);
      await tap(t, find.text('Starten'));
      expect(accepted!.stops.last.name, _first.name);
    },
  );

  testWidgets(
    'insert, append, preview exact road geometry and start with no second route request',
    (t) async {
      await open(t, const [_goal]);
      expect(find.text('Aktueller Standort'), findsOneWidget);
      expect(find.textContaining('Start und alle Ziele an OSRM'), findsNothing);
      await tap(t, find.text('Zwischenstopp hinzufügen'));
      await tap(t, find.text(_first.name));
      await tap(t, find.text('Ziel anhängen'));
      await tap(t, find.text(_extra.name));
      expect(service.requests, isEmpty);
      await tap(t, find.text('Route ansehen'));
      expect(t.getSize(find.byType(AndroidView)), const Size(800, 600));
      expect(frames.first['alternatives'], isEmpty);
      await tap(t, find.byTooltip('Details anzeigen'));
      expect(find.byTooltip('Details ausblenden'), findsOneWidget);
      expect(find.text('6 Min. · 3,0 km'), findsOneWidget);
      expect(find.text('2 Min. · 1,0 km'), findsNWidgets(3));
      expect(d.destination, isNull);
      expect(d.route, isNull);
      expect(d.places.recent, isEmpty);
      expect(service.requests.single.map((p) => p.name), [
        'Museum',
        'Hafen',
        'Theater',
      ]);
      final frame = frames.first;
      expect(frame['path'], isA<Float64List>());
      expect(frame['path'], [53.5, 10, 53.51, 10, 53.52, 10, 53.53, 10]);
      expect((frame['pins'] as List).map((p) => p[3]), [
        'dot',
        'via1',
        'via2',
        'goal',
      ]);
      await tap(t, find.byTooltip('Details ausblenden'));
      await tap(t, find.byTooltip('Gesamte Route'));
      expect(frames.last['camera'].last, isTrue);
      expect(frames.last.containsKey('path'), isFalse);
      await t.pageBack();
      await t.pumpAndSettle();
      expect(accepted, isNull);
      await tap(t, find.text('Route ansehen'));
      await tap(t, find.text('Starten'));
      expect(accepted!.stops.map((p) => p.name), [
        'Museum',
        'Hafen',
        'Theater',
      ]);
      expect(accepted!.route.totalMeters, 3000);
      expect(accepted!.origin, _origin);
      expect(service.requests, hasLength(1));
      expect(d.places.recent, isEmpty);
    },
  );

  testWidgets(
    'accessible move, replace and remove only change the pending plan',
    (t) async {
      await open(t, const [_first, _goal]);
      await tap(t, find.byTooltip('Stopp 1 bearbeiten'));
      await tap(t, find.text('Nach unten'));
      expect(
        t.getTopLeft(find.text(_goal.name)).dy,
        lessThan(t.getTopLeft(find.text(_first.name)).dy),
      );
      await tap(t, find.text(_first.name));
      await tap(t, find.text(_extra.name));
      await tap(t, find.byTooltip('Stopp 1 bearbeiten'));
      await tap(t, find.text('Entfernen'));
      expect(find.text(_goal.name), findsNothing);
      expect(find.text(_extra.name), findsOneWidget);
      await tap(t, find.byTooltip('Routenoptionen'));
      await tap(t, find.text('Mautstraßen'));
      await t.pageBack();
      await t.pumpAndSettle();
      expect(find.textContaining('Maut meiden'), findsOneWidget);
      expect(
        find.textContaining('Start und alle Ziele an Valhalla'),
        findsNothing,
      );
      await tap(t, find.text('Route ansehen'));
      await tap(t, find.text('Starten'));
      expect(accepted!.stops.single.name, _extra.name);
      expect(accepted!.preferences.avoidTolls, isTrue);
      expect(d.destination, isNull);
    },
  );

  testWidgets(
    'custom origin previews without a fix and never starts at a remote point',
    (t) async {
      await open(t, const [_goal], gps: false);
      await tap(t, find.byTooltip('Startpunkt wählen'));
      await tap(t, find.text(_first.name));
      await tap(t, find.text('Route ansehen'));
      expect((frames.first['path'] as Float64List).take(2), [
        _first.point.latitude,
        _first.point.longitude,
      ]);
      expect(find.text('Starten'), findsNothing);
      await tap(t, find.text('Zurück zur Planung'));
      expect(accepted, isNull);
      expect(d.places.recent, isEmpty);
      d.here = _origin;
      d.notifyListeners();
      await t.pumpAndSettle();
      await tap(t, find.byTooltip('Startpunkt wählen'));
      await tap(t, find.text('Aktueller Standort'));
      await tap(t, find.text('Route ansehen'));
      await tap(t, find.text('Starten'));
      expect(accepted!.origin, _origin);
      expect(accepted!.customOrigin, isFalse);
    },
  );

  testWidgets(
    'map picks distinguish the start and goal and keep credits accessible',
    (t) async {
      await open(t, const [], gps: false);
      await tap(t, find.byTooltip('Startpunkt wählen'));
      await tap(t, find.text('Ort auf der Karte auswählen'));
      await platform.send('loaded');
      platform.centre = [53.51, 10.0];
      await t.pumpAndSettle();
      await tap(t, find.text('Punkt übernehmen'));
      await tap(t, find.byTooltip('Ziel wählen auf der Karte'));
      await platform.send('loaded');
      platform.centre = [53.53, 10.1];
      await t.pumpAndSettle();
      await tap(t, find.text('Punkt übernehmen'));
      expect(find.text('Start · 53.51000, 10.00000'), findsOneWidget);
      expect(find.text('Ziel · 53.53000, 10.10000'), findsOneWidget);
      await tap(t, find.text('Route ansehen'));
      await t.pump(const Duration(seconds: 7));
      expect(find.text('© OpenStreetMap'), findsNothing);
      await platform.send('loaded');
      await t.pump();
      expect(find.text('© OpenStreetMap'), findsOneWidget);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(find.byTooltip('Kartendaten und Lizenzen'), findsOneWidget);
      await platform.send('failed');
      await t.pumpAndSettle();
      await tap(t, find.text('Karte neu laden'));
      await t.pump(const Duration(seconds: 6));
      expect(find.byTooltip('Kartendaten und Lizenzen'), findsNothing);
      await platform.send('loaded');
      await t.pump();
      expect(find.text('© OpenStreetMap'), findsOneWidget);
      await t.pump(const Duration(seconds: 4));
      expect(find.text('© OpenStreetMap'), findsOneWidget);
      await t.pump(const Duration(seconds: 1));
      await t.pumpAndSettle();
      expect(find.text('© OpenStreetMap'), findsNothing);
      await tap(t, find.byTooltip('Kartendaten und Lizenzen'));
      expect(find.text('Kartendaten und Lizenzen'), findsOneWidget);
      expect(accepted, isNull);
    },
  );

  testWidgets('map selection is explicit and updates the intended stop', (
    t,
  ) async {
    await open(t, const [_goal]);
    await tap(t, find.byTooltip('Zwischenstopp hinzufügen auf der Karte'));
    expect(find.text('Karte unter dem Pin verschieben'), findsOneWidget);
    await platform.send('loaded');
    await platform.send('choose', [53.78, 10.3]);
    expect(platform.picks, 0);
    platform.centre = [53.51, 10.0];
    await t.pumpAndSettle();
    await tap(t, find.text('Punkt übernehmen'));
    expect(find.text('Kartenpunkt'), findsOneWidget);
    expect(service.requests, isEmpty);
    await tap(t, find.text('Route ansehen'));
    await tap(t, find.text('Starten'));
    expect(accepted!.stops.map((p) => p.point), [_first.point, _goal.point]);
  });

  testWidgets(
    'new GPS position invalidates a preview and stale starts stay in editor',
    (t) async {
      await open(t, const [_first, _goal], gps: false);
      final preview = find.byWidgetPredicate((w) => w is FilledButton);
      expect(t.widget<FilledButton>(preview).onPressed, isNull);
      d.here = _origin;
      d.notifyListeners();
      await t.pump();
      await tap(t, find.text('Route ansehen'));
      d.here = const LatLng(53.501, 10);
      d.notifyListeners();
      await t.pump();
      expect(find.text('Starten'), findsNothing);
      await tap(t, find.text('Zurück zur Planung'));
      expect(find.textContaining('Bitte neu planen.'), findsOneWidget);
      expect(accepted, isNull);
      await tap(t, find.text('Route ansehen'));
      await tap(t, find.text('Starten'));
      expect(accepted!.origin, d.here);
      expect(service.requests, hasLength(2));
    },
  );

  testWidgets(
    'failed routing leaves the editor intact, exiting cancels presentation',
    (t) async {
      await open(t, const [_first, _goal]);
      service.fail = true;
      await tap(t, find.text('Route ansehen'));
      expect(find.text('Keine durchgehende Route.'), findsOneWidget);
      expect(find.text('Hafen'), findsOneWidget);
      service.fail = false;
      service.wait = Completer<void>();
      await t.tap(find.text('Route ansehen'));
      await t.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await t.pageBack();
      await t.pumpAndSettle();
      service.wait!.complete();
      await t.pumpAndSettle();
      expect(find.text('Open'), findsOneWidget);
      expect(accepted, isNull);
      expect(channels, isEmpty);
    },
  );

  testWidgets(
    'nine visits including repeats retain unique keys and cannot grow further',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 530));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = 1.55;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await open(t, List.generate(9, (i) => i.isEven ? _first : _goal));
      await t.scrollUntilVisible(find.textContaining('Maximal 9 Ziele'), 250);
      expect(find.text('Ziel anhängen'), findsNothing);
      expect(find.text('Zwischenstopp hinzufügen'), findsNothing);
      await tap(t, find.byTooltip('Stopp 9 bearbeiten'));
      await tap(t, find.text('Entfernen'));
      expect(find.text('Ziel anhängen'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('a restored approach keeps all nine original visits', (t) async {
    final stops = List.generate(
      10,
      (i) => Place('Besuch $i', LatLng(53.501 + i * .001, 10)),
    );
    await open(t, stops);
    await t.scrollUntilVisible(
      find.textContaining('Die Anfahrt'),
      250,
      scrollable: find
          .descendant(
            of: find.byType(ReorderableListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Ziel anhängen'), findsNothing);
    await tap(t, find.text('Route ansehen'));
    expect(service.requests.single, stops);
    await tap(t, find.text('Starten'));
    expect(accepted!.stops, stops);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'late camera pins and source changes preserve the viewport and stop icons',
    (t) async {
      await open(t, const [_first, _goal]);
      await tap(t, find.text('Route ansehen'));
      await platform.send('loaded');
      await platform.send('gesture');
      d.camerasFailed = true;
      d.notifyListeners();
      await t.pumpAndSettle();
      expect(find.text('Offline-Kameras nicht verfügbar'), findsOneWidget);
      d.camerasFailed = false;
      d.cameraIndex = CameraIndex([
        const Camera(LatLng(53.505, 10), 'Blitzer'),
        Camera(_first.point, 'Duplicate of stop'),
        Camera(_goal.point, 'Duplicate of goal'),
        const Camera(LatLng(53.516, 10), 'Blitzer'),
        const Camera(LatLng(53.517, 10.02), 'Outside'),
      ]);
      d.notifyListeners();
      await t.pumpAndSettle();
      expect(find.text('Offline-Kameras nicht verfügbar'), findsNothing);
      final pins = frames.last['pins'] as List;
      expect(pins.map((p) => p.first).toSet().length, pins.length);
      expect(
        pins.map((p) => p[3]),
        unorderedEquals(['dot', 'camera', 'camera', 'via1', 'goal']),
      );
      expect(frames.skip(1).every((f) => f.keys.single == 'pins'), isTrue);
      d.cameraIndex = null;
      d.notifyListeners();
      await t.pumpAndSettle();
      expect((frames.last['pins'] as List).map((p) => p[3]), [
        'dot',
        'via1',
        'goal',
      ]);
      await t.pageBack();
      await t.pumpAndSettle();
      final count = frames.length;
      d.cameraIndex = CameraIndex([]);
      d.notifyListeners();
      await t.pumpAndSettle();
      expect(frames.length, count);
    },
  );

  testWidgets(
    'comparison returns the selected ordered plan without loading a preview',
    (t) async {
      PlannedTrip? compared;
      await open(
        t,
        const [_first, _goal],
        compare: (_, draft) async {
          expect(draft.cautious, isTrue);
          final stops = [for (final visit in draft.visits) visit.place];
          expect(stops, [_first, _goal]);
          return compared = await d.planTrip(stops);
        },
      );
      await tap(t, find.text('Abfahrt planen'));
      await tap(t, find.text('Vorsichtig planen'));
      final confirm = find.text('Zeiten und Fixierungen übernehmen');
      await t.scrollUntilVisible(confirm, 180);
      await tap(t, confirm);
      await tap(t, find.text('Routen vergleichen'));
      expect(accepted, isNotNull);
      expect(accepted, same(compared));
      expect(service.requests, hasLength(1));
      expect(channels, isEmpty);
    },
  );
}
