part of 'sheets.dart';

class _EntranceEditor extends StatelessWidget {
  const _EntranceEditor({
    required this.drive,
    required this.original,
    required this.entrance,
    required this.onChanged,
    required this.busy,
  });
  final Drive drive;
  final Place original;
  final Entrance? entrance;
  final ValueChanged<Entrance?> onChanged;
  final bool busy;

  void select(BuildContext context, LatLng? point) {
    if (point == null || !drive.parked) return;
    if (!validEntrance(original, point)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Bitte einen anderen Punkt als die Adresse wählen.'),
        ),
      );
      return;
    }
    onChanged((point: point, preferred: entrance?.preferred ?? false));
  }

  Future<void> mark(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final selected = await Navigator.push<LatLng>(
      context,
      MaterialPageRoute(
        builder: (_) => _EntranceMap(drive, original, entrance?.point),
      ),
    );
    if (context.mounted) select(context, selected);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive,
    builder: (context, _) {
      final current = entrance;
      final enabled = !busy && drive.parked;
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        leading: const Icon(Icons.local_parking_rounded, color: accent),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(current == null ? 'Einfahrt merken' : 'Einfahrt'),
        subtitle: !drive.parked
            ? const Text('Im Stand bearbeiten')
            : current == null
            ? null
            : Text(
                [
                  if (current.preferred) 'Standard',
                  _coordinates(current.point),
                ].join(' · '),
              ),
        children: [
          OutlinedButton.icon(
            onPressed: enabled ? () => mark(context) : null,
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Auf Karte markieren'),
          ),
          if (drive.located && !drive.demo)
            TextButton.icon(
              onPressed: enabled
                  ? () {
                      if (drive.located && !drive.demo) {
                        select(context, drive.here);
                      }
                    }
                  : null,
              icon: const Icon(Icons.my_location),
              label: const Text('Aktuellen Standort übernehmen'),
            ),
          if (current != null) ...[
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Als Standard verwenden'),
              subtitle: const Text(
                'Für Kurzbefehle und PrioCar Navi in Android Auto',
              ),
              value: current.preferred,
              onChanged: !enabled
                  ? null
                  : (value) => onChanged((
                      point: current.point,
                      preferred: value == true,
                    )),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: signalRed),
              onPressed: enabled ? () => onChanged(null) : null,
              icon: const Icon(Icons.delete_outline),
              label: const Text('Einfahrt entfernen'),
            ),
          ],
        ],
      );
    },
  );
}

class _EntranceMap extends StatefulWidget {
  const _EntranceMap(this.drive, this.address, this.entrance);
  final Drive drive;
  final Place address;
  final LatLng? entrance;
  @override
  State<_EntranceMap> createState() => _EntranceMapState();
}

class _EntranceMapState extends State<_EntranceMap> {
  late Place? pin = widget.entrance == null
      ? null
      : Place('Einfahrt', widget.entrance!);

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Einfahrt markieren')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.drive,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: RoadMap(widget.drive, (point) {
                  if (!widget.drive.parked) return;
                  setState(
                    () => pin = validEntrance(widget.address, point.point)
                        ? point
                        : null,
                  );
                }, pending: pin ?? widget.address),
              ),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: box.maxHeight * .42),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        !widget.drive.parked
                            ? 'Bitte im Stand markieren.'
                            : pin == null
                            ? 'Die Markierung zeigt die Adresse. Halte die gewünschte Einfahrt gedrückt.'
                            : 'Einfahrt · ${_coordinates(pin!.point)}',
                      ),
                      const SizedBox(height: 8),
                      FilledButton(
                        onPressed: pin == null || !widget.drive.parked
                            ? null
                            : () => Navigator.pop(context, pin!.point),
                        child: const Text('Punkt übernehmen'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// A single preview can route to either point without altering its saved default.
class ArrivalChoice extends StatelessWidget {
  const ArrivalChoice(this.entry, this.selected, this.onSelect, {super.key});
  final PlaceEntry entry;
  final Place selected;
  final ValueChanged<Place>? onSelect;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 4,
    children: [
      for (final (label, point) in [
        ('Adresse', entry.place),
        ('Einfahrt', entry.atEntrance),
      ])
        ChoiceChip(
          label: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label),
              Text(
                _coordinates(point.point),
                style: const TextStyle(fontSize: 12),
              ),
            ],
          ),
          selected: selected.addressPoint == point.addressPoint,
          onSelected: onSelect == null ? null : (_) => onSelect!(point),
        ),
    ],
  );
}
