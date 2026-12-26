part of 'sheets.dart';

String _tagName(PlaceTag tag) => switch (tag) {
  PlaceTag.home => 'Zuhause',
  PlaceTag.work => 'Arbeit',
  PlaceTag.normal => 'Favorit',
};

IconData _tagIcon(PlaceTag tag) => switch (tag) {
  PlaceTag.home => Icons.home_rounded,
  PlaceTag.work => Icons.work_rounded,
  PlaceTag.normal => Icons.bookmark_rounded,
};

String _coordinates(LatLng p) =>
    '${p.latitude.toStringAsFixed(5)}, ${p.longitude.toStringAsFixed(5)}';

const _writeError = 'Änderung konnte nicht auf dem Gerät gespeichert werden.';
const _readError = 'Orte und Verlauf konnten nicht geladen werden.';

/// Saving never selects the destination or requests a route.
class DestinationBookmark extends StatelessWidget {
  const DestinationBookmark(this.drive, this.place, {super.key});
  final Drive drive;
  final Place place;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive.places,
    builder: (context, _) {
      final saved = drive.places.find(place)?.saved == true;
      return IconButton(
        tooltip: saved ? 'Gespeicherten Ort bearbeiten' : 'Ort speichern',
        onPressed: () => _editPlace(context, drive, place),
        icon: Icon(
          saved ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
        ),
        color: saved ? context.accent : null,
      );
    },
  );
}

Future<bool> _editPlace(
  BuildContext context,
  Drive drive,
  Place place, {
  PlaceTag? tag,
}) async {
  FocusScope.of(context).unfocus();
  final library = drive.places;
  if (!library.loaded) await library.ready;
  if (!context.mounted || ModalRoute.isCurrentOf(context) == false) {
    return false;
  }
  if (!library.loaded) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text(_readError)));
    return false;
  }
  return await showModalBottomSheet<bool>(
        context: context,
        useSafeArea: true,
        isScrollControlled: true,
        builder: (_) => _PlaceEditor(drive, place, library.find(place), tag),
      ) ==
      true;
}

Future<bool> _confirmRemoval(
  BuildContext context,
  String title,
  String detail,
  String action,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(title),
        scrollable: true,
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('Abbrechen'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: Text(action),
          ),
        ],
      ),
    ) ==
    true;

class _PlaceEditor extends StatefulWidget {
  const _PlaceEditor(this.drive, this.place, this.entry, this.tag);
  final Drive drive;
  PlaceLibrary get library => drive.places;
  final Place place;
  final PlaceEntry? entry;
  final PlaceTag? tag;
  @override
  State<_PlaceEditor> createState() => _PlaceEditorState();
}

class _PlaceEditorState extends State<_PlaceEditor> {
  late final name = TextEditingController(text: widget.entry?.label);
  late PlaceTag tag = widget.tag ?? widget.entry?.tag ?? PlaceTag.normal;
  late Entrance? entrance = widget.entry?.entrance;
  bool busy = false, failed = false;

