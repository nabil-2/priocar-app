import 'dart:async';

import 'package:flutter/material.dart';

import 'city_visit.dart';
import 'facility_catalog.dart';
import 'municipal_data.dart' show reportStamp;

export 'facility_catalog.dart' show FacilityKind;

/// Local browsing deliberately does not require CityVisit.available (online).
bool _allowed(CityVisit s) {
  final d = s.drive;
  return d.visible &&
      d.parked &&
      d.kmh == 0 &&
      !d.demo &&
      !s.plan.demo &&
      s.plan.stops.isNotEmpty &&
      s.plan.stops.length == s.draft.visits.length &&
      d.routing.revision == s.revision &&
      d.routePreferences.bits == s.plan.preferences.bits;
}

/// A separate read-only page. Never returns an offer, booking or visit change.
class FacilityBrowser extends StatelessWidget {
  const FacilityBrowser(
    this.session, {
    super.key,
    this.kind,
    this.load = FacilityCatalog.load,
  });
  final CityVisit session;
  final FacilityKind? kind;
  final Future<FacilityCatalog> Function() load;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Hamburg offline')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: session.drive,
        child: _Places(this, key: ObjectKey(session)),
        builder: (context, child) => _allowed(session)
            ? child!
            : const Center(
                child: Padding(
                  padding: EdgeInsets.all(16),
                  child: Text(
                    'Nur im Stand verfügbar. Bitte anhalten und die Fahrtplanung prüfen.',
                  ),
                ),
              ),
      ),
    ),
  );
}

/// Optional entry points beside the live searches, including during outages.
class FacilityLink extends StatelessWidget {
  const FacilityLink(this.session, this.kind, {super.key});
  final CityVisit session;
  final FacilityKind kind;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session.drive,
    builder: (context, _) => TextButton.icon(
      icon: const Icon(Icons.offline_pin_outlined),
      onPressed: !_allowed(session)
          ? null
          : () {
              if (!_allowed(session)) return;
              Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => FacilityBrowser(session, kind: kind),
                ),
              );
            },
      label: Text('${kind.label} offline ansehen'),
    ),
  );
}

class _Places extends StatefulWidget {
  const _Places(this.browser, {super.key});
  final FacilityBrowser browser;
  @override
  State<_Places> createState() => _PlacesState();
}

class _PlacesState extends State<_Places> {
  CityVisit get session => widget.browser.session;
  late final data = Future.sync(widget.browser.load);
  late int visit = session.plan.stops.length - 1;
  late FacilityKind? kind = widget.browser.kind;
  final search = TextEditingController();
  bool expanded = false;
  late final Timer clock;

  @override
  void initState() {
    super.initState();
    clock = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    clock.cancel();
    search.dispose();
    super.dispose();
  }

  String age(DateTime stamp) {
    final elapsed = DateTime.now().difference(stamp);
    if (elapsed.isNegative) return 'Gerätezeit prüfen';
    if (elapsed.inDays > 0) return '${elapsed.inDays} Tg. alt';
    if (elapsed.inHours > 0) return '${elapsed.inHours} Std. alt';
    return '${elapsed.inMinutes} Min. alt';
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: data,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(child: Text('Ortsverzeichnis nicht lesbar.'));
      }
      final catalog = snapshot.data;
      if (catalog == null) {
        return const Center(child: CircularProgressIndicator());
      }
      final hits = catalog.nearby(
        session.door(visit),
        radius: expanded ? 35000 : 2000,
        kind: kind,
        query: search.text,
      );
      final stops = session.plan.stops;
      final stand = age(catalog.stamp);
      return ListView.builder(
        padding: const EdgeInsets.all(16),
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        itemCount: hits.length + 1,
        itemBuilder: (context, index) {
          if (index > 0) return _entry(hits[index - 1], stand);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${catalog.bundled ? "App-Ausgabe" : "Lokales Update"} · Abruf ${reportStamp(catalog.stamp)} · $stand',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const Text(
                'Keine Live-Belegung oder Ausleihe. Zufahrt, Öffnungszeiten und Tarife vor Ort prüfen.',
              ),
              const SizedBox(height: 8),
              if (stops.length == 1)
                Text(
                  'Ziel · ${stops.last.name}',
                  style: Theme.of(context).textTheme.titleMedium,
                )
              else ...[
                const Text('Umgebung des Besuchs'),
                Wrap(
                  spacing: 6,
                  children: [
                    for (final (i, stop) in stops.indexed)
                      ChoiceChip(
                        label: Text(
                          '${i + 1} · ${stop.name}',
                          overflow: TextOverflow.ellipsis,
                        ),
                        selected: visit == i,
                        onSelected: (_) => setState(() => visit = i),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              TextField(
                controller: search,
                maxLength: 96,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  counterText: '',
                  prefixIcon: Icon(Icons.search),
                  labelText: 'Name, Straße oder Nummer',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                children: [
                  for (final k in <FacilityKind?>[null, ...FacilityKind.values])
                    ChoiceChip(
                      label: Text(k?.label ?? 'Alle'),
                      selected: kind == k,
                      onSelected: (_) => setState(() => kind = k),
                    ),
                ],
              ),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('${hits.length} Orte bis ${expanded ? 35 : 2} km'),
                  TextButton(
                    onPressed: () => setState(() => expanded = !expanded),
                    child: Text(
                      expanded ? 'Auf 2 km begrenzen' : 'Auf 35 km erweitern',
                    ),
                  ),
                ],
              ),
              Text(
                'Freie und Hansestadt Hamburg · Behörde für Verkehr und Mobilitätswende (BVM), Landesbetrieb Verkehr · dl-de/by-2-0 · gekürzt',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (hits.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'Kein Treffer. Suchbegriff, Besuch oder Umkreis ändern.',
                  ),
                ),
            ],
          );
        },
      );
    },
  );

  Widget _entry(FacilityHit hit, String stand) {
    final p = hit.site;
    final distance = hit.meters < 1000
        ? '${hit.meters.round()} m'
        : '${(hit.meters / 1000).toStringAsFixed(1).replaceFirst(".", ",")} km';
    final icon = switch (p.kind) {
      FacilityKind.garage => Icons.local_parking,
      FacilityKind.parkRide => Icons.train_outlined,
      FacilityKind.meter => Icons.local_atm,
      FacilityKind.bike => Icons.pedal_bike,
    };
    return ExpansionTile(
      key: ValueKey(p),
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      leading: Icon(icon),
      title: Text(p.name),
      subtitle: Text('${p.kind.label} · $distance Luftlinie'),
      children: [
        if (p.address.isNotEmpty) Text(p.address),
        Text(
          'Standort · ${p.point.latitude.toStringAsFixed(6)}, ${p.point.longitude.toStringAsFixed(6)}',
        ),
        if (p.notes.isNotEmpty) Text(p.notes),
        if (p.kind != FacilityKind.bike) ...[
          if (p.kind != FacilityKind.meter &&
              !p.notes.contains('Einfahrtshöhe'))
            const Text('Einfahrtshöhe unbekannt.'),
          Text(
            p.tariff.isEmpty
                ? 'Tarif unbekannt.'
                : 'Tarifhinweis · Abruf $stand\n${p.tariff}',
          ),
          const Text('Beschilderung beachten. Kein bestätigter Preis.'),
        ] else
          const Text('Verfügbarkeit und Rückgabe bei StadtRAD prüfen.'),
      ],
    );
  }
}
