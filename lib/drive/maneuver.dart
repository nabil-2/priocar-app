import 'package:flutter/material.dart';

import 'approach_motion.dart';
import 'camera_feed.dart';
import 'drive.dart';
import 'map.dart';
import 'phone_estimate.dart';
import 'route.dart';
import 'sheets.dart';
import 'signals.dart';

String signalStatus(Drive d) => !d.live
    ? 'Ampelanzeige ausgeschaltet'
    : d.catalogFailed
    ? 'Ampeldaten fehlen'
    : d.catalog == null
    ? 'Ampelkatalog wird geladen …'
    : !d.hasLocalSignal
    ? 'Keine Live-Ampeln in der Nähe'
    : d.heading == null
    ? 'Warte auf Fahrtrichtung'
    : 'Keine eindeutige Ampel voraus';

String cameraStatus(Drive d) => d.cameraMode == CameraMode.direct
    ? d.hasDirectData
          ? '${d.sourceStatus} · ${d.nearby.length} im Umkreis'
          : d.sourceStatus
    : d.camerasFailed
    ? 'Kamerakarte fehlt'
    : 'Blitzer · ${d.nearby.length} im Umkreis von 1,8 km';

String phaseLabel(Drive d, Phase? phase) =>
    phase?.de ??
    (d.signalError
        ? 'Keine Live-Daten'
        : d.history == null
        ? 'Abruf …'
        : 'Daten zu alt');

/// Keep timing estimates distinct from reference speeds in both phone views.
extension PhoneEstimateDisplay on PhoneEstimate {
  String? get displayedSpeed => speedText ?? referenceText;
  bool get _rough => speedText != null && referenceText == null && uncertain;

  Color get speedColor {
    if (referenceText != null) return muted;
    return _rough ? gold : mint;
  }

  Widget get detailText {
    final description = Text(
      _rough ? 'Unsicher · $detail' : detail,
      style: TextStyle(
        fontSize: _rough ? 14 : 15,
        fontWeight: _rough ? FontWeight.w700 : FontWeight.w600,
        color: _rough ? gold : null,
      ),
    );
    final prediction = arrival;
    if (prediction == null) return description;
    final (symbol, tint) = switch (prediction.status) {
      ArrivalStatus.fits => (Icons.check_rounded, mint),
      ArrivalStatus.borderline => (Icons.sync_alt_rounded, gold),
      ArrivalStatus.stop => (Icons.pause_rounded, const Color(0xffffa46b)),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        description,
        Row(
          children: [
            Icon(symbol, color: tint, size: 18),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                'Zur Linie ≈ ${prediction.seconds.round()} s · ${prediction.label}',
                style: const TextStyle(
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Text get caution => Text(
    _rough
        ? 'Nur theoretisch. Ampel vor Ort beachten. Nicht beschleunigen.'
        : 'Ampel vor Ort beachten. Nicht beschleunigen.',
    style: const TextStyle(color: muted, fontSize: 13),
  );
}

/// Give map, maneuvers and controls disjoint bounds, including attribution.
class DriveLayout extends StatelessWidget {
  const DriveLayout({
    required this.navigating,
    required this.map,
    required this.header,
    required this.panel,
    super.key,
  });

  final bool navigating;
  final Widget map, header;
  final Widget Function(bool wide) panel;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      final wide = box.maxWidth >= 480 && box.maxWidth > box.maxHeight;
      final top = navigating
          ? MediaQuery.withClampedTextScaling(
              maxScaleFactor: (box.maxHeight / 340).clamp(1.0, 2.0),
              child: header,
            )
          : header;
      if (wide) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: map),
            SizedBox(
              width: (box.maxWidth * .42).clamp(252.0, 420.0),
              child: Column(
                children: [
                  top,
                  Expanded(child: panel(true)),
                ],
              ),
            ),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          top,
          Expanded(child: map),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  box.maxHeight *
                  (navigating && box.maxHeight >= 340 ? .37 : .54),
            ),
            child: panel(false),
          ),
        ],
      );
    },
  );
}

/// The street in the instruction is the road after the turn. RouteProgress.street
/// is the current road, which can still be several kilometres from the turn.
class ManeuverBanner extends StatelessWidget {
  const ManeuverBanner({
    required this.path,
    required this.destination,
    required this.location,
    super.key,
  });