  Future<void> write({bool remove = false}) async {
    if (busy) return;
    if (remove) {
      final confirmed = await _confirmRemoval(
        context,
        'Gespeicherten Ort entfernen?',
        'Der Zielverlauf bleibt erhalten.',
        'Entfernen',
      );
      if (!mounted || !confirmed) return;
    }
    setState(() => busy = true);
    final original = widget.entry?.original ?? widget.place;
    final label = name.text.trim();
    final ok = remove
        ? await widget.library.unsave(original)
        : await widget.library.save(
            original,
            label: label.isEmpty ? null : label,
            tag: tag,
            entrance: entrance,
            clearEntrance: entrance == null,
          );
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    if (ok) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        busy = false;
        failed = true;
      });
    }
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final original = widget.entry?.original ?? widget.place;
    final saved = widget.entry?.saved == true;
    final other = tag == PlaceTag.normal ? null : widget.library.tagged(tag);
    final coordinates = _coordinates(original.point);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      saved ? 'Ort bearbeiten' : 'Ort speichern',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: busy ? null : () => Navigator.pop(context),
                    tooltip: 'Abbrechen',
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(original.originalName ?? original.name),
              if (coordinates != (original.originalName ?? original.name))
                Text(coordinates, style: TextStyle(color: context.muted)),
              const SizedBox(height: 16),
              TextField(
                controller: name,
                maxLength: 100,
                enabled: !busy,
                enableIMEPersonalizedLearning: false,
                autocorrect: false,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.done,
                // Only a simple name edit can be saved from the keyboard.
                // A reassignment can remove an entrance or reset a shortcut.
                onSubmitted:
                    tag == (widget.entry?.tag ?? PlaceTag.normal) &&
                        entrance == widget.entry?.entrance
                    ? (_) => write()
                    : null,
                decoration: InputDecoration(
                  labelText: 'Eigener Name',
                  hintText: 'Optional',
                  counterText: '',
                  fillColor: context.ink,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final option in PlaceTag.values)
                    ChoiceChip(
                      avatar: Icon(_tagIcon(option), size: 18),
                      label: Text(_tagName(option)),
                      showCheckmark: false,
                      selected: tag == option,
                      onSelected: busy
                          ? null
                          : (_) => setState(() => tag = option),
                    ),
                ],
              ),
              if (other != null && widget.entry?.tag != tag)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      [
                        '„${other.original.name}“ bleibt als Favorit gespeichert.',
                        if (other.entrance != null)
                          'Die bisherige Einfahrt wird gelöscht.',
                        if (other.commute != null)
                          'Beim nächsten Aufruf von „${_shortcutTitle(tag)}“ wählst du die Navigation neu.',
                      ].join(' '),
                      style: TextStyle(
                        color: other.entrance != null || other.commute != null
                            ? context.gold
                            : context.muted,
                      ),
                    ),
                  ),
                ),
              _EntranceEditor(
                drive: widget.drive,
                original: original,
                entrance: entrance,
                onChanged: (next) => setState(() => entrance = next),
                busy: busy,
              ),
              if (failed)
                Text(
                  _writeError,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: busy ? null : () => write(),
                icon: const Icon(Icons.check),
                label: const Text('Speichern'),
              ),
              if (saved)
                TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: context.signalRed,
                  ),
                  onPressed: busy ? null : () => write(remove: true),
                  icon: const Icon(Icons.bookmark_remove_outlined),
                  label: const Text('Entfernen'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaceRow extends StatelessWidget {
  const _PlaceRow(
    this.drive,
    this.place,
    this.choose, {
    this.entry,
    this.icon = Icons.place_outlined,
    this.forget,
    this.assigning = false,
    this.showVisits = false,
  });
  final Drive drive;
  final Place place;
  final ValueChanged<Place> choose;
  final PlaceEntry? entry;
  final IconData icon;
  final VoidCallback? forget;
  final bool assigning, showVisits;

  @override
  Widget build(BuildContext context) {
    final original = entry?.original.name;
    final visits = entry?.visits ?? 0;
    final detail = [
      if (entry == null && place.offline)
        place.offlineDetail(drive.located ? drive.here : null),
      if (original != null && original != place.name) original,
      if (showVisits && visits > 0) '$visits× als Ziel',
    ].join(' · ');
    final tag = entry?.tag ?? PlaceTag.normal;
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        DestinationBookmark(drive, place),
        if (forget != null)
          IconButton(
            tooltip: 'Aus Verlauf löschen',
            onPressed: forget,
            icon: const Icon(Icons.close_rounded),
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final room = box.maxWidth - (forget == null ? 48 : 96) - 60;
        final stacked =
            !assigning && room < MediaQuery.textScalerOf(context).scale(16) * 7;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            ListTile(
              contentPadding: const EdgeInsetsDirectional.only(
                start: 16,
                end: 6,
              ),
              minLeadingWidth: 24,
              horizontalTitleGap: 12,
              minVerticalPadding: 10,
              leading: Icon(
                tag == PlaceTag.normal ? icon : _tagIcon(tag),
                color: tag == PlaceTag.normal ? context.muted : context.accent,
              ),
              title: Text(
                place.name,
                maxLines: stacked ? 4 : 2,
                overflow: TextOverflow.ellipsis,
              ),
              subtitle: detail.isEmpty
                  ? null
                  : Text(
                      detail,
                      maxLines: stacked ? 4 : 2,
                      overflow: TextOverflow.ellipsis,
                    ),
              onTap: () => choose(place),
              trailing: assigning
                  ? const Icon(Icons.chevron_right)
                  : stacked
                  ? null
                  : actions,
            ),
            if (stacked)
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 6),
                child: actions,
              ),
          ],
        );
      },
    );
  }
}

