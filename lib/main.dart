import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'drive/alternatives_page.dart';
import 'drive/drive.dart';
import 'drive/google_guidance.dart';
import 'drive/maneuver.dart';
import 'drive/map.dart';
import 'drive/places.dart';
import 'drive/route.dart';
import 'drive/sheets.dart';
import 'maps_share/maps_share.dart';

// Both Android Auto and the handset can be the first client. Only attach
// Flutter views when an Activity has installed the phone platform views.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('priocar/phone');
  final drive = Drive();
  bool? showing;
  void show(bool present) {
    if (showing == present) return;
    showing = present;
    if (present) {
      if (!drive.googleBusy) unawaited(drive.configureGoogle('status'));
      drive.active(true);
      runApp(PrioCar(drive, key: UniqueKey()));
    } else {
      drive.phoneDetached();
      if (WidgetsBinding.instance.rootElement != null) {
        runApp(const SizedBox.shrink());
      }
    }
  }

  channel.setMethodCallHandler((call) async {
    if (call.method == 'visible') show(call.arguments == true);
  });
  unawaited(drive.start());
  try {
    final attached = await channel.invokeMethod<bool>('ready');
    if (showing == null) show(attached == true);
  } on MissingPluginException {
    show(true);
  }
}

class PrioCar extends StatelessWidget {
  const PrioCar(this.drive, {super.key});
  final Drive drive;
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PrioCar',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: ink,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: mint,
            brightness: Brightness.dark,
          ).copyWith(
            primary: mint,
            onPrimary: ink,
            surface: ink,
            surfaceContainerHighest: surface,
          ),
    ),
    home: Dashboard(drive),
  );
}

class Dashboard extends StatefulWidget {
  const Dashboard(this.drive, {super.key});
  final Drive drive;
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> with WidgetsBindingObserver {
  Drive get d => widget.drive;
  late final StreamSubscription<String> incoming;
  late final CommuteLauncher _shortcuts;
  ({PlaceTag tag, int ticket, DateTime at})? _pendingShortcut;
  int _selection = 0;
  MapsDestination? _afterGuidance;
  PhoneDestination? _selected;
  Place? get pending => _selected?.goal;
  bool _guidanceOpen = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _shortcuts = CommuteLauncher(_commute);
    d.places.addListener(_refreshArrival);
    incoming = MapsShare.incoming.listen(
      _receive,
      onError: (_) => message('Maps-Link nicht erreichbar'),
    );
  }