  final RouteProgress? path;
  final String destination, location;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).height < 350;
    final p = path;
    final interrupted = p == null || p.offRoute;
    final arrived = p != null && !p.offRoute && p.meters < 20;
    final parts = p?.instruction.split(' · ') ?? const <String>[];
    final action = p == null
        ? 'Route pausiert'
        : p.offRoute
        ? 'Route verlassen'
        : arrived
        ? 'Ziel erreicht'
        : parts.first;
    final finalLeg = action == 'Ziel voraus' || arrived;
    final road = p == null
        ? location
        : p.offRoute
        ? 'Neue Route erforderlich'
        : finalLeg
        ? destination
        : parts.skip(1).join(' · ');
    final distance = interrupted || arrived ? null : meters(p.turnMeters);
    final exit = RegExp(
      r'^Im Kreisverkehr die (\d+\. Ausfahrt) nehmen$',
    ).firstMatch(action)?.group(1);
    final text = exit ?? action;
    final icon = p == null
        ? Icons.gps_off_rounded
        : finalLeg
        ? Icons.flag_rounded
        : turnIcon(p);
    return Material(
      color: interrupted ? const Color(0xff71420d) : const Color(0xff00684f),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 12, 15, 13),
        child: Row(
          children: [
            Icon(icon, size: 54, color: Colors.white),
            const SizedBox(width: 11),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (distance != null)
                    Row(
                      children: [
                        Flexible(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              distance,
                              style: const TextStyle(
                                fontSize: 32,
                                height: 1.12,
                                letterSpacing: -.8,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                        if (road.isNotEmpty) ...[
                          const SizedBox(width: 10),
                          Flexible(
                            flex: 2,
                            child: Text(
                              text,
                              semanticsLabel: action,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 16,
                                height: 1.12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xffd0fff0),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  if (distance == null || road.isEmpty)
                    Text(
                      text,
                      semanticsLabel: action,
                      maxLines: compact ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontSize: 23,
                        height: 1.16,
                      ),
                    ),
                  if (road.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 3),
                      child: Text(
                        road,
                        maxLines: compact ? 1 : 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: interrupted
                              ? FontWeight.w500
                              : FontWeight.w600,
                          fontSize: interrupted ? 16 : 21,
                          letterSpacing: -.25,
                          height: 1.16,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _RouteAction { search, maps, settings }

/// Pinned controls stay reachable when large text or a short display requires
/// scrolling the alerts. The map has its own bounds above or beside this panel.
class NavigationSummary extends StatelessWidget {
  const NavigationSummary(
    this.drive, {
    required this.onSearch,
    required this.onSettings,
    required this.onMaps,
    required this.onGps,
    required this.onRetry,
    this.wide = false,
    super.key,
  });

  final Drive drive;
  final VoidCallback onSearch, onSettings, onMaps, onGps, onRetry;
  final bool wide;

  Widget _controls(double width) {
    final d = drive;
    final goal = d.destination;
    // On a narrow landscape panel, the destination itself opens search.
    final searchIcon = goal == null || width >= 320;
    final path = d.located ? d.progress : null;
    final left = path == null || path.offRoute ? 'Ziel' : meters(path.meters);
    final eta = d.eta;
    return Material(
      color: surface,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        child: Row(
          children: [
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: const Color(0xffffdfda),
                foregroundColor: const Color(0xff8c231b),
              ),
              onPressed: d.stopRoute,
              tooltip: 'Route beenden',
              icon: const Icon(Icons.close_rounded),
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Tooltip(
                message: searchIcon ? '' : 'Ziel ändern',
                child: InkWell(
                  onTap: onSearch,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      LayoutBuilder(
                        builder: (_, bounds) {
                          final time = eta?.label(
                            d.now,
                            compact: bounds.maxWidth < 196,
                          );
                          return FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              time == null ? left : '$left · $time',
                              semanticsLabel: time == null
                                  ? null
                                  : '$left · Ankunft $time',
                              maxLines: 1,
                              style: const TextStyle(
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: mint,
                              ),
                            ),
                          );
                        },
                      ),
                      Text(
                        goal == null ? '' : d.places.displayName(goal),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (goal != null) DestinationBookmark(d, goal),
            if (searchIcon)
              IconButton(
                onPressed: onSearch,
                tooltip: 'Ziel ändern',
                icon: const Icon(Icons.search_rounded),
              ),
            PopupMenuButton<_RouteAction>(
              tooltip: 'Routenoptionen',
              onSelected: (action) => switch (action) {
                _RouteAction.search => onSearch(),
                _RouteAction.maps => onMaps(),
                _RouteAction.settings => onSettings(),
              },
              itemBuilder: (_) => [
                if (!searchIcon)
                  const PopupMenuItem(
                    value: _RouteAction.search,
                    child: Text('Ziel ändern'),
                  ),
                const PopupMenuItem(
                  value: _RouteAction.maps,
                  child: Text('In Google Maps starten'),
                ),
                const PopupMenuItem(
                  value: _RouteAction.settings,
                  child: Text('Fahrt & Daten'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final d = drive;
    final hit = d.warnings ? d.warning : null;
    final alerts = SingleChildScrollView(
      primary: false,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!d.located) ...[
            FilledButton.icon(
              onPressed: onGps,
              icon: const Icon(Icons.gps_fixed),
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
          ] else ...[
            if (d.progress?.offRoute == true)
              FilledButton.icon(
                onPressed: d.working ? null : onRetry,
                icon: const Icon(Icons.alt_route_rounded),
                label: const Text('Neu berechnen'),
              ),
            if (hit != null)
              _Alert(
                icon: hit.camera.mobile
                    ? Icons.radar
                    : Icons.camera_alt_rounded,
                color: gold,
                label: '${meters(hit.meters)} · ${hit.camera.label}',
                detail: '${d.street} · ${d.cameraSource(hit.camera)}',
              ),
            if (d.approach != null)
              _Signal(
                d,
                expanded: wide && MediaQuery.sizeOf(context).height >= 390,
              )
            else
              _Alert(icon: Icons.traffic_rounded, label: signalStatus(d)),
            if (d.warnings && hit == null)
              _Alert(icon: Icons.radar, label: cameraStatus(d)),
          ],
        ],
      ),
    );
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: (MediaQuery.sizeOf(context).height / 320).clamp(1.0, 2.0),
      child: Column(
        mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
        children: [
          if (d.working) const LinearProgressIndicator(),
          if (d.demo)
            Material(
              color: gold.withValues(alpha: .1),
              child: InkWell(
                onTap: onGps,
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Beispiel · Position simuliert',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: gold,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Zum GPS',
                        style: TextStyle(
                          color: mint,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Icon(Icons.chevron_right, color: mint, size: 18),
                    ],
                  ),
                ),
              ),
            ),
          Flexible(fit: wide ? FlexFit.tight : FlexFit.loose, child: alerts),
          LayoutBuilder(builder: (_, box) => _controls(box.maxWidth)),
        ],
      ),
    );
  }
}

class _Alert extends StatelessWidget {
  const _Alert({
    required this.icon,
    required this.label,
    this.color = muted,
    this.detail,
  });

  final IconData icon;
  final String label;
  final Color color;
  final String? detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        Icon(icon, color: color, size: detail == null ? 18 : 25),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: detail == null ? 14 : 17,
                  fontWeight: detail == null
                      ? FontWeight.w500
                      : FontWeight.w700,
                ),
              ),
              if (detail != null)
                Text(
                  detail!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: muted, fontSize: 14),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _Signal extends StatefulWidget {
  const _Signal(this.drive, {required this.expanded});
  final Drive drive;
  final bool expanded;

  @override
  State<_Signal> createState() => _SignalState();
}

class _SignalState extends State<_Signal> {
  bool? expanded;

  @override
  Widget build(BuildContext context) {
    final d = widget.drive;
    final a = d.approach!;
    final now = d.now;
    final history = d.current;
    final phase = history?.last.phase;
    final estimate = d.phoneEstimate;
    final speed = estimate.displayedSpeed;
    final show = expanded ?? widget.expanded;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => setState(() => expanded = !show),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.traffic_rounded, size: 25, color: phaseColor(phase)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${meters(a.meters)} · ${phaseLabel(d, phase)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: phaseColor(phase),
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (speed != null)
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        speed,
                        style: TextStyle(
                          color: estimate.speedColor,
                          fontSize: 19,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                Icon(
                  show ? Icons.expand_less : Icons.expand_more,
                  color: muted,
                ),
              ],
            ),
            estimate.detailText,
            if (show || speed != null) estimate.caution,
            if (show) ...[
              Text(a.lane.name),
              if (history != null)
                Text(
                  'Letzte Meldung vor ${now.difference(history.last.when).inSeconds} s · Obergrenze ${d.cap}',
                  style: const TextStyle(color: muted, fontSize: 13),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
