import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show Factory, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import 'design.dart';
import 'cameras.dart';
import 'drive.dart';
import 'map.dart' show MapAttribution, meters;
import 'route.dart';
import 'solar_glare.dart';
import 'reliability_preview.dart';
import 'gap_preview.dart';
import 'weather_preview.dart';
import 'street_preview.dart';
import 'passage_preview.dart';
import 'roadwork_preview.dart';
import 'route_cameras.dart';
import 'route_overview.dart';
import 'journey_tools.dart';
import 'journey_planner.dart';

/// Separate from the in-trip map. Neither a pan nor a route comparison should
/// affect navigation or the camera on a connected car display.
class RoutePreview extends StatefulWidget {
  const RoutePreview({
    super.key,
    required this.drive,
    required this.routes,
    required this.origin,
    required this.stops,
    required this.compact,
    required this.details,
    required this.startLabel,
    required this.onStart,
    this.selected = 0,
    this.onSelected,
    this.refresh = false,
    this.customOrigin = false,
    this.draft,
    this.from,
    this.onEdit,
    this.onAdd,
    this.onCompare,
    this.startIcon = Icons.navigation_rounded,
  });
  final Drive drive;
  final List<DriveRoute> routes;
  final LatLng origin;
  final List<Place> stops;
  final int selected;
  final ValueChanged<int>? onSelected;
  final Widget compact;
  final List<Widget> details;
  final String startLabel;
  final VoidCallback? onStart;
  final bool refresh;
  final bool customOrigin;
  final JourneyDraft? draft;
  final String? from;
  final IconData startIcon;
  final VoidCallback? onEdit, onAdd, onCompare;

  @override
  State<RoutePreview> createState() => _RoutePreviewState();
}

class _RoutePreviewState extends State<RoutePreview> {
  late RouteCameras _cameras;
  TrafficStatus? _trafficState;
  String? get _credit =>
      widget.drive.creditsFor(_source, status: _trafficState);
  late List<List<Object>> _steps;
  final _sheet = DraggableScrollableController();
  MethodChannel? _map;
  Timer? _timeout;
  bool _ready = false;
  bool _failed = false;
  bool? _night;
  List<List<double>>? _flow;
  List<List<double>>? get _sections =>
      widget.drive.routing.info(widget.routes[widget.selected])?.wire;
  String? get _source =>
      widget.drive.routing.info(widget.routes[widget.selected])?.source;
  int _revision = 0;
  Size? _size;
  EdgeInsets _insets = EdgeInsets.zero;
  double _panelWidth = 0, _collapsed = 0;
  double get _headerBottom => widget.from == null ? 66 : 86;

  @override
  void initState() {
    super.initState();
    _observe();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final night = context.night;
    if (night == _night) return;
    _night = night;
    final map = _map;
    if (map != null) {
      unawaited(_send(map, 'appearance', night));
    }
  }

  void _observe() {
    _cameras = RouteCameras(widget.drive, widget.routes)..addListener(_pins);
    _steps = _directions();
  }

  // The guidance cursor also contains silent intermediate waypoints and
  // road name changes. Only show actual maneuvers in the directions list.
  List<List<Object>> _directions() => [
    for (final step in widget.routes[widget.selected].projectionSteps)
      if ((step[1] as String).isNotEmpty) step,
  ];

