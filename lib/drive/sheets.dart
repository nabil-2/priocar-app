import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import '../maps_share/resolve.dart';
import 'drive.dart';
import 'camera_feed.dart';
import 'coverage.dart';
import 'google_messages.dart';
import 'map.dart' show RoadMap;
import 'places.dart';
import 'reports_page.dart';
import 'routes_comparison.dart';
import 'trip_page.dart';
import 'route.dart';

part 'google_settings.dart';
part 'places_ui.dart';
part 'places_commute.dart';
part 'places_entrance.dart';

const mint = Color(0xff70f5ca);
const ink = Color(0xff0e1e26);
const surface = Color(0xff1a303a);
const muted = Color(0xffb0c6ce);
const gold = Color(0xffffc979);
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
  const SearchPage(this.drive, {super.key, this.query = ''})
    : _assignment = null;
  const SearchPage._assign(this.drive, this._assignment) : query = '';
  @override
  State<SearchPage> createState() => _SearchState();
}

class _SearchState extends State<SearchPage> {
  late final text = TextEditingController(text: widget.query);
  List<Place> results = [];
  bool busy = false;
  String? notice;
  int revision = 0;

  void changed(String _) {
    revision++;
    setState(() {
      busy = false;
      results = [];
      notice = null;
    });
  }

  Future<void> choose(Place place) async {
    final tag = widget._assignment;
    if (tag == null) {
      Navigator.pop(context, place);
      return;
    }
    if (busy) changed(text.text);
    if (await _editPlace(context, widget.drive, place, tag: tag) &&
        mounted &&
        ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context);
    }
  }

  Future<void> manage() async {
    FocusScope.of(context).unfocus();
    if (busy) changed(text.text);
    final selected = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => _PlacesPage(widget.drive)),
    );
    if (mounted &&
        selected != null &&
        ModalRoute.isCurrentOf(context) == true) {
      await choose(selected);
    }
  }

  Future<void> search() async {
    final query = text.text.trim();
    if (busy || query.isEmpty) return;
    final ticket = ++revision;
    bool current() =>
        mounted &&
        ticket == revision &&
        ModalRoute.isCurrentOf(context) == true;
    FocusScope.of(context).unfocus();
    setState(() {
      busy = true;
      results = [];
      notice = null;
    });
    try {
      var address = query;
      if (isMapInput(query)) {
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
      final found = await widget.drive.services.search(
        address,
        widget.drive.located ? widget.drive.here : null,
      );
      if (!current()) return;
      results = found;
      if (results.isEmpty) notice = 'Keine Treffer. Ort oder Straße ergänzen.';
    } on FormatException {
      if (current()) {
        notice = 'Kein eindeutiges Ziel im Link. Ort direkt in Maps teilen.';
      }
    } on RouteException catch (e) {
      if (current()) notice = e.message;
    } catch (_) {
      if (current()) notice = 'Suche nicht verfügbar';
    } finally {
      if (mounted && ticket == revision) {
        setState(() {
          busy = false;
        });
      }
    }
  }

  @override
  void dispose() {
    text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        widget._assignment == null
            ? 'Ziel wählen'
            : '${_tagName(widget._assignment!)} festlegen',
      ),
      actions: [
        if (widget._assignment == null)
          IconButton(
            tooltip: 'Orte verwalten',
            icon: const Icon(Icons.bookmarks_outlined),
            onPressed: manage,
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
              autofocus: widget.query.isNotEmpty,
              textInputAction: TextInputAction.search,
              autocorrect: false,
              enableSuggestions: false,
              enableIMEPersonalizedLearning: false,
              onChanged: changed,
              onSubmitted: (_) => search(),
              decoration: InputDecoration(
                labelText: 'Adresse oder Google-Maps-Link',
                filled: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                ),
                suffixIcon: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (text.text.isNotEmpty)
                      IconButton(
                        onPressed: () {
                          text.clear();
                          changed('');
                        },
                        icon: const Icon(Icons.close),
                        tooltip: 'Eingabe löschen',
                      ),
                    IconButton(
                      onPressed: busy ? null : search,
                      icon: const Icon(Icons.search),
                      tooltip: 'Suchen',
                    ),
                  ],
                ),
              ),
            ),
            if (busy) const LinearProgressIndicator(),
            if (notice != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: Text(notice!, style: const TextStyle(color: gold)),
              ),
            ..._placeSuggestions(
              widget.drive,
              query: text.text.trim(),
              results: results,
              choose: choose,
              manage: manage,
              assigning: widget._assignment != null,
            ),
            if (results.isEmpty && !busy) ...[
              const SizedBox(height: 24),
              const Text(
                'Aus Google Maps übernehmen',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 6),
              const Text(
                'In Google Maps den Ort öffnen und „Teilen“ → „PrioCar“ wählen. Alternativ einen Punkt auf der PrioCar-Karte gedrückt halten.',
              ),
            ],
            const SizedBox(height: 20),
            const Text(
              'Beim Tippen sucht PrioCar nur auf diesem Gerät. Erst „Suchen“ sendet die Adresse und ggf. die ungefähre Umgebung an Photon. Maps-Kurzlinks werden über Google aufgelöst.',
              style: TextStyle(color: muted),
            ),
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

