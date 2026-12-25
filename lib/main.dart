import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'drive/alternatives_page.dart';
import 'drive/dashboard_panel.dart';
import 'drive/drive.dart';
import 'drive/google_guidance.dart';
import 'drive/maneuver.dart';
import 'drive/itinerary_page.dart';
import 'drive/map.dart';
import 'drive/places.dart';
import 'drive/route.dart';
import 'drive/route_fuel_stop.dart';
import 'drive/sheets.dart';
import 'drive/vehicle_notices.dart';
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

class PrioCar extends StatefulWidget {
  const PrioCar(this.drive, {super.key});
  final Drive drive;
  @override
  State<PrioCar> createState() => _PrioCarState();
}

class _PrioCarState extends State<PrioCar> {
  late bool _vehicleDark;

  @override
  void initState() {
    super.initState();
    _vehicleDark = widget.drive.vehicleNight == true;
    widget.drive.addListener(_checkNight);
  }

  @override
  void didUpdateWidget(PrioCar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.drive == oldWidget.drive) return;
    oldWidget.drive.removeListener(_checkNight);
    _vehicleDark = widget.drive.vehicleNight == true;
    widget.drive.addListener(_checkNight);
  }

  void _checkNight() {
    final dark = widget.drive.vehicleNight == true;
    if (dark != _vehicleDark) setState(() => _vehicleDark = dark);
  }

  @override
  void dispose() {
    widget.drive.removeListener(_checkNight);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'PrioCar',
    debugShowCheckedModeBanner: false,
    theme: driveTheme(),
    darkTheme: driveTheme(Brightness.dark),
    themeMode: _vehicleDark ? ThemeMode.dark : ThemeMode.system,
    themeAnimationDuration: Duration.zero,
    home: Dashboard(widget.drive),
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
  int _shareRequest = 0;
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
    for (var n = 0; n < 60 && (!d.readyForRoute || d.googleBusy); n++) {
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
        !d.readyForRoute ||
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
    setState(() {});
    await selected.openMaps(
      context,
      stillCurrent: () =>
          mounted &&
          ticket == _selection &&
          _selected == selected &&
          d.demo == demo,
    );
    if (mounted && _selected == selected) setState(() {});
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
    // A failed link must leave any open destination search usable.
    final request = ++_shareRequest;
    final ticket = _selection;
    MapsDestination? dest;
    try {
      dest = await MapsShare.resolve(text);
    } on Exception {
      // A malformed share must not replace the current destination.
    }
    if (!mounted || ticket != _selection || request != _shareRequest) return;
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

  Future<PlannedTrip?> _chooseRoute(
    BuildContext page,
    List<Place> stops,
  ) async {
    if (stops.isEmpty || !d.canCompare) return null;
    final origin = d.here!;
    final selected = await Navigator.push<DriveRoute>(
      page,
      MaterialPageRoute(
        builder: (_) => AlternativesPage(
          d,
          origin,
          stops.last,
          via: stops.sublist(0, stops.length - 1),
        ),
      ),
    );
    if (!mounted || selected == null) return null;
    return d.planForChoice(selected) ??
        (stops.length == 1
            ? PlannedTrip(
                route: selected,
                arrivals: [selected.totalMeters],
                stops: stops,
                origin: origin,
                preferences: d.routePreferences,
                demo: d.demo,
              )
            : null);
  }

  Future<void> compareRemaining() async {
    final prior = d.route;
    final visited = d.visitedStops;
    final ticket = ++_selection;
    final chosen = await _chooseRoute(context, d.remainingStops);
    if (!mounted || ticket != _selection || chosen == null) return;
    if (prior != d.route || visited != d.visitedStops) {
      message('Die Route hat sich geändert. Bitte erneut vergleichen.');
      return;
    }
    final problem = await d.startPlan(chosen);
    if (mounted && problem != null) message(problem);
  }

  Future<void> plan(List<Place> stops) async {
    if (d.working || d.googleBusy || _guidanceOpen) return;
    final ticket = ++_selection;
    final prior = d.route;
    final visited = d.visitedStops;
    final result = await Navigator.push<PlannedTrip>(
      context,
      MaterialPageRoute(
        builder: (_) => ItineraryPage(
          d,
          stops,
          onCompare: d.googleMap ? null : _chooseRoute,
        ),
      ),
    );
    if (!mounted || ticket != _selection || result == null) return;
    if (prior != d.route || visited != d.visitedStops) {
      message('Die aktive Route hat sich geändert. Bitte neu planen.');
      return;
    }
    final problem = await d.startPlan(result);
    if (!mounted || ticket != _selection) return;
    if (problem != null) {
      message(problem);
    } else if (identical(d.route, result.route)) {
      setState(() => _selected = null);
    }
  }

  Future<void> reroute({bool skip = false}) async {
    final problem = await d.rerouteStops(skip: skip);
    if (mounted && problem != null) message(problem);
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
    final problem = d.vehicleRangeMeters != null && !d.demo
        ? await d.reviewRange(
            goal,
            countStart: selected != null && !selected.used,
            review: (origin, route) async {
              if (!mounted ||
                  _selected != selected ||
                  ModalRoute.isCurrentOf(context) != true) {
                return null;
              }
              return showFuelStops(
                context,
                d,
                origin,
                goal,
                route: route,
                warn: true,
              );
            },
          )
        : selected == null || selected.used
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
    if (!mounted || goal == null || ticket != _selection) return;
    if (identical(goal, d.resumeGoal) && d.places.unfinishedVia.isNotEmpty) {
      await plan([...d.places.unfinishedVia, goal]);
    } else {
      choose(goal);
    }
  }

  void gps() {
    if (d.demo) {
      // Service and permission state may have changed during simulation.
      d.startGps(ask: true);
    } else if (d.needsSettings) {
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

  Widget summary(bool demoOnMap) {
    final selection = _selected;
    final canDrive = d.located;
    final approach = d.approach;
    final showWarnings = canDrive && d.warnings && d.warning != null;
    final resume = selection == null && !d.reversing && d.visible
        ? d.resumeGoal
        : null;
    final quiet =
        resume == null &&
        d.openDoors == 0 &&
        selection == null &&
        canDrive &&
        approach == null &&
        !showWarnings;
    if (quiet && !d.working) {
      return d.demo && !demoOnMap
          ? SimulationBar(onGps: gps)
          : const SizedBox.shrink();
    }
    return SingleChildScrollView(
      primary: false,
      key: ObjectKey(selection),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (d.demo && !demoOnMap) SimulationBar(onGps: gps),
          Padding(
            padding: EdgeInsets.fromLTRB(
              14,
              selection == null ? (canDrive ? 4 : 20) : 10,
              14,
              selection == null && canDrive ? 4 : 8,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (d.openDoors != 0) DoorNotice(d.openDoors),
                if (resume != null)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.route_rounded, color: context.accent),
                    title: Text(
                      d.places.displayName(resume),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: const Text('Route fortsetzen'),
                    onTap: () => d.places.unfinishedVia.isEmpty
                        ? choose(resume)
                        : plan([...d.places.unfinishedVia, resume]),
                    trailing: IconButton(
                      tooltip: 'Route verwerfen',
                      icon: const Icon(Icons.close),
                      onPressed: d.dismissResume,
                    ),
                  ),
                if (showWarnings) CameraNotice(d),
                if (selection != null)
                  DestinationPanel(
                    selection,
                    onDismiss: () => choose(null),
                    onSwitch: _switchArrival,
                    onStart: () => start(selection.goal),
                    onCompare: () => compare(selection),
                    onPlan: () => plan([selection.goal]),
                    onMaps: () => _openMaps(selection),
                    onGps: gps,
                  )
                else if (!canDrive)
                  LocationPrompt(d, onGps: gps),
                if (canDrive &&
                    approach != null &&
                    (selection == null || !d.parked)) ...[
                  if (selection != null) const Divider(height: 16),
                  Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 480),
                      child: SignalSummary(d),
                    ),
                  ),
                ],
                if (selection == null && d.working)
                  const LinearProgressIndicator(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: _selected == null,
    onPopInvokedWithResult: (popped, _) {
      if (!popped && _selected != null) choose(null);
    },
    child: Scaffold(
      backgroundColor: context.panel,
      resizeToAvoidBottomInset: false,
      body: ListenableBuilder(
        listenable: d,
        builder: (context, _) => LayoutBuilder(
          builder: (context, bounds) {
            final goal = pending == null ? d.destination : null;
            final safe = MediaQuery.paddingOf(context);
            final wide = DriveLayout.sideBySide(
              BoxConstraints.tight(safe.deflateSize(bounds.biggest)),
            );
            // In landscape, free driving would otherwise leave an empty
            // sidebar between alerts. Keep the map mounted as signals come and go.
            final sidePanel =
                wide && (goal != null || pending != null || !d.located);
            final floating = goal == null && !sidePanel;
            // Keep simulated positioning clear without dedicating a permanent
            // strip to it on phones with enough space around the map marker.
            final demoOnMap =
                d.demo &&
                !wide &&
                bounds.maxWidth >= 350 &&
                bounds.maxHeight >= 690 &&
                MediaQuery.textScalerOf(context).scale(14) < 20;
            final bar = MapSearch(
              hasSelection: pending != null,
              // A chosen origin can be previewed even before the first
              // location fix. Starting guidance still requires a nearby fix.
              onPlan: pending == null ? () => plan(d.remainingStops) : null,
              floating: floating,
              onSearch: search,
              onSettings: settings,
            );
            final layout = DriveLayout(
              wide: sidePanel,
              navigating: goal != null,
              map: RoadMap(
                d,
                choose,
                pending: pending,
                toolbar: floating ? bar : null,
                badge: demoOnMap ? DemoBadge(onGps: gps) : null,
                key: ValueKey(d.googleMap ? 'google' : 'road'),
              ),
              header: goal != null
                  ? ManeuverBanner(
                      path:
                          d.located &&
                              !d.reversing &&
                              d.estimatedPosition == null
                          ? d.progress
                          : null,
                      destination: d.places.displayName(goal),
                      location: d.reversing
                          ? 'Rückwärtsgang'
                          : d.estimatedPosition != null
                          ? 'Position geschätzt'
                          : d.location,
                    )
                  : floating
                  ? const SizedBox.shrink()
                  : Padding(
                      padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                      child: SizedBox(height: 52, child: bar),
                    ),
              panel: (wide) => goal == null
                  ? summary(demoOnMap)
                  : NavigationSummary(
                      d,
                      wide: wide,
                      demoOnMap: demoOnMap,
                      onSearch: search,
                      onSettings: settings,
                      onMaps: () => openGoogleMaps(
                        context,
                        goal,
                        d.routePreferences,
                        d.viaPoints,
                      ),
                      onPlan: () => plan(d.remainingStops),
                      onCompare: d.canCompare ? compareRemaining : null,
                      onSkip: () => reroute(skip: true),
                      onGps: gps,
                      onRetry: () =>
                          d.viaPoints.isEmpty ? start(goal) : reroute(),
                    ),
            );
            return AnnotatedRegion<SystemUiOverlayStyle>(
              value:
                  (context.night || (goal != null && !wide)
                          ? SystemUiOverlayStyle.light
                          : SystemUiOverlayStyle.dark)
                      .copyWith(
                        statusBarColor: Colors.transparent,
                        systemNavigationBarColor: context.panel,
                        systemNavigationBarIconBrightness: context.night
                            ? Brightness.light
                            : Brightness.dark,
                      ),
              child: SafeArea(top: wide, child: layout),
            );
          },
        ),
      ),
    ),
  );
}
