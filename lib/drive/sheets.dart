import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import '../maps_share/resolve.dart';
import 'design.dart';
import 'handbook.dart';
import 'journey_tools.dart';
import 'routes_api.dart' show googleTollPasses;
import 'drive.dart';
import 'fuel_prices.dart' show fuelProvider, fuelLicence;
import 'fuel_search.dart';
import 'camera_feed.dart';
import 'coverage.dart';
import 'garage_page.dart';
import 'landmark_tour.dart';
import 'map.dart' show MapPointPicker;
import 'parking_deck_page.dart';
import 'places.dart';
import 'reports_page.dart';
import 'trip_page.dart';
import 'route.dart';
import 'offline_page.dart';

export 'design.dart';

part 'traffic_settings.dart';
part 'routing_settings.dart';
part 'route_options_page.dart';
part 'places_ui.dart';
part 'places_commute.dart';
part 'places_entrance.dart';

const credits = '© OpenStreetMap contributors';
const copyrightUrl = 'https://www.openstreetmap.org/copyright';
const fixUrl = 'https://www.openstreetmap.org/fixthemap';

Future<void> openLink(String url) async {
  try {
    await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    /* Optional browser. */
  }
}

class SearchPage extends StatefulWidget {
  final Drive drive;
  final String query;
  final PlaceTag? _assignment;
  final VoidCallback? onUseLocation;
  final Place? seed;
  const SearchPage(
    this.drive, {
    super.key,
    this.query = '',
    this.onUseLocation,
    this.seed,
  }) : _assignment = null;
  const SearchPage._assign(this.drive, this._assignment)
    : query = '',
      onUseLocation = null,
      seed = null;
  @override
  State<SearchPage> createState() => _SearchState();
}

class _SearchState extends State<SearchPage> {
  late final text = TextEditingController(text: widget.query);
  final field = FocusNode();
  List<Place> results = [];
  Timer? _debounce;
  bool busy = false, _submitted = false;
  String? notice;
  int revision = 0;

  void _cancelQueries() {
    _debounce?.cancel();
    revision++;
    busy = false;
    _submitted = false;
  }

  void changed(String value) {
    _cancelQueries();
    setState(() {
      results = [];
      notice = null;
    });
    final query = value.trim();
    if (!canSuggestPlace(query)) return;
    _debounce = Timer(const Duration(milliseconds: 280), () {
      if (mounted && ModalRoute.isCurrentOf(context) == true) {
        unawaited(search(automatic: true));
      }
    });
  }