  Future<void> _commute(PlaceTag tag) async {
    if (!mounted) return;
    // Android can dispatch the launcher action in onPostResume before the
    // Flutter window has focus. Wait for this foreground transition only.
    if (!d.visible) {
      _pendingShortcut = (tag: tag, ticket: _selection, at: d.now);
      return;
    }
    _pendingShortcut = null;
    final busy =
        _guidanceOpen ||
        d.destination != null ||
        d.working ||
        d.demo ||
        _selected?.opening == true;
    if (!busy) {
      // Pinning can take the user straight to the launcher. Dismiss only the
      // two passive setup pages, never an editor, dialog or live navigation.
      Navigator.popUntil(
        context,
        (route) =>
            route.isFirst ||
            !identical(route.settings, CommuteLauncher.passiveSetup),
      );
    }
    if (busy || ModalRoute.of(context)?.isCurrent != true) {
      message('Bitte zuerst die aktuelle Ansicht oder Navigation beenden.');
      return;
    }
    final request = ++_selection;
    bool current() =>
        mounted &&
        request == _selection &&
        !d.demo &&
        d.destination == null &&
        !d.working &&
        !_guidanceOpen;
    final entry = await resolveCommute(context, d, tag, current: current);
    if (!mounted ||
        !current() ||
        entry == null ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final mode = entry.commute;
    final goal = entry.defaultTarget;
    choose(goal);
    final selected = _selected!;
    if (mode == CommuteMode.maps || mode == CommuteMode.mapsWithTrip) {
      selected.tripBeforeMaps = mode == CommuteMode.mapsWithTrip;
      await _openMaps(selected);
      return;
    }
    if (mode == null) return;
    final ticket = _selection;
    // On cold start the phone may still be restoring the Google SDK or
    // acquiring its first fix. The preview stays available for cancellation.
    for (var n = 0; n < 60 && (!d.located || d.googleBusy); n++) {
      if (!mounted ||
          ticket != _selection ||
          !d.visible ||
          d.needsSettings ||
          d.needsService) {
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    if (!mounted ||
        ticket != _selection ||
        !d.visible ||
        d.demo ||
        !d.located ||
        d.destination != null ||
        d.working ||
        d.googleBusy ||
        ModalRoute.isCurrentOf(context) != true) {
      return;
    }
    final latest = d.places.tagged(tag);
    if (latest?.commute != mode ||
        latest?.original.point != entry.original.point ||
        latest?.defaultTarget.point != goal.point) {
      return;
    }
    if (mode == CommuteMode.google && !d.useGoogleRoute) {
      message('Google-Navigation zuerst unter Fahrt & Daten einrichten.');
      return;
    }
    await start(goal, forceStandard: mode == CommuteMode.standard);
  }

  Future<void> compare(PhoneDestination selected) async {
    if (!d.canCompare || _selected != selected || selected.opening) return;
    final origin = d.here!;
    final token = ++_selection;
    final initialRoute = d.route;
    final demo = d.demo;
    final choice = await Navigator.push<DriveRoute>(
      context,
      MaterialPageRoute(
        builder: (_) => AlternativesPage(d, origin, selected.goal),
      ),
    );
    if (!mounted ||
        choice == null ||
        token != _selection ||
        _selected != selected ||
        demo != d.demo ||
        !identical(initialRoute, d.route)) {
      return;
    }
    final error = await d.takeAlternative(
      selected.goal,
      choice,
      origin,
      countStart: !selected.used,
    );
    if (!mounted || token != _selection) return;
    if (error != null) {
      message(error);
    } else if (d.route == choice) {
      setState(() => _selected = null);
    }
  }

  Future<void> _openMaps(PhoneDestination selected) async {
    final ticket = _selection;
    final demo = d.demo;
    await selected.openMaps(
      context,
      stillCurrent: () =>
          mounted &&
          ticket == _selection &&
          _selected == selected &&
          d.demo == demo,
    );
  }

  void _refreshArrival() {
    final current = pending;
    if (current == null || current.addressPoint == null || _guidanceOpen) {
      return;
    }
    final entry = d.places.find(current);
    if (entry?.entrance?.point == current.point) return;
    _switchArrival(
      entry?.atEntrance ??
          Place(current.originalName ?? current.name, current.addressPoint!),
    );
  }

  void _switchArrival(Place goal) {
    final current = _selected;
    if (!mounted || current == null || current.goal.point == goal.point) return;
    _selection++;
    d.cancelPhoneRequest();
    setState(() => _selected = current.withArrival(goal));
  }

  Future<void> _receive(String text) async {
    final ticket = ++_selection;
    MapsDestination? dest;
    try {
      dest = await MapsShare.resolve(text);
    } on Exception {
      // A malformed share must not replace the current destination.
    }
    if (!mounted || ticket != _selection) return;
    if (dest == null) {
      message('Kein eindeutiges Ziel. Bitte den Ort in Maps teilen.');
      return;
    }
    if (_guidanceOpen) {
      // Never terminate live guidance as a side effect of a share intent.
      _afterGuidance = dest;
      message('Neues Ziel vorgemerkt. Zuerst die Navigation beenden.');
      return;
    }
    _preview(dest);
  }

  void _preview(MapsDestination dest) {
    Navigator.popUntil(context, (route) => route.isFirst);
    final point = dest.waypoint;
    if (point != null) {
      choose(
        Place(point.address ?? 'Google Maps', LatLng(point.lat, point.lon)),
      );
    } else {
      unawaited(search(dest.query!));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      d.active(true);
      final shortcut = _pendingShortcut;
      _pendingShortcut = null;
      if (shortcut != null && shortcut.ticket == _selection) {
        final age = d.now.difference(shortcut.at);
        if (!age.isNegative && age < const Duration(seconds: 3)) {
          unawaited(_commute(shortcut.tag));
        }
      }
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _pendingShortcut = null;
      d.active(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _shortcuts.dispose();
    d.places.removeListener(_refreshArrival);
    incoming.cancel();
    super.dispose();
  }

  void message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  void choose(Place? goal) {
    if (!mounted) return;
    _selection++;
    d.cancelPhoneRequest();
    setState(() {
      _selected = goal == null ? null : PhoneDestination(d, goal);
    });
  }

  Future<void> start(Place goal, {bool forceStandard = false}) async {
    final selected = _selected;
    if (goal != (selected?.goal ?? d.destination)) return;
    if (d.googleBusy ||
        d.working ||
        _guidanceOpen ||
        selected?.opening == true) {
      return;
    }
    _selection++;
    if (!forceStandard && d.useGoogleRoute && selected != null) {
      _guidanceOpen = true;
      d.setGoogleGuidance(true);
      GuidanceResult? result;
      try {
        result = await Navigator.push<GuidanceResult>(
          context,
          MaterialPageRoute(builder: (_) => GoogleGuidance.preview(selected)),
        );
      } finally {
        d.setGoogleGuidance(false);
        _guidanceOpen = false;
      }
      if (!mounted) return;
      d.guidancePath(null);
      final next = _afterGuidance;
      _afterGuidance = null;
      if (next != null) {
        setState(() => _selected = null);
        _preview(next);
        return;
      }
      if (_selected != selected || result == null) return;
      if (result == GuidanceResult.done) {
        setState(() => _selected = null);
        return;
      }
      // Only a deliberate tap on "Standardroute berechnen" shares this
      // destination with the independent routing service.
    }
    final problem = selected == null || selected.used
        ? await d.continueRoute(goal)
        : await d.navigate(goal);
    if (!mounted) return;
    if (problem != null) {
      message(problem);
    } else if (selected != null &&
        selected == _selected &&
        d.destination == goal) {
      setState(() => _selected = null);
    }
  }

  Future<void> search([String query = '']) async {
    final ticket = ++_selection;
    final goal = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => SearchPage(d, query: query)),
    );
    if (goal != null && ticket == _selection) choose(goal);
  }

  void gps() {
    if (d.needsSettings) {
      Geolocator.openAppSettings();
    } else if (d.needsService) {
      Geolocator.openLocationSettings();
    } else {
      d.startGps(ask: true);
    }
  }

  void settings() {
    _selection++;
    Navigator.push(
      context,
      MaterialPageRoute(
        settings: CommuteLauncher.passiveSetup,
        builder: (_) => SettingsPage(d),
      ),
    );
  }

  Widget header() => Padding(
    padding: const EdgeInsets.fromLTRB(14, 4, 4, 5),
    child: LayoutBuilder(
      builder: (context, box) {
        final brand =
            box.maxWidth >=
            195 + MediaQuery.textScalerOf(context).scale(19) * 4;
        return Row(
          children: [
            if (brand) ...[
              const Icon(Icons.navigation_rounded, color: mint, size: 23),
              const SizedBox(width: 5),
              const Text(
                'PrioCar',
                style: TextStyle(
                  fontSize: 19,
                  letterSpacing: -.6,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 10),
            ],
            Expanded(
              child: Material(
                color: surface,
                borderRadius: BorderRadius.circular(22),
                child: InkWell(
                  onTap: search,
                  borderRadius: BorderRadius.circular(22),
                  child: Padding(
                    padding: const EdgeInsets.all(10),
                    child: Row(
                      children: [
                        const Icon(Icons.search_rounded, color: mint, size: 20),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            switch (pending ?? d.destination) {
                              final goal? => d.places.displayName(goal),
                              null => 'Ziel suchen',
                            },
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            IconButton(
              onPressed: settings,
              icon: const Icon(Icons.tune),
              tooltip: 'Fahrt & Daten',
            ),
          ],
        );
      },
    ),
  );

  Widget detail(
    IconData icon,
    String title,
    String subtitle, {
    Color color = mint,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Container(
          padding: const EdgeInsets.all(9),
          decoration: BoxDecoration(
            color: color.withValues(alpha: .11),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 23),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: TextStyle(
                  color: color,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                subtitle,
                style: const TextStyle(color: muted, fontSize: 14),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ],
    ),
  );

  Widget destinationPreview(Place goal) {
    final title = d.places.displayName(goal);
    final original = goal.originalName ?? goal.name;
    final entry = d.places.find(goal);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    color: mint,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              DestinationBookmark(d, goal),
              IconButton(
                onPressed: () => choose(null),
                tooltip: 'Verwerfen',
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (title != original)
            Text(original, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (entry != null && entry.entrance != null)
            ArrivalChoice(
              entry,
              goal,
              _selected?.opening == true || d.working ? null : _switchArrival,
            )
          else
            Text(
              '${goal.point.latitude.toStringAsFixed(5)}, ${goal.point.longitude.toStringAsFixed(5)}',
              style: const TextStyle(color: muted, fontSize: 14),
            ),
        ],
      ),
    );
  }

  Widget summary() {
    final signal = d.current;
    final a = d.approach;
    final phase = signal?.last.phase;
    final estimate = d.phoneEstimate;
    final speed = estimate.displayedSpeed;
    final camera = d.warning;
    final selected = _selected;
    return SingleChildScrollView(
      key: ObjectKey(selected),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected != null) destinationPreview(selected.goal),
          if (d.demo)
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'BEISPIEL  ·  Position simuliert',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                      color: gold,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => d.startGps(ask: true),
                  child: const Text('Zum GPS'),
                ),
              ],
            ),
          if (!d.located) ...[
            detail(
              Icons.gps_fixed,
              d.location,
              'Freie Fahrt ohne Ziel oder Route mit Abbiegehinweisen',
            ),
            FilledButton.icon(
              onPressed: gps,
              icon: const Icon(Icons.near_me),
              label: Text(
                d.needsSettings || d.needsService
                    ? 'Einstellungen öffnen'
                    : 'Standort verwenden',
              ),
            ),
            TextButton(
              onPressed: d.example,
              child: const Text('Hamburg ausprobieren'),
            ),
          ],
          if (selected != null) ...[
            Text(
              d.googleMap
                  ? 'Google Navigation · Standort und Ziel gehen an Google. Routenanfragen können Kosten verursachen.'
                  : 'Start und Ziel gehen an OSRM / FOSSGIS.',
              style: const TextStyle(color: muted, fontSize: 12),
            ),
            FilledButton(
              onPressed: d.working || d.googleBusy || !d.located
                  ? null
                  : () => start(selected.goal),
              child: Text(
                d.demo
                    ? 'Beispielroute starten'
                    : d.googleMap
                    ? 'Google-Navigation starten'
                    : 'Route starten',
              ),
            ),
            if (!d.googleMap)
              TextButton.icon(
                onPressed: d.canCompare ? () => compare(selected) : null,
                icon: const Icon(Icons.alt_route_rounded, size: 19),
                label: const Text('Routen vergleichen'),
              ),
            TripBeforeMaps(selected),
            OutlinedButton.icon(
              onPressed: d.working ? null : () => _openMaps(selected),
              icon: const Icon(Icons.open_in_new_rounded, size: 19),
              label: const Text('In Google Maps starten'),
            ),
          ],
          if (d.working) const LinearProgressIndicator(),
          if (d.located && a == null && pending == null)
            detail(Icons.route_rounded, 'Freie Fahrt', signalStatus(d)),
          if (a != null) ...[
            detail(
              Icons.traffic_rounded,
              '${meters(a.meters)} · ${phaseLabel(d, phase)}',
              a.lane.name,
              color: phaseColor(phase),
            ),
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(15),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (speed != null)
                    Text(
                      speed,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 29,
                        color: estimate.speedColor,
                      ),
                    ),
                  estimate.detailText,
                  if (signal != null)
                    Text(
                      'Letzte Meldung vor ${d.now.difference(signal.last.when).inSeconds} s · Obergrenze ${d.cap}',
                      style: const TextStyle(color: muted, fontSize: 13),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: estimate.caution,
            ),
          ],
          if (d.warnings && d.located)
            if (camera != null)
              detail(
                camera.camera.mobile ? Icons.radar : Icons.camera_alt_rounded,
                '${meters(camera.meters)} · ${camera.camera.label}',
                '${d.street} · ${d.cameraSource(camera.camera)}',
                color: gold,
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 7),
                child: Text(
                  cameraStatus(d),
                  style: const TextStyle(color: gold),
                ),
              ),
          if (d.located &&
              !d.demo &&
              d.destination == null &&
              pending == null &&
              a == null)
            const Text(
              'Ziel in Google Maps teilen oder auf die Karte lange drücken.',
              style: TextStyle(color: muted),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    resizeToAvoidBottomInset: false,
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (ctx, _) {
          final goal = pending == null ? d.destination : null;
          return DriveLayout(
            navigating: goal != null,
            map: RoadMap(
              d,
              choose,
              pending: pending,
              key: ValueKey(d.googleMap ? 'google' : 'road'),
            ),
            header: goal == null
                ? header()
                : ManeuverBanner(
                    path: d.located ? d.progress : null,
                    destination: d.places.displayName(goal),
                    location: d.location,
                  ),
            panel: (wide) => goal == null
                ? summary()
                : NavigationSummary(
                    d,
                    wide: wide,
                    onSearch: search,
                    onSettings: settings,
                    onMaps: () => openGoogleMaps(context, goal),
                    onGps: gps,
                    onRetry: () => start(goal),
                  ),
          );
        },
      ),
    ),
  );
}
