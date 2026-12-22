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
        color: saved ? Theme.of(context).colorScheme.primary : null,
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
        'Ein Eintrag im Verlauf bleibt erhalten.',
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
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 18),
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
                Text(coordinates, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 16),
              TextField(
                controller: name,
                maxLength: 100,
                enabled: !busy,
                enableIMEPersonalizedLearning: false,
                autocorrect: false,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Eigener Name',
                  hintText: 'Optional',
                  border: OutlineInputBorder(),
                ),
              ),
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
                Text(
                  '„${other.original.name}“ bleibt als Favorit gespeichert.',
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
  });
  final Drive drive;
  final Place place;
  final ValueChanged<Place> choose;
  final PlaceEntry? entry;
  final IconData icon;
  final VoidCallback? forget;
  final bool assigning;

  @override
  Widget build(BuildContext context) {
    final original = entry?.original.name;
    final visits = entry?.visits ?? 0;
    final detail = [
      if (visits > 0) '$visits× als Ziel',
      if (original != null && original != place.name) original,
    ].join(' · ');
    return ListTile(
      contentPadding: EdgeInsets.zero,
      minLeadingWidth: 24,
      horizontalTitleGap: 10,
      leading: Icon(entry?.saved == true ? _tagIcon(entry!.tag) : icon),
      title: Text(place.name, maxLines: 2, overflow: TextOverflow.ellipsis),
      subtitle: detail.isNotEmpty
          ? Text(detail, maxLines: 2, overflow: TextOverflow.ellipsis)
          : null,
      onTap: () => choose(place),
      trailing: assigning
          ? const Icon(Icons.chevron_right)
          : Row(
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
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (entry == null) {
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
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            children: [
              Icon(_tagIcon(tag), color: colors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _tagName(tag),
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      entry?.label ?? entry?.original.name ?? 'Festlegen',
                      style: Theme.of(context).textTheme.bodySmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PlaceActions extends StatelessWidget {
  const _PlaceActions(this.drive, this.assigning, this.choose, this.manage);
  final Drive drive;
  final bool assigning;
  final ValueChanged<Place> choose;
  final VoidCallback manage;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive,
    builder: (context, _) => Wrap(
      alignment: WrapAlignment.spaceBetween,
      children: [
        if (!assigning)
          TextButton.icon(
            onPressed: manage,
            icon: const Icon(Icons.bookmarks_outlined),
            label: const Text('Alle Orte & Verlauf'),
          ),
        if (drive.located && !drive.demo)
          TextButton.icon(
            onPressed: () {
              final here = drive.here;
              if (here == null || !drive.located || drive.demo) return;
              final current = Place(_coordinates(here), here);
              if (assigning) {
                choose(current);
              } else {
                _editPlace(context, drive, current);
              }
            },
            icon: const Icon(Icons.my_location),
            label: Text(
              assigning ? 'Standort übernehmen' : 'Standort speichern',
            ),
          ),
      ],
    ),
  );
}

List<Widget> _placeSuggestions(
  Drive drive, {
  required String query,
  required List<Place> results,
  required ValueChanged<Place> choose,
  required VoidCallback manage,
  required bool assigning,
}) {
  final library = drive.places;
  final shown = <LatLng>{};
  Iterable<Widget> group(
    String heading,
    Iterable<PlaceEntry> entries,
    IconData icon, {
    int? limit,
  }) sync* {
    var count = 0;
    for (final entry in entries) {
      if (!assigning && count == limit) break;
      if (!shown.add(entry.original.point)) continue;
      if (count++ == 0) yield _Heading(heading);
      yield _PlaceRow(
        drive,
        entry.place,
        choose,
        entry: entry,
        icon: icon,
        assigning: assigning,
      );
    }
  }

  if (query.isNotEmpty) {
    return [
      if (results.isNotEmpty) const _Heading('Suchergebnisse'),
      for (final item in results)
        if (shown.add(library.find(item)?.original.point ?? item.point))
          _PlaceRow(drive, item, choose, assigning: assigning),
      ...group('Auf diesem Gerät', library.suggestions(query), Icons.history),
    ];
  }
  if (!assigning) {
    for (final tag in [PlaceTag.home, PlaceTag.work]) {
      if (library.tagged(tag) case final entry?) {
        shown.add(entry.original.point);
      }
    }
  }
  return [
    if (!assigning) ...[
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, c) {
          final home = _Shortcut(drive, PlaceTag.home, choose);
          final work = _Shortcut(drive, PlaceTag.work, choose);
          return c.maxWidth < MediaQuery.textScalerOf(context).scale(280)
              ? Column(children: [home, const SizedBox(height: 8), work])
              : Row(
                  children: [
                    Expanded(child: home),
                    const SizedBox(width: 10),
                    Expanded(child: work),
                  ],
                );
        },
      ),
    ],
    _PlaceActions(drive, assigning, choose, manage),
    if (library.failed)
      Text(
        library.loaded ? _writeError : _readError,
        style: const TextStyle(color: gold),
      ),
    ...group('Häufig', library.frequent, Icons.trending_up, limit: 3),
    ...group('Gespeichert', library.saved, Icons.bookmark_outline, limit: 3),
    ...group('Zuletzt', library.recent, Icons.history, limit: 5),
  ];
}

class _PlacesPage extends StatefulWidget {
  const _PlacesPage(this.drive);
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

  Future<void> remove([PlaceEntry? entry]) async {
    final confirmed = await _confirmRemoval(
      context,
      entry == null ? 'Verlauf löschen?' : 'Aus Verlauf löschen?',
      entry == null
          ? 'Alle bisherigen Ziele und ihre Häufigkeit werden gelöscht. Gespeicherte Orte bleiben erhalten.'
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
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Meine Orte'),
        bottom: const TabBar(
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
            const padding = EdgeInsets.fromLTRB(16, 8, 16, 24);
            return TabBarView(
              children: [
                ListView(
                  key: const PageStorageKey('saved'),
                  padding: padding,
                  children: [
                    if (saved.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 18),
                        child: Text(
                          'Tippe neben einem Ziel auf das Lesezeichen, um es hier zu speichern.',
                        ),
                      ),
                    for (final entry in saved)
                      _PlaceRow(
                        widget.drive,
                        entry.place,
                        choose,
                        entry: entry,
                      ),
                  ],
                ),
                ListView(
                  key: const PageStorageKey('history'),
                  padding: padding,
                  children: [
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Zielverlauf'),
                      subtitle: Text(
                        library.historyEnabled
                            ? 'Gestartete Ziele auf diesem Gerät merken.'
                            : 'Pausiert. Bisherige Ziele bleiben erhalten.',
                      ),
                      value: library.historyEnabled,
                      onChanged: busy
                          ? null
                          : (enabled) => change(
                              () => library.setHistoryEnabled(enabled),
                            ),
                    ),
                    const Divider(),
                    if (recent.isEmpty)
                      const Text('Noch keine Ziele im Verlauf.')
                    else ...[
                      Wrap(
                        spacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          for (final mode in [false, true])
                            ChoiceChip(
                              label: Text(mode ? 'Häufig' : 'Zuletzt'),
                              selected: frequent == mode,
                              onSelected: (_) =>
                                  setState(() => frequent = mode),
                            ),
                          TextButton.icon(
                            onPressed: busy ? null : () => remove(),
                            icon: const Icon(Icons.delete_sweep_outlined),
                            label: const Text('Verlauf löschen'),
                          ),
                        ],
                      ),
                      if (entries.isEmpty)
                        const Text('Noch kein Ziel wurde mehrfach gewählt.'),
                    ],
                    for (final entry in entries)
                      _PlaceRow(
                        widget.drive,
                        entry.place,
                        choose,
                        entry: entry,
                        icon: Icons.history,
                        forget: busy ? null : () => remove(entry),
                      ),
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