  Future<void> choose(Place place) async {
    setState(_cancelQueries);
    final tag = widget._assignment;
    if (tag == null) {
      Navigator.pop(context, place);
      return;
    }
    if (await _editPlace(context, widget.drive, place, tag: tag) &&
        mounted &&
        ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context);
    }
  }

  Future<void> _fuel() async {
    field.unfocus();
    setState(_cancelQueries);
    final choice = await chooseFuel(context, widget.drive);
    if (mounted && choice != null) await choose(choice.place);
  }

  Future<void> _pickMapPoint() async {
    field.unfocus();
    setState(_cancelQueries);
    final point = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPointPicker(widget.drive, widget.seed),
      ),
    );
    if (mounted && point != null && ModalRoute.isCurrentOf(context) == true) {
      await choose(point);
    }
  }

  Future<void> manage(bool history) async {
    FocusScope.of(context).unfocus();
    setState(_cancelQueries);
    final selected = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => _PlacesPage(widget.drive, history: history),
      ),
    );
    if (mounted &&
        selected != null &&
        ModalRoute.isCurrentOf(context) == true) {
      await choose(selected);
    }
  }

  Future<void> search({bool automatic = false}) async {
    final query = text.text.trim();
    if (query.isEmpty) return;
    if (!automatic) {
      _debounce?.cancel();
      field.unfocus();
      // Enter can race a live request for this exact input. Keep that
      // request, or the successful results already on screen, without
      // submitting a second lookup. Empty/error results can be retried.
      if (busy) {
        setState(() => _submitted = true);
        return;
      }
      if (results.isNotEmpty) return;
    }
    final ticket = ++revision;
    bool current() =>
        mounted &&
        ticket == revision &&
        ModalRoute.isCurrentOf(context) == true;
    setState(() {
      busy = true;
      _submitted = !automatic;
      notice = null;
    });
    try {
      var address = query;
      if (!automatic && isMapInput(query)) {
        final parsed = await resolveMapsShare(query);
        if (!mounted || !current()) return;
        if (parsed == null) throw const FormatException();
        final place = parsed.waypoint;
        if (place != null) {
          await choose(
            Place(place.address ?? 'Google Maps', LatLng(place.lat, place.lon)),
          );
          return;
        }
        address = parsed.query!;
      }
      final service = widget.drive.services;
      final near = widget.drive.located ? widget.drive.here : null;
      final found = automatic
          ? await service.suggest(query, near, isCurrent: current)
          : await service.search(address, near);
      if (!current()) return;
      results = found;
      if (results.isEmpty) {
        notice = 'Keine Treffer. Ort oder Straße ergänzen.';
      }
    } on FormatException {
      if (current()) {
        notice = isMapInput(query)
            ? 'Kein eindeutiges Ziel im Link. Ort direkt in Maps teilen.'
            : 'Suche nicht verfügbar';
      }
    } on RouteException catch (e) {
      if (current()) notice = e.message;
    } catch (_) {
      if (current()) notice = 'Suche nicht verfügbar';
    } finally {
      if (mounted && ticket == revision) {
        setState(() {
          busy = false;
          if (!_submitted &&
              notice != null &&
              widget.drive.places.suggestions(query).isNotEmpty) {
            notice = null;
          }
        });
      }
    }
  }

  @override
  void dispose() {
    _cancelQueries();
    field.dispose();
    text.dispose();
    super.dispose();
  }

  Future<void> _searchInfo() => showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Suche & Datenschutz'),
      scrollable: true,
      content: Text(
        widget.drive.offlineMode
            ? 'Offline-Vorschläge enthalten keine Hausnummern. Maps-Kurzlinks gehen erst mit „Suchen“ an Google.'
            : 'Ab 2 Zeichen gehen Suchtext und ggf. dein ungefährer Standort an Photon. Maps-Kurzlinks gehen erst mit „Suchen“ an Google.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Schließen'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final query = text.text.trim();
    final assigning = widget._assignment != null;
    final scale = MediaQuery.textScalerOf(context);
    final largeText = scale.scale(16) > 22;
    final wrapTitle = largeText && MediaQuery.sizeOf(context).width < 400;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: wrapTitle ? scale.scale(21) * 2.6 : null,
        title: Text(
          assigning
              ? '${_tagName(widget._assignment!)} festlegen'
              : widget.onUseLocation != null
              ? 'Startpunkt wählen'
              : 'Ziel wählen',
          maxLines: assigning || wrapTitle ? 2 : 1,
        ),
        actions: [
          IconButton(
            tooltip: 'Auf Karte wählen',
            icon: const Icon(Icons.map_outlined),
            onPressed: _pickMapPoint,
          ),
          if (!assigning && query.isNotEmpty)
            IconButton(
              tooltip: 'Orte verwalten',
              icon: const Icon(Icons.bookmarks_outlined),
              onPressed: () => manage(false),
            ),
          IconButton(
            tooltip: 'Suche & Datenschutz',
            icon: const Icon(Icons.info_outline),
            onPressed: _searchInfo,
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.drive.places,
          builder: (context, _) => ListView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              TextField(
                controller: text,
                focusNode: field,
                autofocus:
                    !assigning ||
                    (assigning &&
                        !widget.drive.located &&
                        widget.drive.places.loaded &&
                        widget.drive.places.saved.isEmpty &&
                        widget.drive.places.recent.isEmpty),
                textInputAction: TextInputAction.search,
                autocorrect: false,
                enableSuggestions: false,
                enableIMEPersonalizedLearning: false,
                onChanged: changed,
                onSubmitted: (_) => search(),
                decoration: InputDecoration(
                  labelText: largeText
                      ? (widget.onUseLocation != null ? 'Start' : 'Ziel')
                      : widget.drive.offlineMode
                      ? 'Offline · Ort oder Straße'
                      : assigning
                      ? 'Adresse, Koordinaten oder Maps-Link'
                      : 'Adresse, Ort oder Maps-Link',
                  suffixIcon: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (text.text.isNotEmpty)
                          IconButton(
                            onPressed: () {
                              text.clear();
                              changed('');
                              field.requestFocus();
                            },
                            icon: const Icon(Icons.close),
                            tooltip: 'Eingabe löschen',
                          ),
                        IconButton.filled(
                          onPressed: (busy && _submitted) || query.isEmpty
                              ? null
                              : search,
                          icon: const Icon(Icons.search),
                          tooltip: 'Suchen',
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              // Keep the first local match stationary when the lookup starts.
              SizedBox(
                height: 4,
                child: busy
                    ? const LinearProgressIndicator(
                        semanticsLabel: 'Suche läuft',
                      )
                    : null,
              ),
              if (notice != null)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(4, 16, 4, 0),
                    child: Text(notice!, style: TextStyle(color: context.gold)),
                  ),
                ),
              if (widget.onUseLocation != null && query.isEmpty)
                ListTile(
                  leading: Icon(Icons.my_location, color: context.accent),
                  title: const Text('Aktueller Standort'),
                  onTap: () {
                    widget.onUseLocation!();
                    Navigator.pop(context);
                  },
                ),
              if (!assigning && query.isEmpty && !widget.drive.demo) ...[
                if (widget.onUseLocation == null &&
                    widget.drive.resumeGoal != null)
                  ListTile(
                    leading: Icon(Icons.route_outlined, color: context.accent),
                    title: Text(
                      widget.drive.places.displayName(widget.drive.resumeGoal!),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: const Text('Route fortsetzen'),
                    onTap: () {
                      final goal = widget.drive.resumeGoal;
                      if (goal != null) choose(goal);
                    },
                    trailing: IconButton(
                      tooltip: 'Route verwerfen',
                      icon: const Icon(Icons.close),
                      onPressed: widget.drive.dismissResume,
                    ),
                  ),
                if (widget.onUseLocation == null)
                  ListTile(
                    leading: Icon(Icons.layers_outlined, color: context.accent),
                    title: const Text('Parkdeck und Rückweg'),
                    onTap: () async {
                      field.unfocus();
                      setState(_cancelQueries);
                      await Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ParkingDeckPage(widget.drive),
                        ),
                      );
                    },
                  ),
                if (widget.drive.places.lastParking case final park?)
                  ListTile(
                    leading: Icon(
                      Icons.local_parking_rounded,
                      color: context.accent,
                    ),
                    title: Text(park.name),
                    subtitle: Text(
                      park.offlineDetail(
                        widget.drive.located ? widget.drive.here : null,
                      ),
                    ),
                    onTap: () => choose(park),
                    trailing: IconButton(
                      tooltip: 'Parkplatz löschen',
                      icon: const Icon(Icons.close),
                      onPressed: () => widget.drive.places.parkAt(null),
                    ),
                  ),
              ],
              if (!assigning &&
                  query.isEmpty &&
                  !widget.drive.demo &&
                  widget.onUseLocation == null &&
                  widget.drive.route == null)
                ListTile(
                  leading: Icon(
                    Icons.local_gas_station_outlined,
                    color: context.accent,
                  ),
                  title: const Text('Tankstellen'),
                  onTap: _fuel,
                ),
              ..._placeSuggestions(
                context,
                widget.drive,
                query: query,
                results: results,
                choose: choose,
                manage: manage,
                pick: _pickMapPoint,
                assigning: assigning,
              ),
              if (query.isNotEmpty)
                TextButton(
                  onPressed: () => openLink(copyrightUrl),
                  child: const Text(credits),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> toggleCameras(BuildContext context, Drive d, bool value) async {
  if (!value) {
    d.setWarnings(false);
    return;
  }
  if (!d.canConfigureCameras) {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Blitzer bitte nur im Stand einrichten.')),
    );
    return;
  }
  final mode = await showDialog<CameraMode>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Blitzer einblenden?'),
      scrollable: true,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Wer in Deutschland fährt, darf Blitzerwarnungen nicht nutzen (§ 23 Abs. 1c StVO). Vor der Fahrt ausschalten.',
          ),
          const _Link(
            '§ 23 StVO',
            'https://www.gesetze-im-internet.de/stvo_2013/__23.html',
          ),
          if (d.supportsDirect) ...[
            const Text(
              'Für Warnungen von Blitzer.de erhält der Dienst GPS-Position, Tempo, Fahrtrichtung, App-Version und Installationskennung. Nur mit Erlaubnis nutzen.',
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, CameraMode.direct),
              child: const Text('Blitzer.de direkt'),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            d.supportsDirect
                ? 'Auf der Karte erscheinen feste Standorte aus OpenStreetMap und dem lokalen Bestand von Blitzer.de. Offline nutzt die Warnung OpenStreetMap. Android kann fehlende Straßennamen über die Kameraposition online ermitteln.'
                : 'Feste Standorte aus OpenStreetMap. Android kann fehlende Straßennamen über die Kameraposition online ermitteln.',
            style: TextStyle(color: ctx.muted),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, CameraMode.offline),
            child: const Text('Nur Offline-Karte'),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Abbrechen'),
        ),
      ],
    ),
  );
  if (mode != null && context.mounted && d.canConfigureCameras) {
    d.setWarnings(true, mode: mode);
  }
}

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.d, {super.key});
  final Drive d;

  Future<void> _selectCap(BuildContext context) async {
    var selected = d.cap;
    final cap = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Obergrenze der Temposchätzung',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const Text(
                'Ein niedrigeres Kartenlimit begrenzt die Schätzung zusätzlich. Beachte die Beschilderung. Nie für Grün beschleunigen.',
              ),
              const SizedBox(height: 12),
              StatefulBuilder(
                builder: (context, update) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        IconButton.outlined(
                          tooltip: '1 km/h weniger',
                          icon: const Icon(Icons.remove),
                          onPressed: selected <= Drive.minCap
                              ? null
                              : () => update(() => selected--),
                        ),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$selected km/h',
                              style: Theme.of(ctx).textTheme.headlineMedium,
                            ),
                          ),
                        ),
                        IconButton.outlined(
                          tooltip: '1 km/h mehr',
                          icon: const Icon(Icons.add),
                          onPressed: selected >= Drive.maxCap
                              ? null
                              : () => update(() => selected++),
                        ),
                      ],
                    ),
                    Slider(
                      min: Drive.minCap.toDouble(),
                      max: Drive.maxCap.toDouble(),
                      divisions: Drive.maxCap - Drive.minCap,
                      value: selected.toDouble(),
                      semanticFormatterCallback: (v) => '${v.round()} km/h',
                      onChanged: (v) => update(() => selected = v.round()),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.pop(ctx, selected),
                      child: const Text('Übernehmen'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  for (var n = Drive.minCap; n <= Drive.maxCap; n += 10)
                    ActionChip(
                      label: Text('$n km/h'),
                      onPressed: () => Navigator.pop(ctx, n),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (context.mounted && cap != null) d.setCap(cap);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Fahrt & Daten'),
      actions: [
        IconButton(
          tooltip: 'Dokumentation',
          icon: const Icon(Icons.menu_book_rounded),
          onPressed: () => Navigator.push<void>(
            context,
            MaterialPageRoute(builder: (_) => const Handbook()),
          ),
        ),
      ],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: Listenable.merge([d, d.reports, d.reports.learning]),
        builder: (ctx, _) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            GroupPanel(
              children: [
                _SettingsLink(
                  Icons.dashboard_outlined,
                  'Android Auto',
                  (_) => TripPage(d),
                  detail: [
                    if (d.projecting) 'PrioCar Navi verbunden',
                    if (d.tripActive)
                      'Fahrtanzeige aktiv'
                    else
                      'Handy-Benachrichtigung & Medienkarte',
                  ].join(' · '),
                ),
                _SettingsLink(
                  Icons.alt_route_rounded,
                  'Routenoptionen',
                  (_) => RouteOptionsPage(d),
                  detail: d.routePreferences.summary,
                ),
                _SettingsLink(
                  Icons.departure_board_outlined,
                  'Verkehr & Routes API',
                  (_) => RoutingSettings(d),
                  detail: d.routing.status,
                ),
                _SettingsLink(
                  Icons.shortcut_rounded,
                  'Kurzbefehle',
                  (_) => _CommuteSettings(d),
                  settings: CommuteLauncher.passiveSetup,
                ),
                _SettingsLink(
                  Icons.directions_car_outlined,
                  'Fahrzeug',
                  (_) => GaragePage(d),
                  detail: d.garage.car
                      ? '${d.garage.vehicle.label} · ${d.garage.paint.label}'
                      : d.garage.vehicle.label,
                ),
                _SettingsLink(
                  Icons.file_download_outlined,
                  'Offlinekarten',
                  (_) => OfflinePage(d),
                ),
              ],
            ),
            const SectionLabel('Ampeln'),
            GroupPanel(
              children: [
                SwitchListTile(
                  title: const Text('Live-Ampeln'),
                  subtitle: d.live && d.approach == null
                      ? Text(d.signalStatus)
                      : null,
                  value: d.live,
                  onChanged: d.setLive,
                ),
                SwitchListTile(
                  title: const Text('Ton bei Grün'),
                  subtitle: Text(
                    d.live
                        ? 'Nur im Stand · Ampel prüfen'
                        : 'Erfordert Live-Ampeln',
                  ),
                  value: d.greenChime,
                  onChanged: d.live || d.greenChime ? d.setGreenChime : null,
                ),
                ListTile(
                  title: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    children: [
                      const Text('Obergrenze der Temposchätzung'),
                      Text(
                        '${d.cap} km/h',
                        style: TextStyle(color: ctx.accent),
                      ),
                    ],
                  ),
                  trailing: const Icon(Icons.expand_more_rounded),
                  onTap: () => _selectCap(ctx),
                ),
                if (d.catalog case final catalog?)
                  _SettingsLink(
                    null,
                    'Abdeckung prüfen',
                    (_) => CoveragePage(catalog),
                  ),
              ],
            ),
            const _SettingsNote(
              'Keine Schilderkennung. Nie für Grün beschleunigen.',
            ),
            const SectionLabel('Kameras'),
            GroupPanel(
              children: [
                SwitchListTile(
                  title: const Text('Blitzer auf der Karte'),
                  subtitle: Text(
                    d.warnings
                        ? d.sourceStatus
                        : 'In Deutschland vor der Fahrt ausschalten',
                  ),
                  value: d.warnings,
                  onChanged: (v) => toggleCameras(ctx, d, v),
                ),
                if (d.warnings) ...[
                  if (d.supportsDirect)
                    ListTile(
                      leading: Icon(Icons.sync_alt, color: ctx.accent),
                      title: const Text('Datenquelle wechseln'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => toggleCameras(ctx, d, true),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Text(switch (d.cameraMode) {
                      CameraMode.direct =>
                        'Blitzer.de · Mobil alle 5 Minuten · Feste Standorte wöchentlich',
                      CameraMode.offline =>
                        'Warnungen aus OpenStreetMap, auch aus der Gegenrichtung.',
                    }, style: TextStyle(color: ctx.muted)),
                  ),
                ],
              ],
            ),
            if (d.warnings)
              _SettingsNote(
                'In Deutschland vor der Fahrt ausschalten.',
                color: ctx.gold,
              ),
            const SectionLabel('Grafik & GPS'),
            GroupPanel(
              children: [
                SwitchListTile(
                  title: const Text('Leistungsmodus'),
                  subtitle: Text(
                    d.performanceMode
                        ? 'Höhere Bildrate und häufigere GPS-Abfragen'
                        : 'Weniger Grafiklast und seltenere GPS-Abfragen',
                  ),
                  value: d.performanceMode,
                  onChanged: d.setPerformanceMode,
                ),
                SwitchListTile(
                  title: const Text('3D-Gebäude'),
                  subtitle: const Text('Gebäude in voller Kartenhöhe'),
                  value: d.buildings3d,
                  onChanged: d.setBuildings3d,
                ),
                ListTile(
                  title: const Text('Hamburg in 3D'),
                  subtitle: const Text(
                    liteEdition
                        ? 'PrioCar Lite · 520 Tourstopps mit 3D-Modellen'
                        : 'PrioCar Full · 520 Tourstopps und 250.000 weitere Gebäude',
                  ),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.of(ctx).push<void>(
                    MaterialPageRoute(
                      builder: (_) =>
                          LandmarkTour(performanceMode: d.performanceMode),
                    ),
                  ),
                ),
                ListTile(
                  title: const Text('Kartenansicht'),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: 10),
                      SegmentedButton<BaseMap>(
                        showSelectedIcon: false,
                        style: SegmentedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                        ),
                        segments: [
                          for (final (mode, icon, name) in const [
                            (BaseMap.standard, Icons.map_outlined, 'Standard'),
                            (
                              BaseMap.satellite,
                              Icons.satellite_alt,
                              'Satellit',
                            ),
                            (BaseMap.terrain, Icons.terrain, 'Gelände'),
                          ])
                            ButtonSegment(
                              value: mode,
                              label: Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 9,
                                ),
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(icon, size: 20),
                                    const SizedBox(height: 3),
                                    FittedBox(child: Text(name)),
                                  ],
                                ),
                              ),
                            ),
                        ],
                        selected: {d.baseMap},
                        onSelectionChanged: (v) => d.setBaseMap(v.single),
                      ),
                      if (d.baseMap != BaseMap.standard) ...[
                        const SizedBox(height: 6),
                        Text(
                          d.offlineMode
                              ? 'Offline bleibt die Straßenkarte sichtbar'
                              : d.terrain
                              ? 'Online · Höhenlinien und 3D-Relief'
                              : 'Online · Luftbilder mit Straßen und Namen',
                        ),
                      ],
                    ],
                  ),
                ),
                SwitchListTile(
                  title: const Text('Verkehrslage'),
                  subtitle: Text(d.trafficDetail),
                  value: d.traffic,
                  onChanged: d.setTraffic,
                ),
                _SettingsLink(
                  null,
                  'Verkehrsdaten',
                  (_) => TrafficSettingsPage(d),
                  detail: d.tomTom
                      ? 'TomTom Traffic'
                      : 'Offene Daten · TomTom einrichten',
                ),
                SwitchListTile(
                  title: const Text('Tempolimits'),
                  subtitle: const Text(
                    'Online · Gerundete Kartenpunkte an Valhalla. Schilder haben Vorrang.',
                  ),
                  value: d.onlineLimits,
                  onChanged: d.setOnlineLimits,
                ),
              ],
            ),
            const _SettingsNote(
              '3D bleibt in beiden Modi verfügbar. Routen und Ampelprognosen werden gleich berechnet.',
            ),
            const SectionLabel('Auswertung'),
            GroupPanel(
              children: [
                _SettingsLink(
                  Icons.insights_rounded,
                  'Fahrtrückblick',
                  (_) => ReportsPage(d.reports),
                  value: d.reports.loaded
                      ? (d.reports.comparisons
                            ? 'Speichern an'
                            : 'Speichern aus')
                      : null,
                ),
                _SettingsLink(
                  Icons.timeline_rounded,
                  'Lernen auf diesem Gerät',
                  (_) => LearningPage(d.reports, catalog: d.catalog),
                  value: d.reports.learning.enabled ? 'Ein' : 'Aus',
                ),
              ],
            ),
            const SectionLabel('Hilfe & Datenschutz'),
            GroupPanel(
              children: [
                ListTile(
                  leading: Icon(
                    d.demo ? Icons.my_location : Icons.explore_outlined,
                    color: ctx.accent,
                  ),
                  title: Text(
                    d.demo ? 'Beispiel beenden' : 'Hamburg ausprobieren',
                  ),
                  subtitle: Text(
                    d.demo
                        ? 'Zurück zum GPS-Standort'
                        : '30 km/h simuliert · Beendet Route und Fahrtanzeige',
                  ),
                  onTap: () {
                    if (d.demo) {
                      d.startGps();
                    } else {
                      d.example();
                    }
                    Navigator.pop(ctx);
                  },
                ),
                _SettingsLink(
                  Icons.menu_book_outlined,
                  'Dokumentation',
                  (_) => const Handbook(),
                ),
                _SettingsLink(
                  Icons.info_outline,
                  'Karte & Navigation',
                  (_) => const _DrivingGuide(),
                ),
                _SettingsLink(
                  Icons.privacy_tip_outlined,
                  'Standort & Dienste',
                  (_) => const _DataSources(),
                  detail: 'Datenquellen & Lizenzen',
                ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

class _SettingsLink extends StatelessWidget {
  const _SettingsLink(
    this.icon,
    this.title,
    this.builder, {
    this.settings,
    this.detail,
    this.value,
  });
  final IconData? icon;
  final String title;
  final String? detail, value;
  final WidgetBuilder builder;
  final RouteSettings? settings;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: icon == null ? null : Icon(icon, color: context.accent),
    title: value == null
        ? Text(title)
        : Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 8,
            children: [
              Text(title),
              Text(value!, style: TextStyle(color: context.accent)),
            ],
          ),
    subtitle: detail == null ? null : Text(detail!),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => Navigator.push(
      context,
      MaterialPageRoute<void>(settings: settings, builder: builder),
    ),
  );
}

class _SettingsNote extends StatelessWidget {
  const _SettingsNote(this.text, {this.color});
  final String text;
  final Color? color;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
    child: Text(text, style: TextStyle(color: color ?? context.muted)),
  );
}

