import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:priobike/drive/camera_feed.dart';
import 'package:priobike/drive/drive.dart';
import 'package:priobike/drive/places.dart';
import 'package:priobike/drive/roadwork_feed.dart';
import 'package:priobike/drive/route.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'roadwork_fixture.dart';

const _start = LatLng(53.5, 10);
const _goal = LatLng(53.501, 10.001);

class _Gps extends GeolocatorPlatform {
  final fixes = StreamController<Position>.broadcast();
  bool permitted = true;
  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      LocationAccuracyStatus.precise;
  int starts = 0;
  @override
  Future<bool> isLocationServiceEnabled() async => true;
  @override
  Future<LocationPermission> checkPermission() async =>
      permitted ? LocationPermission.whileInUse : LocationPermission.denied;
  @override
  Stream<ServiceStatus> getServiceStatusStream() => const Stream.empty();
  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    starts++;
    return fixes.stream;
  }

  void emit(
    DateTime now, {
    double? lat,
    double? lon,
    double accuracy = 3,
    double speed = 10,
  }) => fixes.add(
    Position(
      longitude: lon ?? _start.longitude,
      latitude: lat ?? _start.latitude,
      timestamp: now,
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 1,
      heading: 0,
      headingAccuracy: 3,
      speed: speed,
      speedAccuracy: 1,
      hasHeading: true,
      hasSpeed: true,
    ),
  );
}

class _Routes extends RouteService {
  int searches = 0, requests = 0;
  final queries = <String>[];
  final suggestions = <(String, LatLng?)>[];
  bool Function()? canSend;
  Completer<List<Place>>? pendingSearch;
  Completer<void>? wait;
  @override
  Future<List<Place>> suggest(
    String query,
    LatLng? near, {
    required bool Function() isCurrent,
  }) async {
    canSend = isCurrent;
    suggestions.add((query, near));
    if (pendingSearch != null) return pendingSearch!.future;
    return const [
      Place('Markt', _goal),
      Place('Marktplatz', LatLng(53.6, 10.02)),
    ];
  }

  @override
  Future<List<Place>> search(String query, LatLng? near) async {
    searches++;
    queries.add(query);
    if (pendingSearch != null) return pendingSearch!.future;
    return List.generate(
      8,
      (i) => Place(
        '$query $i',
        LatLng(_goal.latitude + i * .0002, _goal.longitude),
      ),
    );
  }

  @override
  Future<DriveRoute> directions(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async {
    requests++;
    if (wait != null) await wait!.future;
    return DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'distance': 200,
          'duration': 60,
          'geometry': {
            'coordinates': [
              [10, 53.5],
              [10, 53.501],
              [10.001, 53.501],
            ],
          },
          'legs': [
            {
              'steps': [
                {
                  'name': 'Alte Straße',
                  'maneuver': {
                    'type': 'depart',
                    'location': [10, 53.5],
                  },
                },
                {
                  'name': 'Markt',
                  'maneuver': {
                    'type': 'turn',
                    'modifier': 'right',
                    'location': [10, 53.501],
                  },
                  'intersections': [
                    {
                      'location': [10, 53.501],
                      'lanes': [
                        {
                          'valid': false,
                          'indications': ['straight'],
                        },
                        {
                          'valid': true,
                          'indications': ['straight', 'right'],
                        },
                      ],
                    },
                  ],
                },
              ],
            },
          ],
        },
      ],
    });
  }
}

const _fuelStop = Place('Station am Park', LatLng(53.55, 9.995));
const _fuelGoal = LatLng(53.65, 10.001);

/// Keep the production waypoint decoder. Both legs share a real vertex and
/// the route reaches the original goal rather than ending at the station.
class _RangeRoutes extends _Routes {
  final lookups = <bool>[];
  int checked = 0;
  static final _via = <bool, ({DriveRoute route, double toStop})>{};

  // Decode the fixtures before entering the per-widget fake-clock zones.
  // All tests below remain stationary at the identical origin.
  static Future<void> prepare() async {
    final router = RouteService(
      client: MockClient((req) async {
        const points = [
          [10, 53.5],
          [9.995, 53.55],
          [10.001, 53.65],
        ];
        return http.Response(
          jsonEncode({
            'code': 'Ok',
            'routes': [
              {
                'geometry': {'coordinates': points},
                'distance': 16700,
                'duration': 1200,
                'legs': [
                  for (int i = 0; i < 2; i++)
                    {
                      'distance': i == 0 ? 5570 : 11130,
                      'steps': [
                        {
                          'maneuver': {'type': 'depart', 'location': points[i]},
                          'duration': i == 0 ? 400 : 800,
                        },
                        {
                          'maneuver': {
                            'type': 'arrive',
                            'location': points[i + 1],
                          },
                          'duration': 0,
                        },
                      ],
                    },
                ],
              },
            ],
          }),
          200,
        );
      }),
    );
    try {
      for (final charge in [false, true]) {
        _via[charge] = await router.viaStation(
          _start,
          _fuelStop,
          _fuelGoal,
          electric: charge,
        );
      }
    } finally {
      router.dispose();
    }
  }

