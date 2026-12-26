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
    if (point == null) return;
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
    final selected = await Navigator.push<Place>(
      context,
      MaterialPageRoute(
        builder: (_) => MapPointPicker(
          drive,
          entrance == null ? original : Place('Einfahrt', entrance!.point),
          validate: (point) =>
              validEntrance(original, point) &&
                  !sameMapPoint(point, original.addressPoint ?? original.point)
              ? null
              : 'Bitte einen anderen Punkt als die Adresse wählen.',
        ),
      ),
    );
    if (context.mounted) select(context, selected?.point);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: drive,
    builder: (context, _) {
      final current = entrance;
      return ExpansionTile(
        tilePadding: EdgeInsets.zero,
        leading: Icon(Icons.local_parking_rounded, color: context.accent),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        shape: const Border(),
        collapsedShape: const Border(),
        title: Text(current == null ? 'Einfahrt merken' : 'Einfahrt'),
        subtitle: current == null
            ? null
            : Text(
                [
                  if (current.preferred) 'Standard',
                  _coordinates(current.point),
                ].join(' · '),
              ),
        children: [
          OutlinedButton.icon(
            onPressed: busy ? null : () => mark(context),
            icon: const Icon(Icons.add_location_alt_outlined),
            label: const Text('Auf Karte markieren'),
          ),
          if (drive.located && !drive.demo)
            TextButton.icon(
              onPressed: busy
                  ? null
                  : () {
                      if (drive.located && !drive.demo) {
                        select(context, drive.here);
                      }
                    },
              icon: const Icon(Icons.my_location),
              label: const Text('Aktuellen Standort übernehmen'),
            ),
          if (current != null) ...[
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Als Standard verwenden'),
              subtitle: const Text('Für Kurzbefehle und Android Auto'),
              value: current.preferred,
              onChanged: busy
                  ? null
                  : (value) => onChanged((
                      point: current.point,
                      preferred: value == true,
                    )),
            ),
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: context.signalRed),
              onPressed: busy ? null : () => onChanged(null),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Einfahrt entfernen'),
            ),
          ],
        ],
      );
    },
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