class _DrivingGuide extends StatelessWidget {
  const _DrivingGuide();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Karte & Navigation')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: const [
          SectionLabel('Karte bedienen'),
          Text(
            'Verschiebe oder drehe die Karte zum Erkunden. Das Fadenkreuz folgt wieder deinem Standort. Tippe auf die Kompassnadel, um Norden nach oben zu drehen.',
          ),
          SizedBox(height: 12),
          Text(
            'Neige die Karte mit zwei Fingern. Über das Ebenensymbol wechselst du auch während der Fahrt zwischen Standard, Satellit und Gelände und schaltest 3D-Gebäude ein oder aus.',
          ),
          SectionLabel('Route planen'),
          Text(
            'Wähle einen Start und bis zu neun Ziele. Vergleiche die Linien auf der Karte. Während der Navigation findest du „Routen vergleichen“ und deine Stopps unter „Routenoptionen“.',
          ),
          SizedBox(height: 12),
          Text(
            'Mit „Abfahrt prüfen“ vergleichst du jetzt und zwei spätere Abfahrten. Wähle für einen Termin „Ankunft festlegen“ und trage Parken, Fußweg und Puffer ein. Unter „Route planen → Abfahrt planen“ kannst du Aufenthalte festlegen, Stopps fixieren und die Reihenfolge prüfen.',
          ),
          SizedBox(height: 12),
          Text(
            'Öffne in der Vorschau „Verkehr, Abfahrt & Kosten“ für Fahrzeit, Zeitquelle und Kosten. Passe die Beispielwerte für Verbrauch und Preis unter „Fahrt & Daten → Verkehr & Routes API“ an. Dort stellst du auch ein, ab welcher Ersparnis PrioCar einen Umweg anbietet.',
          ),
          SizedBox(height: 12),
          Text(
            'Die beiden Routentasten zeigen die gesamte Route oder die Reststrecke. Der Pfeil bringt dich zur Fahransicht zurück.',
          ),
          SectionLabel('Ampelhinweise verstehen'),
          Text(
            'Bis 250 m vor einer eindeutigen Zufahrt zeigt PrioCar das letzte Signal. Es kann verzögert sein. Gold steht für unsichere Schätzungen, Grau für ein Vergleichstempo. Ø inkl. Halt zählt die Wartezeit mit.',
          ),
          SizedBox(height: 12),
          Text(
            'Stau und spontane Umschaltungen ändern die Prognose. Ampel, Verkehr und Tempolimits haben Vorrang. Nie für Grün beschleunigen.',
          ),
          SectionLabel('In Google Maps starten'),
          Text(
            'Die Maps-App berechnet die Route ohne eigenen API-Schlüssel. Für Hinweise im Hintergrund öffne den Pfeil neben „In Google Maps starten“ und wähle „Fahrtanzeige vor Maps starten“.',
          ),
        ],
      ),
    ),
  );
}