/// Keep each row a direct child of the scrolling list. A retained history
/// can contain years of destinations. Only visible rows need listeners,
/// layout and bookmark lookups.
Iterable<Widget> _placeRows(List<_PlaceRow> rows) sync* {
  const edge = Radius.circular(16);
  for (final (index, row) in rows.indexed) {
    yield Builder(
      builder: (context) => Material(
        color: context.surface,
        borderRadius: BorderRadius.vertical(
          top: index == 0 ? edge : Radius.zero,
          bottom: index == rows.length - 1 ? edge : Radius.zero,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [if (index != 0) const Divider(indent: 52), row],
        ),
      ),
    );
  }
}

class _Shortcut extends StatelessWidget {
  const _Shortcut(this.drive, this.tag, this.choose);
  final Drive drive;
  final PlaceTag tag;
  final ValueChanged<Place> choose;

  @override
  Widget build(BuildContext context) {
    final entry = drive.places.tagged(tag);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: () {
          if (entry == null) {
            FocusScope.of(context).unfocus();
            Navigator.push<void>(
              context,
              MaterialPageRoute(builder: (_) => SearchPage._assign(drive, tag)),
            );
          } else {
            choose(entry.place);
          }
        },
        onLongPress: entry == null
            ? null
            : () => _editPlace(context, drive, entry.place),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Icon(_tagIcon(tag), size: 22, color: context.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _tagName(tag),
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      entry?.label ?? entry?.original.name ?? 'Festlegen',
                      style: TextStyle(
                        color: entry == null ? context.accent : context.muted,
                        fontSize: 13,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              if (entry != null && drive.canCompare && drive.here != null)
                IconButton(
                  tooltip: 'Abfahrt prüfen · ${_tagName(tag)}',
                  onPressed: () => showJourneyTools(
                    context,
                    drive,
                    drive.here!,
                    [entry.defaultTarget],
                    quick: true,
                  ),
                  icon: const Icon(Icons.schedule_rounded),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaceActions extends StatelessWidget {
  const _PlaceActions(
    this.drive,
    this.assigning,
    this.choose,
    this.manage,
    this.pick,
  );
  final VoidCallback pick;
  final Drive drive;
  final bool assigning;
  final ValueChanged<Place> choose;
  final ValueChanged<bool> manage;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive,
    builder: (context, _) {
      final canSave = drive.located && !drive.demo;
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: GroupPanel(
          children: [
            ListTile(
              leading: Icon(Icons.map_outlined, color: context.accent),
              title: const Text('Ort auf der Karte auswählen'),
              trailing: const Icon(Icons.chevron_right),
              onTap: pick,
            ),
            if (!assigning) ...[
              const Divider(indent: 52),
              ListTile(
                leading: Icon(Icons.bookmarks_outlined, color: context.accent),
                title: const Text('Gespeicherte Orte'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => manage(false),
              ),
              const Divider(indent: 52),
              ListTile(
                leading: Icon(Icons.history, color: context.accent),
                title: const Text('Verlauf'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => manage(true),
              ),
            ],
            if (canSave) ...[
              const Divider(indent: 52),
              ListTile(
                leading: Icon(Icons.my_location, color: context.accent),
                title: Text(
                  assigning ? 'Standort übernehmen' : 'Standort speichern',
                ),
                onTap: () {
                  final here = drive.here;
                  if (here == null || !drive.located || drive.demo) return;
                  final current = Place(_coordinates(here), here);
                  if (assigning) {
                    choose(current);
                  } else {
                    _editPlace(context, drive, current);
                  }
                },
              ),
            ],
          ],
        ),
      );
    },
  );
}

List<Widget> _placeSuggestions(
  BuildContext context,
  Drive drive, {
  required String query,
  required List<Place> results,
  required ValueChanged<Place> choose,
  required ValueChanged<bool> manage,
  required VoidCallback pick,
  required bool assigning,
}) {
  final library = drive.places;
  final overview = query.isEmpty && !assigning;
  final highlights = overview ? library.searchHighlights : null;
  final matches = overview ? const <PlaceEntry>[] : library.suggestions(query);
  List<_PlaceRow> rows(List<PlaceEntry> entries, [IconData? icon]) => [
    for (final entry in entries)
      _PlaceRow(
        drive,
        entry.place,
        choose,
        entry: entry,
        icon:
            icon ??
            (entry.frequent
                ? Icons.trending_up
                : entry.visits > 0
                ? Icons.history
                : Icons.place_outlined),
        assigning: assigning,
      ),
  ];
  final local = rows(matches);
  // Keep the user's own label and tap target when a second source finds
  // the same address. New suggestions are appended below these rows.
  final shown = {for (final row in local) row.entry!.original.point};
  final additional = [
    for (final item in results)
      if (shown.add(library.find(item)?.original.point ?? item.point))
        _PlaceRow(
          drive,
          item,
          choose,
          assigning: assigning,
          icon: item.offline
              ? Icons.offline_pin_outlined
              : Icons.place_outlined,
        ),
  ];
  return [
    if (overview) ...[
      const SizedBox(height: 12),
      LayoutBuilder(
        builder: (context, c) {
          final home = _Shortcut(drive, PlaceTag.home, choose);
          final work = _Shortcut(drive, PlaceTag.work, choose);
          final width = 60 + MediaQuery.textScalerOf(context).scale(16) * 4.75;
          return GroupPanel(
            children: c.maxWidth < 2 * width + 1
                ? [home, const Divider(indent: 46), work]
                : [
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(child: home),
                          const VerticalDivider(
                            width: 1,
                            indent: 12,
                            endIndent: 12,
                          ),
                          Expanded(child: work),
                        ],
                      ),
                    ),
                  ],
          );
        },
      ),
    ],
    if (query.isEmpty) _PlaceActions(drive, assigning, choose, manage, pick),
    if (library.failed)
      Text(
        library.loaded ? _writeError : _readError,
        style: TextStyle(color: context.gold),
      ),
    if (highlights != null)
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (highlights.saved.isNotEmpty) ...[
            const SectionLabel('Deine Favoriten'),
            ..._placeRows(rows(highlights.saved, Icons.bookmark_rounded)),
          ],
          if (highlights.recent.isNotEmpty) ...[
            const SectionLabel('Zuletzt verwendet'),
            ..._placeRows(rows(highlights.recent, Icons.history)),
          ],
        ],
      ),
    if (local.isNotEmpty) ...[
      const SectionLabel('Auf diesem Gerät'),
      ..._placeRows(local),
    ],
    if (additional.isNotEmpty) ...[
      const SectionLabel('Suchergebnisse'),
      ..._placeRows(additional),
    ],
  ];
}