  @override
  Future<DriveRoute> directions(
    LatLng here,
    LatLng destination, {
    bool Function()? active,
  }) async {
    if (destination != _fuelGoal) return super.directions(here, destination);
    requests++;
    return DriveRoute.fromOsrm({
      'code': 'Ok',
      'routes': [
        {
          'geometry': {
            'coordinates': [
              [10, 53.5],
              [10.001, 53.65],
            ],
          },
          'distance': 16680,
          'duration': 1170,
        },
      ],
    });
  }

  @override
  Future<List<Place>> stations(LatLng near, {required bool electric}) async {
    lookups.add(electric);
    return const [_fuelStop];
  }

  @override
  Future<({DriveRoute route, double toStop})> viaStation(
    LatLng here,
    Place station,
    LatLng destination, {
    required bool electric,
    bool Function()? active,
  }) async {
    checked++;
    if (station != _fuelStop || here != _start || destination != _fuelGoal) {
      throw StateError('Unexpected station route');
    }
    return _via[electric]!;
  }
}

class _Drive extends Drive {
  _Drive(
    _Routes routes, {
    String endpoint = cameraEndpoint,
    super.roadworkLoader,
  }) : super(
         services: routes,
         places: PlaceLibrary.memory(),
         feed: CameraFeed(endpoint: endpoint),
       );
  @override
  DateTime now = DateTime.utc(2026, 12, 20, 12);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const host = MethodChannel('priocar/projection');
  const media = MethodChannel('priocar/device');
  const codec = StandardMethodCodec();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final frames = <Map>[];
  final outputs = <String>[];
  late _Drive d;
  late _Gps gps;
  late _Routes routes;
  late GeolocatorPlatform old;
  late Completer<bool> ready;

  Future<dynamic> send(String method, [Object? data]) async {
    final reply = Completer<ByteData?>();
    await messenger.handlePlatformMessage(
      host.name,
      codec.encodeMethodCall(MethodCall(method, data)),
      reply.complete,
    );
    final response = await reply.future;
    return response == null ? null : codec.decodeEnvelope(response);
  }

  Future<void> reading(String method, Object? data) async {
    await messenger.handlePlatformMessage(
      media.name,
      codec.encodeMethodCall(MethodCall(method, data)),
      (reply) => codec.decodeEnvelope(reply!),
    );
  }