class _DataSources extends StatelessWidget {
  const _DataSources();

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Standort & Dienste')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          const SectionLabel('Auf diesem Gerät'),
          const Text(
            'Mit PrioCar Navi oder aktiver Fahrtanzeige läuft GPS auch bei gesperrtem Handy. PrioCar speichert keine GPS-Spuren. Unter „Ziel suchen → Verlauf“ kannst du den Zielverlauf pausieren und löschen.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Fahrtrückblick und lokales Lernen sind anfangs aktiviert. Die Daten bleiben auf diesem Gerät, bis du sie löschst. Aus ihnen lassen sich Wege ableiten. Unter „Auswertung“ kannst du beide Speicherungen getrennt ausschalten.',
          ),
          const SectionLabel('Online-Dienste'),
          const Text(
            'MapLibre lädt über OpenFreeMap die sichtbare Karte mit Daten aus OpenStreetMap.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Für Online-Vorschläge gehen ab 2 Zeichen nach einer Tipppause Suchtext und ggf. dein ungefährer Standort an Photon. Koordinaten und Maps-Links verarbeitet PrioCar erst mit „Suchen“. Maps-Kurzlinks öffnet Google. Online erhält je nach Routenoption OSRM oder Valhalla bei FOSSGIS Start, Stopps und Ziel. Für Tempolimits gehen gerundete Punkte (0,001°) der Umgebung und ggf. der vorausliegenden Strecke an Valhalla. Für Gelände gehen Kartenausschnitte an Mapzen (AWS), für die Verkehrslage an die Stadt Hamburg. Für Köln, Barcelona, Bordeaux und Nantes wird die stadtweite Übersicht ohne Koordinaten abgerufen. Bei Auswahl von TomTom erhält TomTom den Kartenausschnitt. Für Satellitenbilder gehen Kartenausschnitte an EOX und in Hamburg an den LGV. Offline berechnet BRouter die Route auf dem Gerät. Hamburg erhält bei aktiven Live-Ampeln die ID der angefragten Ampel.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Ziele aus Google Maps kannst du über „Teilen“ übernehmen. Google löst Maps-Kurzlinks auf und erhält bei der Übergabe an die Maps-App die Zielkoordinaten.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Auf Wunsch erhält Photon einen gerundeten Strecken- oder Zielpunkt für Tankstellen, Ladepunkte oder Parkplätze. Beim Zeitvergleich können die Koordinaten mehrerer Kandidaten an die Routendienste gehen.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Bei „Hier suchen“ mit eingerichtetem Tankerkönig-Schlüssel gehen Kartenmitte, Radius und Schlüssel an Tankerkönig. Android speichert den Schlüssel verschlüsselt auf dem Gerät. Über das Schlüsselsymbol der Tankstellenkarte kannst du ihn ersetzen oder löschen. „Ohne Preise · Photon“ sendet nur die gerundete Kartenmitte an Photon.',
          ),
          const _Link('Tankerkönig · MTS-K', fuelProvider),
          const _Link('Stations- und Preisdaten · CC BY 4.0', fuelLicence),
          const SectionLabel('Verkehr auf der Route'),
          const Text(
            '„Offene Verkehrsdaten“ ist anfangs aktiv. Auch bei ausgeblendeter Verkehrsebene kann PrioCar die städtischen Meldungen für passende Streckenabschnitte nutzen. Hamburg erhält einen gerundeten Ausschnitt. Bei den übrigen vier Städten fragt die App die Übersicht ohne Ziel und Standort ab.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Mit „Verkehr & Routes API → Routes API einrichten“ kannst du automatische, eventuell kostenpflichtige Google-Anfragen erlauben, auch über Android Auto. Dabei erhält Google den genauen Start oder Standort, Ziele, Zwischenpunkte und je nach Funktion Fahrtrichtung, Abfahrtszeit, Routenoptionen, Antrieb und Mautpassart.',
          ),
          const SizedBox(height: 12),
          const Text(
            'Android speichert den Schlüssel verschlüsselt auf dem Gerät. Unter „Verkehr & Routes API“ siehst du die gezählten Anfragen und kannst den Schlüssel löschen. Der frühere Schlüssel für Einzelabrufe bei Abfahrt erlaubt keine automatischen Anfragen.',
          ),
          const _Link(
            'Google Maps Routes API · Abrechnung und Kontingente',
            'https://developers.google.com/maps/documentation/routes/usage-and-billing',
          ),
          TextButton(
            onPressed: () =>
                showLicensePage(context: context, applicationName: 'PrioCar'),
            child: const Text('Softwarelizenzen'),
          ),
          const SectionLabel('Datenquellen'),
          const _Link(
            'Google Maps · Nutzungsbedingungen',
            'https://maps.google.com/help/terms_maps/',
          ),
          const _Link(
            'Google · Datenschutz',
            'https://policies.google.com/privacy',
          ),
          const _Link(
            'Tunnel und Brücken in Hamburg · © OpenStreetMap-Mitwirkende · ODbL 1.0',
            'https://www.openstreetmap.org/copyright',
          ),
          const _Link('OpenFreeMap', 'https://openfreemap.org/'),
          const _Link('© OpenMapTiles', 'https://openmaptiles.org/'),
          const _Link(
            'MapLibre Native · Lizenz',
            'https://github.com/maplibre/maplibre-native/blob/main/LICENSE.md',
          ),
          const _Link(
            'Hamburg in 3D · LoD3.0-HH · Freie und Hansestadt Hamburg, Landesbetrieb Geoinformation und Vermessung · Geometrien und Farben bearbeitet',
            'https://suche.transparenz.hamburg.de/dataset/3d-gebaeudemodell-lod3-0-hh-hamburg17',
          ),
          const _Link(
            'Stadtteile und Bezirke · ALKIS-Verwaltungsgrenzen · Freie und Hansestadt Hamburg, Landesbetrieb Geoinformation und Vermessung',
            'https://suche.transparenz.hamburg.de/dataset/alkis-verwaltungsgrenzen-hamburg31',
          ),
          const _Link(
            'Auswahl der Bauwerke · Denkmalliste · Freie und Hansestadt Hamburg, Kulturbehörde, Denkmalschutzamt, 2013',
            'https://suche.transparenz.hamburg.de/dataset/denkmalliste-hamburg17',
          ),
          const _Link(
            'Datenlizenz Deutschland · Namensnennung 2.0',
            'https://www.govdata.de/dl-de/by-2-0',
          ),
          const _Link(credits, copyrightUrl),
          const _Link('Fehler in der Karte melden', fixUrl),
          const _Link(
            'Routing mit OSRM und Valhalla · FOSSGIS',
            'https://routing.openstreetmap.de/about.html',
          ),
          const _Link(
            'Offline-Routing · BRouter · MIT-Lizenz',
            'https://github.com/abrensch/brouter/blob/ddceb13809a78ed8e0305f6ccf7b9dfa9bef2b68/LICENSE',
          ),
          const _Link(
            'Ortssuche mit Photon · komoot',
            'https://photon.komoot.io/',
          ),
          const _Link(
            'Kamerapunkte · hvdwolf / SpeedAlert Databases',
            'https://github.com/hvdwolf/SpeedAlert_Databases',
          ),
          const _Link(
            'CC BY 4.0 · Koordinaten gerundet und zusammengeführt',
            'https://creativecommons.org/licenses/by/4.0/',
          ),
          const _Link(
            'Straßennamen und Gebäudeauswahl · Geofabrik Hamburg · ODbL',
            'https://download.geofabrik.de/europe/germany/hamburg.html',
          ),
          const Text(
            'Freie und Hansestadt Hamburg, zuständige Behörde – Landesbetrieb Straßen, Brücken und Gewässer. Kfz-Fahrbeziehungen gefiltert, vereinfacht und mit Kreuzungsnamen verknüpft.',
          ),
          const _Link(
            'Traffic Lights Data Hamburg',
            'https://suche.transparenz.hamburg.de/dataset/traffic-lights-data-hamburg6',
          ),
          const _Link(
            'Lichtsignalanlagen Hamburg',
            'https://suche.transparenz.hamburg.de/dataset/lichtsignalanlagen-hamburg46',
          ),
          const _Link(
            'Datenlizenz Deutschland – Namensnennung 2.0',
            'https://www.govdata.de/dl-de/by-2-0',
          ),
        ],
      ),
    ),
  );
}

class _Link extends StatelessWidget {
  const _Link(this.label, this.link);
  final String label, link;
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    widthFactor: 1,
    child: TextButton(onPressed: () => openLink(link), child: Text(label)),
  );
}