  @override
  void didUpdateWidget(RoutePreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(widget.routes, oldWidget.routes) ||
        widget.drive != oldWidget.drive) {
      _cameras.dispose();
      _observe();
      _render(fit: true, lines: true, pins: true);
    } else if (widget.selected != oldWidget.selected) {
      _steps = _directions();
      _render(lines: true);
    } else if (_sections != _flow) {
      _render();
    }
  }

  void _pins() => _render(pins: true);

  Widget _traffic() {
    final drive = widget.drive, routing = drive.routing;
    final route = widget.routes[widget.selected];
    final info = routing.info(route), google = info?.google;
    final seconds = info?.seconds ?? route.seconds;
    final now = drive.now;
    final km = route.totalMeters - widget.routes.first.totalMeters;
    final queue = info?.ahead(0);
    final cost = routing.cost(route);
    final crossings = routing.crossings(route);
    final target = widget.stops.lastOrNull?.point;
    final details = [
      if (info != null)
        '${info.source} · vor ${now.difference(info.updated).inSeconds.clamp(0, 9999)} s'
      else if (route.offline)
        'Offline · PrioCar'
      else if (routing.enabled && routing.failure != null)
        routing.status
      else
        'PrioCar · Streckenzeit',
      if (seconds != null)
        [
          'Ankunft${widget.stops.length > 1 ? ' ohne Pause' : ''} ${TimeOfDay.fromDateTime(now.toLocal().add(Duration(seconds: seconds.round()))).format(context)}',
          if (info?.delay case final double delay)
            '${delay < 0 ? '−' : '+'}${(delay.abs() / 60).round()} Min. Verkehr',
          if (km.abs() > 50)
            '${km > 0 ? '+' : '−'}${meters(km.abs())} ggü. Route 1',
        ].join(' · '),
      if (queue != null)
        '${queue.level == 2 ? 'Stau' : 'Zäh'} ab ${meters(queue.start)} · ${meters(queue.end - queue.start)} lang',
      if (info != null)
        for (final tunnel in info.tunnels.take(3))
          if (!crossings.any(
            (c) =>
                c.kind == 'tunnel' &&
                c.end > tunnel.start &&
                c.start < tunnel.end,
          ))
            'Tunnel ab ${meters(tunnel.start)} · ${meters(tunnel.end - tunnel.start)} lang',
      for (final c in crossings.where((c) => c.kind != 'toll').take(6))
        '${c.name.isEmpty ? (c.kind == 'tunnel' ? 'Tunnel' : 'Brücke') : c.name} ab ${meters(c.start)} · ${meters(c.end - c.start)} lang',
      if (routing.avoidTunnels && routing.hasTunnel(route))
        'Tunnel nicht vermieden',
      if (routing.avoidTunnels && google == null)
        'Tunnelverlauf nur teilweise bekannt',
      if (google?.eco == true) 'Google Maps · Eco-Route',
      if (google?.fuelLitres case final double fuel)
        '${fuel.toStringAsFixed(2)} l Kraftstoffäquivalent',
      'Energie ca. ${cost.toStringAsFixed(2).replaceAll('.', ',')} € · ${TrafficRouting.engines[routing.engine]}',
      if (google?.toll case final toll?) 'Maut · $toll',
      if (google?.toll == null && crossings.any((c) => c.kind == 'toll'))
        'Maut · Preis unbekannt',
      if (target != null && (routing.pickup || routing.sideOfRoad))
        [
          if (routing.sideOfRoad)
            'Zielseite ${routing.arrivalSide(route, target) ?? 'unklar'}',
          if (routing.pickup)
            'Zum Abholpunkt ca. ${meters(CameraIndex.distance(route.points.last, target))}',
          'Zufahrt vor Ort prüfen',
        ].join(' · '),
      if (google != null) ...google.warnings,
    ];
    return ExpansionTile(
      title: const Text('Verkehr, Abfahrt & Kosten'),
      subtitle: Text(details.first),
      childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
      expandedCrossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(details.skip(1).join('\n'), style: const TextStyle(height: 1.45)),
        if (!drive.demo)
          TextButton.icon(
            icon: const Icon(Icons.schedule_rounded),
            label: const Text('Abfahrtszeiten vergleichen'),
            onPressed: () => showJourneyTools(
              context,
              drive,
              widget.origin,
              widget.stops,
              quick: true,
              customOrigin: widget.customOrigin,
              draft: widget.draft,
            ),
          ),
      ],
    );
  }

  void _attach(int id) {
    if (!mounted) return;
    _detach();
    final map = _map = MethodChannel('priocar/road/$id');
    _timeout = Timer(const Duration(seconds: 18), () => _fail(map));
    map.setMethodCallHandler((call) async {
      if (_map != map || !mounted) return;
      if (call.method == 'loaded') {
        _timeout?.cancel();
        if (!_ready) setState(() => _ready = true);
      }
      if (call.method == 'failed') _fail(map);
      if (call.method == 'trafficState' &&
          widget.drive.showTraffic &&
          !widget.drive.tomTom) {
        final next = TrafficStatus.decode(call.arguments);
        if (next != null) setState(() => _trafficState = next);
      }
      if (call.method == 'alternative' && call.arguments is int) {
        final index = call.arguments as int;
        // The native list contains only the muted lines, in source order.
        final selected = index < widget.selected ? index : index + 1;
        if (selected >= 0 && selected < widget.routes.length) {
          widget.onSelected?.call(selected);
        }
      }
    });
    _render(initial: true);
  }

  void _fail(MethodChannel? map) {
    if (!mounted || _map != map) return;
    _detach();
    setState(() => _failed = true);
  }

  void _detach() {
    _ready = false;
    _trafficState = null;
    _timeout?.cancel();
    _map?.setMethodCallHandler(null);
    _map = null;
  }

  @override
  void dispose() {
    _detach();
    _sheet.dispose();
    _cameras.dispose();
    super.dispose();
  }

  Float64List _line(DriveRoute route) {
    final points = route.points;
    final coords = Float64List(points.length * 2);
    for (var i = 0; i < points.length; i++) {
      coords[i * 2] = points[i].latitude;
      coords[i * 2 + 1] = points[i].longitude;
    }
    return coords;
  }

  List<List<Object>> _markers() {
    List<Object> pin(String id, LatLng p, String icon, int level) => [
      id,
      p.latitude,
      p.longitude,
      icon,
      level,
      0.0,
    ];
    final stops = widget.stops;
    final used = {widget.origin, for (final stop in stops) stop.point};
    return [
      for (final c in _cameras.items)
        if (used.add(c.point))
          pin(
            'cam${c.point.latitude},${c.point.longitude}',
            c.point,
            c.mobile ? 'mobile' : 'camera',
            1,
          ),
      pin('car', widget.origin, 'dot', 5),
      for (var i = 1; i < stops.length; i++)
        pin('via$i', stops[i - 1].point, 'via$i', 3),
      pin('goal', stops.last.point, 'goal', 4),
    ];
  }

  // Send only the changed layers. In particular late camera data and
  // selecting a grey line must not reset a manually positioned viewport.
  Future<void> _render({
    bool initial = false,
    bool fit = false,
    bool lines = false,
    bool pins = false,
    bool layers = false,
  }) async {
    final map = _map;
    final size = _size;
    if (!mounted || map == null || size == null) return;
    final frame = <String, Object>{};
    if (initial || layers) {
      frame['performanceMode'] = widget.drive.performanceMode;
      frame['buildings3d'] = widget.drive.buildings3d;
      frame['satellite'] = widget.drive.showSatellite;
      frame['terrain'] = widget.drive.showTerrain;
      if (!widget.drive.showTraffic || widget.drive.tomTom) {
        _trafficState = null;
      }
      frame['traffic'] = widget.drive.showTraffic;
      frame['tomTom'] = widget.drive.tomTom;
    }
    if (initial || fit) {
      final view = fitRouteOverview(
        widget.routes.expand((r) => r.points).followedBy([
          widget.origin,
          for (final stop in widget.stops) stop.point,
        ]),
        width: size.width,
        height: size.height,
        top: _headerBottom + _insets.top,
        left: _panelWidth + _insets.left,
        right: _insets.right,
        bottom: _insets.bottom + (_panelWidth > 0 ? 36 : _collapsed + 36),
      );
      frame['camera'] = <Object>[
        view.point.latitude,
        view.point.longitude,
        view.zoom,
        0.0,
        0.0,
        false,
        !initial,
      ];
    }
    if (_sections != _flow || (initial || lines) && _sections != null) {
      _flow = _sections;
      frame['routeTraffic'] = _flow ?? const <List<double>>[];
      frame['routeSource'] = _source ?? '';
    }
    if (initial || lines) {
      final selected = widget.routes[widget.selected];
      frame['path'] = _line(selected);
      // A replacement path clears previous access links on the native side.
      final access = selected
          .access(widget.origin, widget.stops.lastOrNull?.point)
          .wire;
      if (access.isNotEmpty) frame['access'] = access;
      frame['alternatives'] = [
        for (final (i, route) in widget.routes.indexed)
          if (i != widget.selected) _line(route),
      ];
    }
    if (initial || pins) frame['pins'] = _markers();
    await _send(map, 'render', frame);
  }

  Future<void> _send(MethodChannel map, String method, Object value) async {
    try {
      await map.invokeMethod<void>(method, value);
    } on PlatformException {
      _fail(map);
    } on MissingPluginException {
      _fail(map);
    }
  }

  Widget _surface() {
    if (_failed) {
      return Center(
        child: TextButton.icon(
          onPressed: () => setState(() {
            _failed = false;
            _revision++;
          }),
          icon: const Icon(Icons.refresh),
          label: const Text('Karte neu laden'),
        ),
      );
    }
    return AndroidView(
      key: ValueKey(_revision),
      viewType: 'priocar/road',
      creationParamsCodec: const StandardMessageCodec(),
      creationParams: {'night': context.night},
      gestureRecognizers: {
        Factory<EagerGestureRecognizer>(EagerGestureRecognizer.new),
      },
      onPlatformViewCreated: _attach,
    );
  }

  Widget _header() => Material(
    color: context.surface,
    elevation: 3,
    borderRadius: BorderRadius.circular(widget.from == null ? 28 : 20),
    clipBehavior: Clip.antiAlias,
    child: Row(
      children: [
        const BackButton(),
        Expanded(
          child: widget.from == null
              ? Text(
                  widget.stops.last.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium,
                )
              : Tooltip(
                  message: 'Route bearbeiten',
                  child: InkWell(
                    onTap: widget.onEdit,
                    child: SizedBox(
                      height: 66,
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                _endpoint(widget.from!, true),
                                const SizedBox(height: 2),
                                _endpoint(widget.stops.last.name, false),
                              ],
                            ),
                          ),
                          if (MediaQuery.sizeOf(context).width > 370)
                            Icon(
                              Icons.edit_outlined,
                              size: 18,
                              color: context.muted,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
        ),
        if (!widget.drive.offlineMode)
          IconButton(
            tooltip: widget.drive.traffic
                ? 'Verkehr ausblenden'
                : 'Verkehr anzeigen',
            isSelected: widget.drive.traffic,
            selectedIcon: Icon(Icons.traffic, color: context.accent),
            icon: const Icon(Icons.traffic_outlined),
            onPressed: () {
              widget.drive.setTraffic(!widget.drive.traffic);
              setState(() {});
              _render(layers: true);
            },
          ),
        IconButton(
          tooltip: 'Gesamte Route',
          icon: const Icon(Icons.fit_screen),
          onPressed: () => _render(fit: true),
        ),
      ],
    ),
  );

  Widget _endpoint(String name, bool start) => Row(
    children: [
      Icon(
        start ? Icons.trip_origin : Icons.location_on,
        size: 16,
        color: start ? context.accent : context.signalRed,
      ),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          semanticsLabel: '${start ? 'Start' : 'Ziel'} $name',
          style: TextStyle(
            color: start ? context.muted : context.primaryText,
            fontSize: 15,
            height: 1.15,
            fontWeight: start ? FontWeight.normal : FontWeight.w600,
          ),
          textScaler: MediaQuery.textScalerOf(
            context,
          ).clamp(maxScaleFactor: 1.65),
        ),
      ),
    ],
  );

  Widget _status() => ListenableBuilder(
    listenable: _cameras,
    builder: (context, _) {
      final note =
          _cameras.status ??
          (_cameras.busy ? 'Blitzer werden geladen …' : null);
      if (note == null) return const SizedBox.shrink();
      return Align(
        alignment: Alignment.centerLeft,
        child: Material(
          color: context.surface,
          elevation: 1,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            child: Text(
              note,
              style: Theme.of(context).textTheme.bodySmall,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      );
    },
  );

  Widget _turn(int i) {
    final step = _steps[i];
    final instruction = step[1] as String;
    final street = step[2] as String;
    return ListTile(
      title: Text(instruction),
      subtitle: street.isEmpty || instruction.contains(street)
          ? null
          : Text(street),
      trailing: Text(meters((step[0] as num).toDouble())),
    );
  }

  Widget _card(double height) {
    final min = _collapsed / height;
    final max = _panelWidth > 0 ? .80 : .90;
    const footer = 64.0;
    return DraggableScrollableSheet(
      expand: false,
      controller: _sheet,
      minChildSize: min,
      initialChildSize: min,
      maxChildSize: max,
      snap: true,
      builder: (context, scroll) => Material(
        color: context.surface,
        elevation: 8,
        clipBehavior: Clip.antiAlias,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView.builder(
                controller: scroll,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                itemCount:
                    3 +
                    widget.details.length +
                    (_steps.isEmpty ? 0 : _steps.length + 1),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return SizedBox(
                      height: (_collapsed - footer).clamp(0, 100),
                      child: Column(
                        children: [
                          Container(
                            width: 36,
                            height: 4,
                            margin: const EdgeInsets.symmetric(vertical: 6),
                            decoration: BoxDecoration(
                              color: context.muted.withValues(alpha: .55),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                          Expanded(
                            child: Row(
                              children: [
                                Expanded(child: widget.compact),
                                ListenableBuilder(
                                  listenable: _sheet,
                                  builder: (context, _) {
                                    final open =
                                        _sheet.isAttached &&
                                        _sheet.size > (min + max) / 2;
                                    return IconButton(
                                      tooltip: open
                                          ? 'Details ausblenden'
                                          : 'Details anzeigen',
                                      icon: Icon(
                                        open
                                            ? Icons.expand_more
                                            : Icons.expand_less,
                                      ),
                                      onPressed: () => _sheet.animateTo(
                                        open ? min : max,
                                        duration: const Duration(
                                          milliseconds: 300,
                                        ),
                                        curve: Curves.easeInOut,
                                      ),
                                    );
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }
                  if (index == 1) return _traffic();
                  // Keep the itinerary above the optional data sections, even
                  // when all regional inventories are available.
                  if (index <= widget.details.length + 1) {
                    return widget.details[index - 2];
                  }
                  if (index == widget.details.length + 2) {
                    return Column(
                      children: [
                        GapPreview(
                          widget.drive,
                          widget.routes[widget.selected],
                        ),
                        ReliabilityPreview(
                          widget.drive,
                          widget.routes,
                          widget.selected,
                          widget.draft,
                          widget.onSelected,
                        ),
                        GlarePreview(
                          widget.drive,
                          widget.routes[widget.selected],
                        ),
                        WeatherPreview(
                          widget.drive,
                          widget.routes[widget.selected],
                        ),
                        StreetPreview(
                          widget.drive,
                          widget.routes[widget.selected],
                        ),
                        PassagePreview(
                          widget.drive,
                          widget.routes[widget.selected],
                        ),
                        RoadworkPreview(
                          widget.drive,
                          widget.routes,
                          widget.selected,
                          onCompare: widget.onCompare,
                          onSelected: widget.onSelected,
                        ),
                      ],
                    );
                  }
                  final turn = index - widget.details.length - 4;
                  return turn < 0
                      ? ListTile(
                          title: Text(
                            'Wegbeschreibung',
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          subtitle: const Text('Entfernung ab Start'),
                        )
                      : _turn(turn);
                },
              ),
            ),
            SizedBox(
              height: footer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: widget.onStart,
                        icon: Icon(
                          widget.refresh ? Icons.refresh : widget.startIcon,
                        ),
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(widget.startLabel, maxLines: 1),
                        ),
                      ),
                    ),
                    if (widget.onAdd != null)
                      IconButton(
                        tooltip: 'Zwischenstopp hinzufügen',
                        onPressed: widget.onAdd,
                        icon: const Icon(Icons.add_location_alt_outlined),
                      ),
                    if (widget.onCompare != null)
                      IconButton(
                        tooltip: 'Routen vergleichen',
                        onPressed: widget.onCompare,
                        icon: const Icon(Icons.alt_route_rounded),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: LayoutBuilder(
      builder: (context, bounds) {
        final safe = MediaQuery.paddingOf(context);
        final box = BoxConstraints.tight(safe.deflateSize(bounds.biggest));
        if (box.maxHeight < 120 || box.maxWidth < 100) {
          return const SizedBox.shrink();
        }
        _panelWidth = box.maxWidth >= 630 && box.maxWidth > box.maxHeight
            ? (box.maxWidth * .42).clamp(300, 410)
            : 0;
        _collapsed = (box.maxHeight * .72).clamp(0, 156);
        if (_size != bounds.biggest || _insets != safe) {
          _size = bounds.biggest;
          _insets = safe;
          if (_map != null) {
            WidgetsBinding.instance.addPostFrameCallback(
              (_) => _render(fit: true),
            );
          }
        }
        return Stack(
          fit: StackFit.expand,
          children: [
            _surface(),
            SafeArea(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Positioned(top: 10, left: 12, right: 12, child: _header()),
                  Positioned(
                    top: _headerBottom - 2,
                    left: 12,
                    right: 12,
                    child: IgnorePointer(child: _status()),
                  ),
                  if (_ready)
                    Positioned(
                      bottom: _panelWidth > 0 ? 0 : _collapsed,
                      left: _panelWidth + 6,
                      right: 6,
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: MapAttribution(
                          key: ValueKey(_credit),
                          label: _credit,
                          persistent:
                              _source != null ||
                              widget.drive.showTraffic && widget.drive.tomTom,
                          keepInfoButton: true,
                        ),
                      ),
                    ),
                  Align(
                    alignment: Alignment.bottomLeft,
                    child: SizedBox(
                      width: _panelWidth > 0 ? _panelWidth : double.infinity,
                      child: _card(box.maxHeight),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    ),
  );
}