class _EmptyPlaces extends StatelessWidget {
  const _EmptyPlaces(this.icon, this.title, this.detail);
  final IconData icon;
  final String title, detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 32),
    child: Column(
      children: [
        Icon(icon, size: 30, color: context.accent),
        const SizedBox(height: 16),
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 6),
        Text(
          detail,
          style: TextStyle(color: context.muted),
          textAlign: TextAlign.center,
        ),
      ],
    ),
  );
}

class _PlacesPage extends StatefulWidget {
  const _PlacesPage(this.drive, {required this.history});
  final bool history;
  final Drive drive;
  @override
  State<_PlacesPage> createState() => _PlacesPageState();
}

class _PlacesPageState extends State<_PlacesPage> {
  PlaceLibrary get library => widget.drive.places;
  bool busy = false, frequent = false;

  Future<void> change(Future<bool> Function() action) async {
    if (busy) return;
    setState(() => busy = true);
    final ok = await action();
    if (!mounted) return;
    setState(() => busy = false);
    if (!ok) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text(_writeError)));
    }
  }

  bool get hasJourney =>
      library.unfinishedDestination != null || library.lastParking != null;

  Future<void> toggleHistory(bool enabled) async {
    if (!enabled && hasJourney) {
      final confirmed = await _confirmRemoval(
        context,
        'Zielverlauf pausieren?',
        'Die offene Route und der letzte Parkplatz werden gelöscht. Bisherige Ziele bleiben erhalten.',
        'Löschen und pausieren',
      );
      if (!mounted || !confirmed) return;
    }
    await change(() => library.setHistoryEnabled(enabled));
  }

  Future<void> remove([PlaceEntry? entry]) async {
    final confirmed = await _confirmRemoval(
      context,
      entry == null ? 'Verlauf löschen?' : 'Aus Verlauf löschen?',
      entry == null
          ? 'Zielverlauf, letzte offene Route und Parkplatz werden gelöscht. Gespeicherte Orte bleiben erhalten.'
          : '„${entry.place.name}“ aus dem Verlauf löschen? Gespeicherte Orte bleiben erhalten.',
      'Löschen',
    );
    if (!mounted || !confirmed) return;
    await change(
      entry == null
          ? library.clearHistory
          : () => library.forget(entry.original),
    );
  }

  void choose(Place place) => Navigator.pop(context, place);

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 2,
    initialIndex: widget.history ? 1 : 0,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Meine Orte'),
        bottom: const TabBar(
          tabAlignment: TabAlignment.center,
          isScrollable: true,
          tabs: [
            Tab(text: 'Gespeichert'),
            Tab(text: 'Verlauf'),
          ],
        ),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: library,
          builder: (context, _) {
            if (!library.loaded) {
              return Center(
                child: Text(
                  library.failed ? _readError : 'Orte werden geladen …',
                ),
              );
            }
            final saved = library.saved;
            final recent = library.recent;
            final entries = frequent ? library.frequent : recent;
            const padding = EdgeInsets.fromLTRB(16, 16, 16, 24);
            return TabBarView(
              children: [
                ListView(
                  key: const PageStorageKey('saved'),
                  padding: padding,
                  children: [
                    if (saved.isEmpty)
                      const _EmptyPlaces(
                        Icons.bookmark_add_outlined,
                        'Noch keine gespeicherten Orte',
                        'Tippe neben einem Ziel auf das Lesezeichen.',
                      )
                    else
                      ..._placeRows([
                        for (final entry in saved)
                          _PlaceRow(
                            widget.drive,
                            entry.place,
                            choose,
                            entry: entry,
                          ),
                      ]),
                  ],
                ),
                ListView(
                  key: const PageStorageKey('history'),
                  padding: padding,
                  children: [
                    GroupPanel(
                      children: [
                        SwitchListTile(
                          title: const Text('Zielverlauf'),
                          subtitle: Text(
                            library.historyEnabled
                                ? 'Ziele, offene Route und Parkplatz ohne Zeitlimit merken.'
                                : 'Pausiert. Offene Route und Parkplatz gelöscht. Bisherige Ziele bleiben erhalten.',
                          ),
                          value: library.historyEnabled,
                          onChanged: busy ? null : toggleHistory,
                        ),
                      ],
                    ),
                    if (recent.isNotEmpty || hasJourney)
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          foregroundColor: context.signalRed,
                        ),
                        onPressed: busy ? null : () => remove(),
                        icon: const Icon(Icons.delete_sweep_outlined),
                        label: const Text('Verlauf löschen'),
                      ),
                    if (recent.isEmpty)
                      _EmptyPlaces(
                        Icons.history,
                        'Noch keine Ziele im Verlauf.',
                        library.historyEnabled
                            ? 'Nach dem ersten Routenstart erscheint hier dein Ziel.'
                            : 'Aktiviere den Verlauf, um neue Ziele zu merken.',
                      )
                    else ...[
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          children: [
                            for (final mode in [false, true])
                              ChoiceChip(
                                label: Text(mode ? 'Häufig' : 'Zuletzt'),
                                selected: frequent == mode,
                                onSelected: (_) =>
                                    setState(() => frequent = mode),
                              ),
                          ],
                        ),
                      ),
                      if (entries.isEmpty)
                        const _EmptyPlaces(
                          Icons.trending_up,
                          'Noch kein Ziel wurde mehrfach gewählt.',
                          'Ab der zweiten Fahrt zählt ein Ziel als häufig.',
                        )
                      else
                        ..._placeRows([
                          for (final entry in entries)
                            _PlaceRow(
                              widget.drive,
                              entry.place,
                              choose,
                              entry: entry,
                              icon: frequent
                                  ? Icons.trending_up
                                  : Icons.history,
                              showVisits: true,
                              forget: busy ? null : () => remove(entry),
                            ),
                        ]),
                    ],
                  ],
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}
