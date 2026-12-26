import 'package:flutter/material.dart';

import 'drive.dart';
import 'journey_tools.dart';
import 'map.dart';
import 'offline_page.dart';
import 'route.dart';
import 'sheets.dart';

/// The title belongs to the preview. Keep this control a clear search action
/// even after a destination has been selected.
class MapSearch extends StatelessWidget {
  const MapSearch({
    required this.onSearch,
    required this.onSettings,
    this.onPlan,
    required this.hasSelection,
    required this.floating,
    super.key,
  });
  final VoidCallback onSearch, onSettings;
  final VoidCallback? onPlan;
  final bool hasSelection, floating;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final size = MediaQuery.textScalerOf(context).scale(14);
      final room = box.maxWidth - 200 - (size - 14).clamp(0, 14) * 7;
      return Material(
        color: floating ? context.surface : context.raisedSurface,
        elevation: floating ? 3 : 0,
        shadowColor: const Color(0x75061224),
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Semantics(
                button: true,
                child: InkWell(
                  onTap: onSearch,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 17, right: 6),
                    child: Row(
                      children: [
                        Icon(
                          Icons.search_rounded,
                          size: 25,
                          color: context.primaryText,
                        ),
                        const SizedBox(width: 11),
                        Expanded(
                          child: Text(
                            hasSelection ? 'Anderes Ziel' : 'Ziel suchen',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w500,
                              letterSpacing: -.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            if (onPlan != null)
              if (room >= 100 && size <= 19)
                Center(
                  child: Tooltip(
                    message: 'Route planen',
                    child: TextButton.icon(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(48, 42),
                      ),
                      onPressed: onPlan,
                      icon: const Icon(Icons.directions_rounded, size: 20),
                      label: Text(
                        room >= 148 ? 'Route planen' : 'Route',
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                )
              else
                IconButton(
                  onPressed: onPlan,
                  tooltip: 'Route planen',
                  icon: const Icon(Icons.directions_rounded),
                  color: context.accent,
                ),
            Center(
              child: SizedBox(
                height: 24,
                child: VerticalDivider(width: 1, color: context.hairline),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: IconButton(
                color: context.accent,
                icon: const Icon(Icons.tune_rounded),
                tooltip: 'Fahrt & Daten',
                onPressed: onSettings,
              ),
            ),
          ],
        ),
      );
    },
  );
}

class LocationPrompt extends StatelessWidget {
  const LocationPrompt(
    this.drive, {
    required this.onGps,
    this.compact = false,
    super.key,
  });
  final Drive drive;
  final VoidCallback onGps;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final d = drive;
    final settings = d.needsSettings || d.needsService;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (d.location != 'Standort aktivieren')
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Text(
              d.location,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
        if (!compact || !settings) ...[
          Text(
            d.needsService
                ? 'Aktiviere den Standortdienst deines Handys.'
                : 'Für Ampelhinweise und Routen braucht PrioCar deinen genauen Standort.',
            style: TextStyle(color: context.muted, fontSize: 15, height: 1.35),
          ),
          const SizedBox(height: 14),
        ],
        FilledButton.icon(
          onPressed: onGps,
          icon: Icon(
            settings ? Icons.settings_outlined : Icons.my_location_rounded,
            size: 20,
          ),
          label: Text(settings ? 'Einstellungen öffnen' : 'Standort verwenden'),
        ),
        if (!compact)
          TextButton(
            onPressed: d.example,
            child: const Text('Hamburg ausprobieren'),
          ),
      ],
    );
  }
}

/// One place, one primary action. Keep the optional background service with
/// the external Maps action so it cannot be mistaken for a route preference.
class DestinationPanel extends StatefulWidget {
  const DestinationPanel(
    this.selection, {
    required this.onDismiss,
    required this.onSwitch,
    required this.onStart,
    required this.onCompare,
    this.onPlan,
    required this.onMaps,
    required this.onGps,
    super.key,
  });
  final PhoneDestination selection;
  final VoidCallback onDismiss, onStart, onCompare, onMaps, onGps;
  final VoidCallback? onPlan;
  final ValueChanged<Place> onSwitch;

  @override
  State<DestinationPanel> createState() => _DestinationPanelState();
}

class _DestinationPanelState extends State<DestinationPanel> {
  bool _mapsOptions = false;
  bool _collapsed = false;

  Widget _start(BuildContext context) {
    final selected = widget.selection;
    final d = selected.drive;
    final busy = d.working || selected.opening;
    final label = d.demo ? 'Beispielroute starten' : 'Route starten';
    const alternatives = 'Routen vergleichen';
    const padding = EdgeInsets.symmetric(horizontal: 12, vertical: 12);
    final start = FilledButton(
      onPressed: busy ? null : widget.onStart,
      style: FilledButton.styleFrom(padding: padding),
      child: Text(label, textAlign: TextAlign.center),
    );
    final compare = OutlinedButton(
      onPressed: !busy && d.canCompare ? widget.onCompare : null,
      style: OutlinedButton.styleFrom(padding: padding),
      child: const Text(alternatives, textAlign: TextAlign.center),
    );
    return LayoutBuilder(
      builder: (context, box) {
        // Measure with the device's actual font and nonlinear scaling. Never
        // wrap only one label in an otherwise single-line action row.
        int width(String text) =>
            TextPainter.computeWidth(
              text: TextSpan(
                text: text,
                style: Theme.of(context).textTheme.labelLarge,
              ),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            ).ceil() +
            padding.horizontal.toInt() +
            4;
        final primary = width(label);
        final secondary = width(alternatives);
        if (box.maxWidth < primary + secondary + 10) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [start, const SizedBox(height: 8), compare],
          );
        }
        return Row(
          children: [
            Expanded(flex: primary, child: start),
            const SizedBox(width: 10),
            Expanded(flex: secondary, child: compare),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final selection = widget.selection;
    final d = selection.drive;
    final goal = selection.goal;
    final title = d.places.displayName(goal);
    final original = goal.originalName ?? goal.name;
    final entry = d.places.find(goal);
    final busy = d.working || selection.opening;
    final hasEntrance = entry != null && entry.entrance != null;
    final options = !d.demo && !d.tripActive;
    final expanded = _mapsOptions;
    final collapsed = _collapsed && !busy;
    final subtitle = title != original
        ? original
        : !hasEntrance &&
              (original == 'Kartenpunkt' || original == 'Google Maps')
        ? '${goal.point.latitude.toStringAsFixed(5)}, ${goal.point.longitude.toStringAsFixed(5)}'
        : null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Tooltip(
                message: collapsed
                    ? 'Zielvorschau öffnen'
                    : 'Mehr Karte anzeigen',
                child: Semantics(
                  button: true,
                  expanded: !collapsed,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: busy
                        ? null
                        : () => setState(() {
                            _collapsed = !collapsed;
                            _mapsOptions = false;
                          }),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  style: Theme.of(context).textTheme.titleLarge,
                                  maxLines: collapsed ? 1 : 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                if (!collapsed && subtitle != null)
                                  Text(
                                    subtitle,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: context.muted,
                                      fontSize: 14,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          Icon(
                            collapsed
                                ? Icons.expand_less_rounded
                                : Icons.expand_more_rounded,
                            size: 22,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (!collapsed)
              IconButton(
                tooltip: 'Offlinekarte für dieses Ziel',
                onPressed: busy
                    ? null
                    : () => Navigator.push(
                        context,
                        MaterialPageRoute<void>(
                          builder: (_) => OfflinePage(d, destination: goal),
                        ),
                      ),
                icon: const Icon(Icons.file_download_outlined),
              ),
            DestinationBookmark(d, goal),
            IconButton(
              onPressed: widget.onDismiss,
              tooltip: 'Verwerfen',
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        if (!collapsed) ...[
          if (hasEntrance)
            ArrivalChoice(entry, goal, busy ? null : widget.onSwitch),
          const SizedBox(height: 12),
          if (!d.located)
            LocationPrompt(d, compact: true, onGps: widget.onGps)
          else ...[
            Text(
              d.offlineMode
                  ? 'Offline-Route im gespeicherten Gebiet.'
                  : 'Start und Ziel gehen an ${d.routePreferences.router} / FOSSGIS${d.routing.enabled ? ' und Google Maps' : ''}.',
              style: TextStyle(color: context.muted, fontSize: 12),
            ),
            if (widget.onPlan != null || !d.demo)
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                children: [
                  if (!d.demo && d.here != null)
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => showJourneyTools(context, d, d.here!, [
                              goal,
                            ], quick: true),
                      icon: const Icon(Icons.schedule_rounded, size: 18),
                      label: const Text('Abfahrt prüfen'),
                    ),
                  if (widget.onPlan != null)
                    TextButton.icon(
                      onPressed: busy ? null : widget.onPlan,
                      icon: const Icon(
                        Icons.add_location_alt_outlined,
                        size: 18,
                      ),
                      label: const Text('Stopp hinzufügen'),
                    ),
                  if (!d.demo)
                    TextButton.icon(
                      onPressed: busy
                          ? null
                          : () => Navigator.push(
                              context,
                              MaterialPageRoute<void>(
                                builder: (_) => RouteOptionsPage(d),
                              ),
                            ),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: Text(
                        d.routePreferences.summary,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
              ),
            const SizedBox(height: 8),
            _start(context),
          ],
          if (busy) const LinearProgressIndicator(),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: busy ? null : widget.onMaps,
                  icon: const Icon(Icons.open_in_new_rounded, size: 18),
                  label: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'In Google Maps starten',
                        textAlign: TextAlign.center,
                      ),
                      if (options && selection.tripBeforeMaps && !expanded)
                        Text(
                          'Mit Fahrtanzeige',
                          style: TextStyle(color: context.muted, fontSize: 13),
                        ),
                    ],
                  ),
                ),
              ),
              if (options) ...[
                const SizedBox(height: 22, child: VerticalDivider(width: 1)),
                IconButton(
                  tooltip: 'Optionen für Google Maps',
                  isSelected: expanded,
                  icon: const Icon(Icons.keyboard_arrow_down_rounded),
                  selectedIcon: const Icon(Icons.keyboard_arrow_up_rounded),
                  onPressed: busy
                      ? null
                      : () => setState(() {
                          _mapsOptions = !expanded;
                        }),
                ),
              ],
            ],
          ),
          if (options && expanded) TripBeforeMaps(selection),
        ],
      ],
    );
  }
}