  setUp(() {
    old = GeolocatorPlatform.instance;
    gps = _Gps();
    GeolocatorPlatform.instance = gps;
    routes = _Routes();
    frames.clear();
    outputs.clear();
    SharedPreferences.setMockInitialValues({'lights': false});
    messenger.setMockMessageHandler('flutter/assets', (_) async => null);
    messenger.setMockMethodCallHandler(media, (call) async {
      outputs.add(call.method);
      if (call.method == 'startTrip') return true;
      return null;
    });
    messenger.setMockMethodCallHandler(host, (call) async {
      if (call.method == 'ready') return ready.future;
      if (call.method == 'frame') frames.add(call.arguments as Map);
      return null;
    });
  });
  tearDown(() {
    GeolocatorPlatform.instance = old;
    gps.fixes.close();
    messenger.setMockMessageHandler('flutter/assets', null);
    for (final channel in [host, media]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });

  Future<void> start(
    WidgetTester tester, {
    String endpoint = cameraEndpoint,
    RoadworkLoader? roadworkLoader,
  }) async {
    // Keep the in-memory place library's write queue in the widget test's zone.
    d = _Drive(routes, endpoint: endpoint, roadworkLoader: roadworkLoader);
    ready = Completer<bool>();
    ready.complete(true);
    await d.start();
    await tester.pump();
    gps.emit(d.now);
    await tester.pump(const Duration(milliseconds: 500));
  }

  group('route range review', () {
    setUpAll(_RangeRoutes.prepare);
    const goal = Place('Ufer', _fuelGoal);
    const request = {'name': 'Ufer', 'lat': 53.65, 'lon': 10.001};
    late _RangeRoutes service;
    late List<MethodCall> prompts;
    Future<void> setup(
      WidgetTester t, {
      double? range = 11800,
      bool? electric,
    }) async {
      routes.dispose();
      routes = service = _RangeRoutes();
      prompts = [];
      await start(t);
      gps.emit(d.now, speed: 0);
      await t.pump();
      await reading('vehicleRange', range);
      await reading('vehicleElectric', electric);
      expect(d.vehicleRangeMeters, range);
    }

    void choose(String? action, {Future<bool> Function()? confirm}) {
      messenger.setMockMethodCallHandler(host, (call) async {
        if (call.method == 'frame') {
          frames.add(call.arguments as Map);
          return null;
        }
        prompts.add(call);
        if (call.method == 'shortRange') return action;
        if (call.method == 'confirmStation') return confirm!();
        fail('Unexpected car prompt ${call.method}');
      });
    }

    testWidgets(
      'a station chosen from the alternative map survives a plain destination plan',
      (t) async {
        await setup(t);
        final via = await service.viaStation(
          _start,
          _fuelStop,
          _fuelGoal,
          electric: false,
        );
        final plan = PlannedTrip(
          route: via.route,
          arrivals: [via.route.totalMeters],
          stops: [goal],
          origin: _start,
          preferences: d.routePreferences,
        );
        expect(await d.startPlan(plan), isNull);
        expect(d.remainingStops, [_fuelStop, goal]);
        expect(d.toNextStop, closeTo(via.toStop, 1));
        d.dispose();
      },
    );

    for (final choice in ['direct', 'fuel', 'cancel']) {
      testWidgets('phone commits only the explicit $choice decision', (
        t,
      ) async {
        await setup(t);
        (bool, Place?, bool, LatLng)? preview;
        final result = await d.reviewRange(
          goal,
          countStart: true,
          review: (origin, direct) async {
            preview = (
              d.working,
              d.destination,
              d.places.recent.isEmpty,
              origin,
            );
            if (choice == 'direct') return direct;
            if (choice == 'cancel') return null;
            return (await service.viaStation(
              origin,
              _fuelStop,
              goal.point,
              electric: false,
            )).route;
          },
        );
        await t.pump();
        expect(preview, (true, null, true, _start));
        expect(result, isNull);
        expect(service.requests, 1);
        expect(d.working, false);
        expect(d.destination, choice == 'cancel' ? null : goal);
        expect(d.route?.station, choice == 'fuel' ? _fuelStop : null);
        expect(d.fuelWarning, choice == 'direct');
        expect(d.places.find(goal)?.visits, choice == 'cancel' ? null : 1);
        expect(d.places.find(_fuelStop), isNull);
        d.dispose();
      });
    }

    for (final choice in [
      'direct',
      'fuel',
      'charge',
      'cancel',
      'decline',
      'expired',
      'fallen',
      'detached',
    ]) {
      testWidgets('Android Auto range decision $choice', (t) async {
        final electric = choice == 'charge';
        bool? untouched;
        await setup(t, electric: electric);
        choose(
          choice == 'cancel'
              ? null
              : choice == 'direct'
              ? 'direct'
              : electric
              ? 'charge'
              : 'fuel',
          confirm: () async {
            untouched = d.destination == null && d.places.recent.isEmpty;
            if (choice == 'expired') await reading('vehicleRange', null);
            if (choice == 'fallen') await reading('vehicleRange', 5000.0);
            if (choice == 'detached') await send('detach');
            return choice != 'decline';
          },
        );
        final result = await send('route', request);
        await t.pump();
        expect(result, isNull);
        final lookup = choice != 'cancel' && choice != 'direct';
        final commit = const ['direct', 'fuel', 'charge'].contains(choice);
        expect(prompts.first.method, 'shortRange');
        expect(prompts.first.arguments, {
          'rangeKm': 11,
          'tripKm': 17,
          'offline': false,
          'electric': electric,
        });
        expect(service.lookups, lookup ? [electric] : []);
        expect(service.checked, lookup ? 1 : 0);
        if (lookup) {
          expect(untouched, isTrue);
          expect(prompts.last.method, 'confirmStation');
          expect(prompts.last.arguments, {
            'km': 6,
            'extra': 1,
            'name': _fuelStop.name,
            'electric': electric,
          });
        } else {
          expect(prompts, hasLength(1));
        }
        expect(d.working, false);
        expect(d.destination?.point, commit ? _fuelGoal : null);
        expect(d.route?.station, commit && lookup ? _fuelStop : null);
        expect(d.places.find(goal)?.visits, commit ? 1 : null);
        expect(d.places.find(_fuelStop), isNull);
        if (commit && lookup) {
          expect(
            d.progress?.instruction,
            contains(electric ? 'Ladestopp' : 'Tankstopp'),
          );
          expect(d.fuelWarning, isFalse);
        }
        d.dispose();
      });
    }

    testWidgets(
      'expired range never prompts on phone or car, fresh position still routes',
      (t) async {
        await setup(t);
        d.now = d.now.add(const Duration(seconds: 60));
        gps.emit(d.now, speed: 0);
        await t.pump();
        expect(d.vehicleRangeMeters, isNull);
        choose(null);
        expect(await send('route', request), isNull);
        expect(d.destination?.point, _fuelGoal);
        expect(prompts, isEmpty);
        final reviewed = await d.reviewRange(
          goal,
          countStart: false,
          review: (_, _) async => fail('Stale range must not prompt'),
        );
        expect(reviewed, isNull);
        expect(d.fuelWarning, isFalse);
        expect(service.lookups, isEmpty);
        d.dispose();
      },
    );

    testWidgets(
      'cancelling a replacement preserves the accepted route and recent visits',
      (t) async {
        await setup(t);
        const prior = Place('Existing', _goal);
        await d.navigate(prior);
        await t.pump();
        final route = d.route;
        choose(null);
        expect(await send('route', request), isNull);
        await d.reviewRange(
          goal,
          countStart: true,
          review: (_, _) async => null,
        );
        await t.pump();
        expect(d.route, same(route));
        expect(d.destination, prior);
        expect(d.places.find(goal), isNull);
        expect(d.places.find(prior)?.visits, 1);
        expect(service.lookups, isEmpty);
        d.dispose();
      },
    );

    for (final issue in ['offline', 'wrong kind', 'expired']) {
      testWidgets(
        'Android Auto cannot start an unapproved lookup after $issue',
        (t) async {
          await setup(t, electric: true);
          messenger.setMockMethodCallHandler(host, (call) async {
            if (call.method != 'shortRange') return null;
            if (issue == 'expired') await reading('vehicleRange', null);
            if (issue == 'offline') d.offlineMode = true;
            return issue == 'wrong kind' ? 'fuel' : 'charge';
          });
          expect(await send('route', request), isNull);
          expect(service.lookups, isEmpty);
          expect(d.destination, isNull);
          d.dispose();
        },
      );
    }
  });

  for (final endpoint in ['', 'native']) {
    testWidgets(
      'fresh camera settings load only the bundled data (endpoint: $endpoint)',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        rootBundle.evict('assets/drive/cameras.json');
        rootBundle.evict('assets/drive/streets.json');
        await start(tester, endpoint: endpoint);
        expect(d.warnings, isTrue);
        expect(d.cameraMode, CameraMode.offline);
        // The suite blocks assets. Reaching that error confirms an actual
        // bundled load was attempted without fallback to the online feed.
        expect(d.camerasFailed, isTrue);
        expect(outputs, isNot(contains('nearby')));
        d.setWarnings(false);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('warnings'), isFalse);
        expect(prefs.getString('cameraMode'), 'offline');
        d.dispose();
      },
    );
  }

  for (final (stored, expected) in const <(Object, int)>[
    (20, 20),
    (37, 37),
    (84, 84),
    (100, 100),
    (19, 30),
    (101, 30),
    ('invalid', 30),
  ]) {
    testWidgets('a stored speed cap of $stored restores as $expected km/h', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'cap': stored});
      await start(tester);
      expect(d.cap, expected);
      d.setCap(93);
      d.setCap(101);
      d.setCap(19);
      final prefs = await SharedPreferences.getInstance();
      expect(d.cap, 93);
      expect(prefs.getInt('cap'), 93);
      d.dispose();
    });
  }

  for (final (chosen, source) in const <(Object?, String?)>[
    (false, null),
    (false, 'offline'),
    (false, 'direct'),
    (null, 'direct'),
    (null, 'offline'),
    ('bad value', null),
  ]) {
    testWidgets(
      'the camera default cannot supersede warnings=$chosen, source=$source',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'warnings': ?chosen,
          'cameraMode': ?source,
        });
        await start(tester, endpoint: 'native');
        expect(d.warnings, isFalse);
        expect(d.camerasFailed, isFalse);
        expect(outputs, isNot(contains('nearby')));
        d.dispose();
      },
    );
  }

  testWidgets('a first-run opt-out wins while preferences are loading', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    ready = Completer<bool>()..complete(true);
    d = _Drive(routes, endpoint: 'native');
    final starting = d.start();
    d.setWarnings(false);
    await starting;
    gps.emit(d.now);
    await tester.pump(const Duration(milliseconds: 500));
    final prefs = await SharedPreferences.getInstance();
    expect(d.warnings, isFalse);
    expect(prefs.getBool('warnings'), isFalse);
    expect(d.camerasFailed, isFalse);
    expect(outputs, isNot(contains('nearby')));
    d.dispose();
  });

  for (final (stored, endpoint) in const <(Object?, String)>[
    ('retired-provider', 'native'),
    ('retired-provider', ''),
    (null, 'native'),
    (42, 'native'),
    ('direct', ''),
  ]) {
    testWidgets(
      'saved source $stored without valid consent resets before GPS (endpoint: $endpoint)',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'warnings': true,
          'cameraMode': ?stored,
          'lights': false,
          'cap': 40,
        });
        await start(tester, endpoint: endpoint);
        await tester.pump(const Duration(seconds: 1));
        expect(d.located, isTrue);
        expect(d.projecting, isTrue);
        expect(d.warnings, isFalse);
        expect(d.cameraMode, CameraMode.offline);
        expect(d.warning, isNull);
        expect(d.nearby, isEmpty);
        expect(d.cap, 40);
        final prefs = await SharedPreferences.getInstance();
        expect(prefs.getBool('warnings'), isFalse);
        expect(prefs.getString('cameraMode'), 'offline');
        expect(outputs.where((method) => method != 'awake'), ['vehicleReady']);
        d.dispose();
      },
    );
  }

  for (final source in [CameraMode.offline, CameraMode.direct]) {
    testWidgets('a valid saved ${source.name} choice survives startup', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({
        'warnings': true,
        'cameraMode': source.name,
        'lights': false,
      });
      await start(tester, endpoint: 'native');
      expect(d.warnings, isTrue);
      expect(d.cameraMode, source);
      expect(
        outputs.where((m) => m == 'nearby'),
        hasLength(source == CameraMode.direct ? 1 : 0),
      );
      d.dispose();
    });
  }

  testWidgets(
    'cold startup cannot restore a data source after the user switched it off',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'warnings': true,
        'cameraMode': 'direct',
        'lights': true,
        'cap': 40,
      });
      ready = Completer<bool>()..complete(true);
      d = _Drive(routes, endpoint: 'native');
      final starting = d.start();
      d.setWarnings(false);
      d.setLive(false);
      d.setCap(20);
      await starting;
      gps.emit(d.now);
      await tester.pump(const Duration(milliseconds: 500));
      final prefs = await SharedPreferences.getInstance();
      expect([d.warnings, d.live, d.cap], [false, false, 20]);
      expect(prefs.getBool('warnings'), false);
      expect(prefs.getString('cameraMode'), 'offline');
      expect(prefs.getBool('lights'), false);
      expect(prefs.getInt('cap'), 20);
      expect(outputs, isNot(contains('nearby')));
      d.dispose();
    },
  );

  for (final lost in [false, true]) {
    testWidgets(
      'a pending reroute cannot replace navigation after ${lost ? "GPS loss" : "leaving the proposed road"}',
      (tester) async {
        await start(tester);
        await d.navigate(const Place('Aktiv', _goal));
        final original = d.route;
        routes.wait = Completer<void>();
        final pending = d.navigate(const Place('Ersatz', _goal));
        gps.emit(d.now, lat: lost ? double.nan : 53.55);
        await tester.pump();
        routes.wait!.complete();
        expect(await pending, isNotNull);
        expect(d.destination?.name, 'Aktiv');
        expect(d.route, same(original));
        expect(d.working, isFalse);
        d.dispose();
      },
    );
  }

  testWidgets('a moving driver can accept a late response on the same road', (
    tester,
  ) async {
    await start(tester);
    routes.wait = Completer<void>();
    final pending = d.navigate(const Place('Ersatz', _goal));
    gps.emit(d.now, lat: 53.5008);
    await tester.pump();
    routes.wait!.complete();
    expect(await pending, isNull);
    expect(d.destination?.name, 'Ersatz');
    d.dispose();
  });

  testWidgets(
    'discarding the phone request keeps the active route and any car request',
    (tester) async {
      await start(tester);
      await d.navigate(const Place('Aktiv', _goal));
      final original = d.route;
      routes.wait = Completer<void>();
      final phone = d.navigate(const Place('Verworfen', _goal));
      expect(d.working, true);
      d.cancelPhoneRequest();
      expect(d.working, false);
      routes.wait!.complete();
      await phone;
      expect(d.route, same(original));
      expect(d.destination?.name, 'Aktiv');
      routes.wait = Completer<void>();
      final car = send('route', {'name': 'Auto', 'lat': 53.501, 'lon': 10.001});
      await tester.pump();
      d.cancelPhoneRequest();
      expect(d.working, true);
      routes.wait!.complete();
      await car;
      expect(d.destination?.name, 'Auto');
      expect(d.route, isNot(same(original)));
      expect(d.working, false);
      d.dispose();
    },
  );

  testWidgets(
    'centre screen cancellation preserves the connected instrument cluster',
    (tester) async {
      await start(tester);
      await d.navigate(const Place('Aktiv', _goal));
      final route = d.route;
      routes.wait = Completer<void>();
      final request = send('reroute');
      await tester.pump();
      expect(d.working, true);
      await send('cancelRequest');
      expect(d.working, false);
      expect(d.projecting, true);
      expect(frames.last['activeRoute'], true);
      routes.wait!.complete();
      await request;
      expect(d.route, same(route));
      routes.wait = Completer<void>();
      final phone = d.navigate(const Place('Telefon', _goal));
      await send('cancelRequest');
      expect(d.working, true);
      routes.wait!.complete();
      await phone;
      expect(d.destination?.name, 'Telefon');
      d.dispose();
    },
  );

  testWidgets(
    'detaching drops an unfinished car replacement but leaves phone requests alone',
    (tester) async {
      await start(tester);
      await d.navigate(const Place('Telefon', _goal));
      final original = d.route;
      routes.wait = Completer<void>();
      final request = send('route', {
        'name': 'Auto',
        'lat': 53.501,
        'lon': 10.001,
      });
      await tester.pump();
      expect(d.working, true);
      await send('detach');
      expect(d.working, false);
      routes.wait!.complete();
      await request;
      expect(d.route, same(original));
      expect(d.destination?.name, 'Telefon');
      await send('attach');
      routes.wait = Completer<void>();
      final phone = d.navigate(const Place('Telefon 2', _goal));
      await send('detach');
      expect(d.working, true);
      routes.wait!.complete();
      expect(await phone, isNull);
      expect(d.destination?.name, 'Telefon 2');
      d.dispose();
    },
  );

  testWidgets(
    'invalid or delayed GPS cannot resurrect old fixes and an ended stream can reconnect',
    (tester) async {
      await start(tester);
      d.now = d.now.add(const Duration(milliseconds: 100));
      gps.emit(d.now, lat: double.nan);
      gps.emit(d.now.subtract(const Duration(milliseconds: 50)));
      await tester.pump();
      expect(d.located, false);
      gps.emit(d.now, lon: 181);
      await tester.pump();
      expect(d.located, false);
      gps.emit(d.now);
      await tester.pump();
      expect(d.located, true);
      d.now = d.now.subtract(const Duration(seconds: 3));
      expect(d.located, false);
      gps.emit(d.now);
      await tester.pump();
      expect(d.located, true);
      await gps.fixes.close();
      await tester.pump();
      expect(d.located, false);
      await send('attach');
      await tester.pump();
      expect(gps.starts, 2);
      d.dispose();
    },
  );

  testWidgets('car-only detach flushes even a short drive before responding', (
    tester,
  ) async {
    await start(tester);
    d.active(false);
    d.now = d.now.add(const Duration(seconds: 9));
    gps.emit(d.now, lat: 53.5008);
    await tester.pump();
    expect(d.reports.current!.departure, isNotNull);
    await send('detach');
    final prefs = await SharedPreferences.getInstance();
    final journal = jsonDecode(prefs.getString('tripJournal.v2')!) as Map;
    final partial = jsonDecode(journal['pending'] as String) as Map;
    expect(partial['end'], d.now.millisecondsSinceEpoch);
    expect(partial['end'] - partial['start'], 9000);
    expect(partial['recovered'], isTrue);
    d.dispose();
  });

  testWidgets(
    'attached car owns a heartbeat independent of the media session',
    (tester) async {
      await start(tester);
      expect(frames.last['located'], true);
      expect(frames.last['status'], 'Freie Fahrt');
      expect(frames.last['road']['pins'], isNotEmpty);
      d.active(false);
      final count = frames.length;
      await tester.pump(const Duration(milliseconds: 499));
      expect(frames, hasLength(count));
      await tester.pump(const Duration(milliseconds: 1));
      expect(frames, hasLength(count + 1));
      expect(frames.last['road']['path'], isNull);
      expect(outputs, isNot(contains('panel')));
      expect(d.tripActive, isFalse);
      await send('attach');
      expect(frames.last['road']['camera'], isNotNull);
      expect(frames.last['road']['pins'], isNotEmpty);
      expect(frames.last['road']['weather'], hasLength(15));
      expect(gps.starts, 1);
      expect(gps.fixes.hasListener, isTrue);
      await send('detach');
      expect(gps.fixes.hasListener, isFalse);
      final stopped = frames.length;
      await tester.pump(const Duration(seconds: 1));
      expect(frames, hasLength(stopped));
      await send('attach');
      await tester.pump();
      expect(gps.starts, 2);
      expect(frames.last['located'], false);
      d.dispose();
    },
  );

  testWidgets(
    'removing the phone window restores native GPS on the surviving engine',
    (tester) async {
      await start(tester);
      d.active(false);
      expect(gps.starts, 1);
      d.phoneDetached();
      await tester.pump();
      expect(gps.starts, 2);
      expect(frames.last['located'], false);
      gps.emit(d.now);
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['located'], true);
      expect(frames.last['road']['pins'], isNotEmpty);
      expect(frames.last['road']['path'], isEmpty);
      await send('detach');
      expect(gps.fixes.hasListener, false);
      d.dispose();
    },
  );

  testWidgets('a roadwork is separate from traffic, ETA and the turn cue', (
    tester,
  ) async {
    await start(
      tester,
      roadworkLoader: (_, now) async => snapshot(
        member(
          pos: '10 53.5005',
          title: 'Alte Straße / Testort',
          begin: '19.12.2026',
          updated: '2026-12-19T10:00:00',
        ),
        stamp: now(),
      ),
    );
    await send('route', {'name': 'Ziel', 'lat': 53.501, 'lon': 10.001});
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 500));
    final nav = frames.last['nav'] as Map;
    expect(nav['roadworkLabel'], contains('Baustelle'));
    expect(nav['queueLabel'], isNull);
    expect(nav['trafficSource'], isNull);
    expect(nav['remainingSeconds'], 60);
    expect(nav['cue'], 'Rechts abbiegen · Markt');
    d.routing.setMunicipal(false);
    await tester.pump(const Duration(seconds: 1));
    expect(frames.last['nav']['roadworkLabel'], isNull);
    d.dispose();
  });

  testWidgets(
    'stationary map survives a slow fix but turn and signal data expire',
    (tester) async {
      await start(tester);
      d.kmh = 0;
      await send('route', {'name': 'Ziel', 'lat': 53.501, 'lon': 10.001});
      expect(frames.last['nav'], isNotNull);
      final id = frames.last['routeId'];
      expect(id, isA<int>());
      expect(frames.last['fresh'], true);
      d.now = d.now.add(const Duration(milliseconds: 2201));
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['located'], true);
      expect(frames.last['fresh'], false);
      expect(frames.last['activeRoute'], true);
      expect(frames.last['routeId'], id);
      expect(frames.last['nav'], isNull);
      expect(frames.last['panel'], isEmpty);
      expect(frames.last['road']['pins'], isNotEmpty);
      d.now = d.now.add(const Duration(seconds: 5));
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['located'], false);
      expect(frames.last['activeRoute'], true);
      expect(frames.last['routeId'], id);
      expect(frames.last['road']['pins'], isEmpty);
      expect(frames.last['road']['weather'], isEmpty);
      await send('stop');
      expect(frames.last['activeRoute'], false);
      expect(frames.last['routeId'], isNot(id));
      d.dispose();
    },
  );

  testWidgets(
    'only saved car selections use an entrance and stale rows recheck it',
    (tester) async {
      await start(tester);
      const address = Place('Hafenstraße', _goal);
      const garage = LatLng(53.502, 10.001);
      await d.places.save(
        address,
        tag: PlaceTag.work,
        entrance: (point: garage, preferred: true),
      );
      final row = (await send('suggest', 'Arbeit') as List).single as Map;
      expect(row['saved'], isTrue);
      expect(row['source'], 'Einfahrt');
      expect(await send('route', row), isNull);
      expect(d.destination?.point, garage);
      await tester
          .pump(); // Drive queues history writes after accepting the route.
      expect(d.places.recent.single.original.point, _goal);
      expect(
        await send('route', {
          'name': address.name,
          'lat': _goal.latitude,
          'lon': _goal.longitude,
        }),
        isNull,
      );
      expect(d.destination?.point, _goal);
      await d.places.save(address, tag: PlaceTag.work, clearEntrance: true);
      expect(await send('route', row), isNull);
      expect(d.destination?.point, _goal);
      expect(d.places.recent.single.visits, 1);
      expect(routes.queries, isEmpty);
      d.dispose();
    },
  );

  testWidgets('opening, filtering and choosing saved places never geocodes', (
    tester,
  ) async {
    await start(tester);
    const home = Place('Alte Straße 12', _goal);
    await d.places.save(home, label: 'Mein Haus', tag: PlaceTag.home);
    await d.places.save(
      const Place('Kontor', LatLng(53.502, 10.01)),
      tag: PlaceTag.work,
    );
    await d.places.save(const Place('Park', LatLng(53.502, 10.02)));
    const frequent = Place('Museum', LatLng(53.502, 10.04));
    await d.places.record(frequent);
    await d.places.record(frequent);
    await d.places.record(const Place('Markt', LatLng(53.502, 10.03)));
    final opened = await send('suggest', '') as List;
    expect(
      opened.map((e) => e['source']),
      containsAll(['Zuhause', 'Arbeit', 'Gespeichert', 'Häufig', 'Zuletzt']),
    );
    expect(await send('suggest', 'Privat'), isEmpty);
    expect(await send('suggest', 'Zuhause'), hasLength(1));
    final result = (await send('suggest', 'mein ha') as List).single as Map;
    expect(result['name'], home.name);
    expect(result['title'], 'Mein Haus');
    expect(result['source'], 'Zuhause');
    expect(await send('route', result), isNull);
    expect(d.destination?.point, _goal);
    expect(d.places.find(home)?.label, 'Mein Haus');
    expect(routes.requests, 1);
    expect(routes.queries, isEmpty);
    await send('detach');
    expect(await send('suggest', ''), isEmpty);
    d.dispose();
  });

  testWidgets(
    'car completions merge local places and never send links or coordinates',
    (tester) async {
      await start(tester);
      await d.places.save(const Place('Markt', _goal));
      for (final query in [
        '',
        'M',
        '53.55,9.99',
        '53.55,',
        'geo:53.55,9.99',
        'https://maps.app.goo.gl/private',
        'maps.google.com/?q=Hamburg',
      ]) {
        await send('autocomplete', query);
      }
      expect(routes.suggestions, isEmpty);
      final local = await send('suggest', 'Ma') as List;
      expect(local.single['source'], 'Gespeichert');
      final rows = await send('autocomplete', ' Ma ') as List;
      expect(routes.suggestions, [('Ma', _start)]);
      expect(rows.first, local.single);
      expect(rows.last['name'], 'Marktplatz');
      expect(rows, hasLength(2));
      expect(routes.queries, isEmpty);
      d.dispose();
    },
  );

  testWidgets(
    'editing, leaving or submitting invalidates queued car completions',
    (tester) async {
      await start(tester);
      for (final action in [
        'suggest',
        'cancelSearch',
        'cancelRequest',
        'search',
        'detach',
      ]) {
        final pending = routes.pendingSearch = Completer<List<Place>>();
        final old = send('autocomplete', 'Haf');
        await tester.pump();
        expect(routes.canSend!(), isTrue);
        routes.pendingSearch = null;
        await send(action, 'Hafen');
        expect(routes.canSend!(), isFalse, reason: action);
        pending.complete(const [Place('Spät', _goal)]);
        expect(await old, isEmpty);
      }
      expect(routes.queries, ['Hafen']);
      d.dispose();
    },
  );

  testWidgets(
    'explicit lookup merges distinct valid hits and keeps locals offline',
    (tester) async {
      await start(tester);
      for (int i = 0; i < 6; i++) {
        await d.places.save(
          Place('Markt $i', LatLng(53.501 + i * .001, 10.001)),
        );
      }
      final locals = await send('suggest', 'Markt') as List;
      expect(locals, hasLength(5));
      routes.pendingSearch = Completer<List<Place>>()
        ..complete(const [
          Place('Invalid', LatLng(91, 4)),
          Place('Bad longitude', LatLng(50, double.nan)),
          Place(' ', LatLng(53, 10)),
          Place('Markt 3, Hamburg', LatLng(53.50401, 10.001)),
          Place('Treffer Nord', LatLng(53.6, 10)),
          Place('Doppelter Treffer', LatLng(53.6, 10)),
          Place('Treffer Süd', LatLng(53.4, 10)),
        ]);
      final hits = await send('search', ' Markt ') as List;
      expect(hits, hasLength(5));
      expect(hits.take(3).every((e) => e['source'] == 'Gespeichert'), true);
      expect(hits.skip(3).map((e) => e['name']), [
        'Treffer Nord',
        'Treffer Süd',
      ]);
      expect(routes.queries, ['Markt']);
      routes.pendingSearch = Completer<List<Place>>();
      final offline = send('search', 'Markt');
      await tester.pump();
      routes.pendingSearch!.completeError(StateError('private URI'));
      expect(await offline, await send('suggest', 'Markt'));
      d.dispose();
    },
  );

  testWidgets(
    'a later edit or reconnect invalidates outstanding search replies',
    (tester) async {
      await start(tester);
      await d.places.save(const Place('Markt', _goal));
      for (final detach in [false, true]) {
        routes.pendingSearch = Completer<List<Place>>();
        final old = send('search', 'Markt');
        await tester.pump();
        if (detach) {
          await send('detach');
          await send('attach');
        } else {
          expect(await send('suggest', 'Kontor'), isEmpty);
        }
        routes.pendingSearch!.complete(const [
          Place('Treffer', LatLng(53.6, 10)),
        ]);
        expect(await old, isEmpty);
      }
      d.example();
      expect(await send('suggest', ''), isEmpty);
      expect(routes.searches, 2);
      d.dispose();
    },
  );

  testWidgets(
    'explicit search, route, reroute and stop share the local route',
    (tester) async {
      await start(tester);
      expect(await send('search', ' '), isEmpty);
      final results = await send('search', ' Markt ') as List;
      expect(results, hasLength(5));
      expect(results.first, {'name': 'Markt 0', 'lat': 53.501, 'lon': 10.001});
      expect(routes.searches, 1);
      expect(
        await send('route', {'name': 'Ziel', 'lat': double.nan, 'lon': 10}),
        isA<String>(),
      );
      expect(await send('reroute'), isA<String>());
      expect(routes.requests, 0);
      expect(await send('route', results.first), isNull);
      expect(d.destination?.name, 'Markt 0');
      expect(frames.last['road']['path'], hasLength(6));
      expect(frames.last['road']['steps'], hasLength(2));
      expect(frames.last['road']['distance'], 200.0);
      expect(frames.last['road']['steps'][1][3], 'turn');
      final nav = frames.last['nav'] as Map;
      expect(nav['cue'], 'Rechts abbiegen · Markt');
      expect(nav['lanes'], [
        [-1, 'straight'],
        [1, 'straight', 'right'],
      ]);
      expect(nav['laneMeters'], nav['turn']);
      expect(nav['laneSeconds'], closeTo(nav['turnSeconds'], .01));
      expect(frames.last['road']['laneSteps'], [
        [nav['turn'], nav['lanes']],
      ]);
      expect(nav['street'], 'Alte Straße');
      expect(nav['type'], 'turn');
      expect(nav['modifier'], 'right');
      expect(nav['remaining'], 200.0);
      expect(nav['remainingSeconds'], 60.0);
      expect(nav['turnSeconds'], closeTo(nav['turn'] * .3, .01));
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['road']['path'], isNull);
      expect(routes.requests, 1);
      expect(await send('reroute'), isNull);
      expect(routes.requests, 2);
      await send('stop');
      expect(d.destination, isNull);
      expect(frames.last.containsKey('nav'), false);
      expect(frames.last['road']['path'], isEmpty);
      d.dispose();
    },
  );

  testWidgets('GPS loss and demo clear sensitive map data', (tester) async {
    await start(tester);
    expect(d.progress, isNull);
    expect(frames.last['road']['pins'], isNotEmpty);
    d.now = d.now.add(const Duration(milliseconds: 2201));
    await tester.pump(const Duration(milliseconds: 500));
    expect(frames.last['located'], false);
    expect(frames.last['road']['camera'], isNull);
    expect(frames.last['road']['path'], isEmpty);
    expect(frames.last['road']['pins'], isEmpty);
    expect(frames.last['panel'], isEmpty);
    expect(frames.last['nav'], isNull);
    expect(
      await send('route', {'name': 'Ort', 'lat': 53.5, 'lon': 10}),
      isA<String>(),
    );
    expect(routes.requests, 0);
    d.example();
    expect(frames.last['demo'], true);
    expect(frames.last['located'], false);
    expect(frames.last['road']['camera'], isNull);
    expect(await send('search', 'Fake'), isEmpty);
    expect(routes.searches, 0);
    d.dispose();
  });

  testWidgets(
    'detach overrides a delayed ready, permission recovery needs no new engine',
    (tester) async {
      gps.permitted = false;
      ready = Completer<bool>();
      d = _Drive(routes);
      await d.start();
      await send('detach');
      ready.complete(true);
      await tester.pump(const Duration(seconds: 1));
      expect(frames, isEmpty);
      d.active(false);
      await send('attach');
      await tester.pump(const Duration(milliseconds: 500));
      expect(frames.last['status'], contains('erlauben'));
      expect(gps.starts, 0);
      gps.permitted = true;
      d.active(true);
      await tester.pump();
      expect(gps.starts, 1);
      expect(await d.startTrip(), true);
      d.active(false);
      await send('detach');
      expect(gps.fixes.hasListener, true);
      d.stopTrip(native: true);
      expect(gps.fixes.hasListener, false);
      d.dispose();
    },
  );
}