class SettingsPage extends StatelessWidget {
  const SettingsPage(this.d, {super.key});
  final Drive d;

  Future<void> toggle(BuildContext context, bool value) async {
    if (!value) {
      d.setWarnings(false);
      return;
    }
    final mode = await showDialog<CameraMode>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Blitzer einblenden?'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'In Deutschland dürfen Fahrzeugführende Blitzerwarnungen während der Fahrt nicht verwenden (§ 23 Abs. 1c StVO). Vor der Fahrt ausschalten.',
              ),
              if (d.supportsDirect) ...[
                const SizedBox(height: 18),
                const Text(
                  'Blitzer.de direkt',
                  style: TextStyle(color: mint, fontWeight: FontWeight.w700),
                ),
                const Text(
                  'PrioCar zeigt ausschließlich feste und mobile Kameras von Blitzer.de. Der Originaldienst erhält GPS-Position, Tempo, Fahrtrichtung, App-Version und eine Installationskennung. Nur mit Erlaubnis verwenden.',
                ),
                const SizedBox(height: 12),
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, CameraMode.direct),
                  child: const Text('Blitzer.de direkt'),
                ),
              ],
              const SizedBox(height: 12),
              const Text(
                'Die Offline-Karte enthält feste Standorte. Android kann fehlende Straßennamen anhand der Kameraposition online ermitteln.',
                style: TextStyle(color: muted),
              ),
              OutlinedButton(
                onPressed: () => Navigator.pop(ctx, CameraMode.offline),
                child: const Text('Nur Offline-Karte'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, CameraMode.dash),
                child: const Text('Mit Blitzer.de Dash koppeln'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Abbrechen'),
          ),
        ],
      ),
    );
    if (mode != null && context.mounted) d.setWarnings(true, mode: mode);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Fahrt & Daten')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (ctx, _) => ListView(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
          children: [
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Google Maps in PrioCar'),
              leading: const Icon(Icons.navigation_outlined, color: mint),
              subtitle: Text(_googleStatus(d)),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                ctx,
                MaterialPageRoute<void>(builder: (_) => GoogleSettingsPage(d)),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Android Auto'),
              leading: const Icon(Icons.dashboard_rounded, color: mint),
              subtitle: Text(
                [
                  if (d.projecting) 'PrioCar Navi verbunden',
                  if (d.tripActive)
                    'Fahrtanzeige am Handy aktiv'
                  else
                    'Handy-Benachrichtigung, Vollbild, Widget und Medienkarte',
                ].join(' · '),
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                ctx,
                MaterialPageRoute<void>(builder: (_) => TripPage(d)),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Kurzbefehle'),
              subtitle: const Text(
                'Nach Hause und Zur Arbeit auf dem Startbildschirm',
              ),
              leading: const Icon(Icons.shortcut_rounded, color: mint),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                ctx,
                MaterialPageRoute<void>(
                  settings: CommuteLauncher.passiveSetup,
                  builder: (_) => _CommuteSettings(d),
                ),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Fahrtrückblick'),
              leading: const Icon(Icons.insights_rounded, color: mint),
              subtitle: const Text(
                'Prognosen prüfen und Fahrzeiten vergleichen',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                ctx,
                MaterialPageRoute<void>(
                  builder: (_) => ReportsPage(
                    d.reports,
                    parked: () => d.parked,
                    routesComparison: RoutesComparison(d),
                  ),
                ),
              ),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Lernen auf diesem Gerät'),
              leading: const Icon(Icons.timeline_rounded, color: mint),
              subtitle: const Text('Häufig befahrene Kreuzungen auswerten'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                ctx,
                MaterialPageRoute<void>(
                  builder: (_) => LearningPage(d.reports, catalog: d.catalog),
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Live-Ampeln'),
              subtitle: const Text('Bei eindeutiger Zufahrt bis 250 m'),
              value: d.live,
              onChanged: d.setLive,
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Ton bei Grün'),
              subtitle: const Text(
                'Nur im Stand bei einer frisch gemeldeten Umschaltung. Ampel vor Ort prüfen.',
              ),
              value: d.greenChime,
              onChanged: d.live || d.greenChime ? d.setGreenChime : null,
            ),
            if (d.catalog case final catalog?)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Abdeckung prüfen'),
                subtitle: Text('${catalog.area} und Grenzkreuzungen'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  ctx,
                  MaterialPageRoute<void>(
                    builder: (_) => CoveragePage(catalog),
                  ),
                ),
              ),
            const _Heading('Obergrenze der Temposchätzung'),
            Wrap(
              spacing: 5,
              children: [
                for (final n in [20, 30, 40, 50, 60, 70])
                  ChoiceChip(
                    showCheckmark: false,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                    label: Text('$n'),
                    selected: d.cap == n,
                    onSelected: (_) => d.setCap(n),
                  ),
              ],
            ),
            const Text(
              'In km/h, selbst gewählt. Keine Schilderkennung. Ampeln vor Ort, Tempolimits und Verkehr gehen immer vor. Nicht für Grün beschleunigen.',
            ),
            const SizedBox(height: 12),
            const Text(
              'Das letzte gemessene Signal kann verzögert sein. Gold markiert unsichere Schätzungen. Ø inkl. Halt zählt auch Wartezeit mit. Grau zeigt ein Vergleichstempo ohne Grünprognose. Stau und spontane Umschaltungen bleiben unvorhersehbar.',
              style: TextStyle(color: muted),
            ),
            const Divider(height: 28),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Blitzer auf der Karte'),
              subtitle: Text(
                !d.warnings
                    ? 'Aus · In Deutschland nicht während der Fahrt verwenden'
                    : d.sourceStatus,
              ),
              value: d.warnings,
              onChanged: (v) => toggle(context, v),
            ),
            if (d.warnings) ...[
              Text(switch (d.cameraMode) {
                CameraMode.direct =>
                  'Blitzer.de direkt · Der Abruf läuft bei geöffneter App, in PrioCar Navi oder mit aktiver Fahrtanzeige. Mobile Meldungen werden alle 5 Minuten, feste Standorte wöchentlich aktualisiert. Ohne frische mobile Meldungen werden nur die gespeicherten festen Standorte von Blitzer.de angezeigt.',
                CameraMode.offline =>
                  'Feste Standorte aus OpenStreetMap. Einträge können fehlen oder für die Gegenrichtung gelten.',
                CameraMode.dash =>
                  'In Blitzer.de Dash ab Build 138 unter Einstellungen → Allgemein „Aktuellen Blitzer mit PrioCar teilen“ aktivieren. Beide Apps müssen gleich signiert sein.',
              }),
              TextButton.icon(
                onPressed: () => toggle(context, true),
                icon: const Icon(Icons.sync_alt),
                label: const Text('Datenquelle wechseln'),
              ),
            ],
            const _Link(
              '§ 23 StVO',
              'https://www.gesetze-im-internet.de/stvo_2013/__23.html',
            ),
            const Divider(height: 28),
            OutlinedButton.icon(
              onPressed: () {
                if (d.demo) {
                  d.startGps();
                } else {
                  d.example();
                }
                Navigator.pop(ctx);
              },
              icon: const Icon(Icons.explore_outlined),
              label: Text(d.demo ? 'Beispiel beenden' : 'Hamburg ausprobieren'),
            ),
            const Text(
              'Beispiel mit simulierter Position und 30 km/h. Ampeldaten kommen bei Verbindung aus Hamburg. Eine aktive Route wird dabei beendet.',
              style: TextStyle(color: muted),
            ),
            const _Heading('Karte & Navigation'),
            Text(
              d.googleMap
                  ? 'Google Maps · Das Navigation SDK für Android zeigt die Karte und öffnet in PrioCar seine eigene Navigation mit Abbiegehinweisen.'
                  : 'OpenFreeMap · MapLibre lädt Vektordaten zum sichtbaren Kartenausschnitt. Die Kartendaten stammen aus OpenStreetMap.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Bei bekannter Fahrtrichtung neigt sich die Karte und dreht sich mit. Zum Erkunden verschieben, zum Folgen auf das Fadenkreuz tippen. Mit 2D nach Norden ausrichten, mit 3D zur Fahransicht wechseln.',
            ),
            const SizedBox(height: 8),
            const Text(
              '„In Google Maps starten“ öffnet die separate Google-Maps-App ohne eigenen API-Schlüssel. Dort wird die Route neu berechnet. Für die Fahrtanzeige im Hintergrund vor dem Wechsel Android Auto → Fahrtanzeige starten wählen.',
            ),
            const _Heading('Standort & Dienste'),
            const Text(
              'Mit PrioCar Navi oder aktiver Fahrtanzeige läuft GPS auch bei gesperrtem Handy. PrioCar zeichnet keine Fahrt auf. Die Ampelabfrage sendet eine Signal-ID nach Hamburg. Ziele aus Google Maps werden per Teilen übernommen. Suchanfragen mit Umgebung gehen an Photon.',
            ),
            const SizedBox(height: 8),
            const Text(
              'Für die Standardroute und das Hamburg-Beispiel gehen Start und Ziel an OSRM bei FOSSGIS. Bei der integrierten Google-Navigation erhält Google den genauen Standort und das Ziel.',
            ),
            const _Heading('Datenquellen'),
            if (d.googleMap) ...[
              const _Link(
                'Google Maps · Rechtliche Hinweise',
                'https://www.google.com/intl/de_de/help/legalnotices_maps/',
              ),
              const _Link(
                'Google Maps · Nutzungsbedingungen',
                'https://maps.google.com/help/terms_maps/',
              ),
              const _Link(
                'Google · Datenschutz',
                'https://policies.google.com/privacy',
              ),
            ] else ...[
              const _Link('OpenFreeMap', 'https://openfreemap.org/'),
              const _Link('© OpenMapTiles', 'https://openmaptiles.org/'),
              const _Link(
                'MapLibre Native · Lizenz',
                'https://github.com/maplibre/maplibre-native/blob/main/LICENSE.md',
              ),
            ],
            const _Link(credits, copyrightUrl),
            const _Link('Fehler in der Karte melden', fixUrl),
            const _Link(
              'Routing mit OSRM · FOSSGIS',
              'https://routing.openstreetmap.de/about.html',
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
              'Straßennamen · Geofabrik Hamburg · ODbL',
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
            TextButton(
              onPressed: () =>
                  showLicensePage(context: ctx, applicationName: 'PrioCar'),
              child: const Text('Softwarelizenzen'),
            ),
          ],
        ),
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
    child: TextButton(onPressed: () => openLink(link), child: Text(label)),
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.label);
  final String label;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 10),
    child: Text(
      label,
      style: const TextStyle(
        fontWeight: FontWeight.w700,
        color: mint,
        fontSize: 17,
      ),
    ),
  );
}
