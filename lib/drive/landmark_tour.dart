import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'design.dart';
import 'map.dart' show MapAttribution;

/// Independent map, catalog and camera. Opening the tour never touches the
/// trip, the selected map provider, tracking or saved navigation preferences.
class LandmarkTour extends StatefulWidget {
  const LandmarkTour({super.key, required this.performanceMode});

  final bool performanceMode;

  @override
  State<LandmarkTour> createState() => _LandmarkTourState();
}

class _Landmark {
  _Landmark(Map<String, dynamic> row)
    : name = row['name'] as String,
      lat = (row['lat'] as num).toDouble(),
      lon = (row['lon'] as num).toDouble(),
      height = (row['height'] as num).toDouble(),
      width = (row['width'] as num).toDouble(),
      start = (row['bearing'] as num).toDouble();

  final String name;
  final double lat, lon, height, width, start;

  List<Object> camera(
    Size size,
    double bearing,
    double tilt,
    double zoom,
    bool animate,
  ) {
    // Aim at the building, not the centre of its footprint. Extend the ray
    // through the subject's mid-height to the ground in the viewing direction.
    const rad = math.pi / 180;
    final pitch = tilt * rad;
    final lookAhead = .49 * height * math.tan(pitch);
    final latitudeScale = math.cos(lat * rad);
    final angle = bearing * rad;
    // The bridge uses a 256 dp world at z0. The centre of the structure is
    // closer than the ground target by height / (2 cos pitch). Compensate
    // using the MapLibre focal length (1.5 viewport heights).
    final vertical = height * math.sin(pitch) + .56 * width * math.cos(pitch);
    final stage = (size.height - 185).clamp(
      .51 * size.height,
      .68 * size.height,
    );
    final span = math.max(width / (.78 * size.width), vertical / stage);
    final metresPerDp =
        span + .49 * height / (math.cos(pitch) * 1.5 * size.height);
    final fit = math.log(156543.03393 * latitudeScale / metresPerDp) / math.ln2;
    return [
      lat + lookAhead * math.cos(angle) / 111319.49,
      lon + lookAhead * math.sin(angle) / (111319.49 * latitudeScale),
      (fit + zoom).clamp(15.6, 22.5),
      bearing % 360,
      tilt,
      false,
      animate,
    ];
  }
}

class _LandmarkTourState extends State<LandmarkTour>
    with SingleTickerProviderStateMixin {
  late final Ticker _orbit;
  List<_Landmark> _places = [];
  MethodChannel? _map;
  AssetBundle? _bundle;
  Timer? _flight, _watchdog;
  Size _size = Size.zero;
  int _revision = 0, _index = 0;
  bool _catalogFailed = false, _ready = false, _failed = false;
  bool _reduced = false, _playing = true, _choosing = false;
  bool? _dark;
  double _bearing = 0, _tilt = 57, _zoom = 0, _initialZoom = 0;
  Duration? _lastFrame;
  bool _orbitBusy = false;

  @override
  void initState() {
    super.initState();
    _orbit = createTicker(_tick);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark ??= context.night;
    final reduce =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    if (_reduced != reduce) {
      _reduced = reduce;
      if (reduce) _playing = false;
      _sync();
    }
    final source = DefaultAssetBundle.of(context);
    if (_bundle != source) {
      _bundle = source;
      _load(source);
    }
    final size = MediaQuery.sizeOf(context);
    if (_size != size && !size.isEmpty) {
      _size = size;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _map == null || _size != size) return;
        if (_flight != null) {
          _fly();
        } else {
          _render();
        }
      });
    }
  }

  Future<void> _load(AssetBundle source) async {
    final List<_Landmark> places;
    try {
      final rows =
          jsonDecode(await source.loadString('assets/hamburg.json')) as List;
      places = rows.cast<Map<String, dynamic>>().map(_Landmark.new).toList();
      if (places.isEmpty) throw const FormatException('Leere Auswahl');
    } on Object {
      if (mounted && _bundle == source) setState(() => _catalogFailed = true);
      return;
    }
    if (!mounted || _bundle != source) return;
    setState(() {
      _places = places;
      _index = 0;
      _bearing = places.first.start;
      _catalogFailed = false;
    });
    _render();
  }

  @override
  void dispose() {
    _map?.setMethodCallHandler(null);
    _flight?.cancel();
    _watchdog?.cancel();
    _orbit.dispose();
    super.dispose();
  }

  void _attach(int id) {
    if (!mounted) return;
    final channel = MethodChannel('priocar/road/$id');
    _map?.setMethodCallHandler(null);
    _map = channel;
    channel.setMethodCallHandler((call) async {
      if (!mounted || channel != _map) return;
      if (call.method == 'loaded') {
        _watchdog?.cancel();
        setState(() {
          _ready = true;
          _failed = false;
        });
        _sync();
      } else if (call.method == 'failed') {
        _failure(channel);
      }
    });
    _watchdog?.cancel();
    _watchdog = Timer(const Duration(seconds: 15), () => _failure(channel));
    _render();
  }

  void _failure(MethodChannel channel) {
    if (!mounted || channel != _map || _failed) return;
    _watchdog?.cancel();
    setState(() => _failed = true);
    _sync();
  }

  void _retry() {
    _map?.setMethodCallHandler(null);
    _map = null;
    setState(() {
      _failed = false;
      _ready = false;
      _revision++;
    });
    _sync();
  }

  Future<void> _send(String method, Object value) async {
    final channel = _map;
    if (channel == null) return;
    try {
      await channel.invokeMethod<void>(method, value);
    } on PlatformException {
      _failure(channel);
    } on MissingPluginException {
      _failure(channel);
    }
  }

  Future<void> _render({bool animate = false}) async {
    if (_places.isEmpty || _size.isEmpty) return;
    await _send('render', {
      'camera': _places[_index].camera(
        _size,
        _bearing,
        _tilt,
        _zoom,
        animate && !_reduced,
      ),
      'performanceMode': widget.performanceMode,
      'buildings3d': true,
    });
  }

  void _sync() {
    final running =
        _playing && _ready && !_failed && !_choosing && _flight == null;
    if (running == _orbit.isActive) return;
    _lastFrame = null;
    if (running) {
      _orbit.start();
    } else {
      _orbit.stop();
    }
  }

  void _tick(Duration elapsed) {
    final previous = _lastFrame;
    if (previous != null) {
      final us = (elapsed - previous).inMicroseconds;
      // Skip intermediate frames on busy head units. The next frame uses the
      // full elapsed interval, without a queue of stale camera positions.
      if (_orbitBusy || (!widget.performanceMode && us < 32000)) return;
      // Do not jump forward after returning from the background.
      _bearing = (_bearing + us.clamp(0, 80000) * 5.2e-6) % 360;
      _orbitBusy = true;
      _render().whenComplete(() => _orbitBusy = false);
    }
    _lastFrame = elapsed;
  }

  void _moveTo(int index) {
    setState(() {
      _index = index % _places.length;
      _bearing = _places[_index].start;
      _tilt = 57;
      _zoom = 0;
    });
    _fly();
  }

  void _fly() {
    // Native CameraPath already handles zooming out, the shortest bearing
    // and interrupted flights. Keep the orbit from cancelling that animation.
    _flight?.cancel();
    _flight = _reduced
        ? null
        : Timer(const Duration(milliseconds: 1700), () {
            _flight = null;
            _sync();
          });
    _sync();
    _render(animate: true);
  }

  void _toggle() {
    setState(() => _playing = !_playing);
    _sync();
  }

  void _drag(ScaleUpdateDetails event) {
    if (_playing) _toggle();
    final delta = event.focalPointDelta;
    _bearing = (_bearing - delta.dx * 180 / _size.shortestSide) % 360;
    _tilt = (_tilt + delta.dy * .17).clamp(20, 60);
    if (event.scale > 0) {
      _zoom = (_initialZoom + math.log(event.scale) / math.ln2).clamp(
        -1.5,
        1.5,
      );
    }
    if (_flight != null) {
      _fly();
    } else {
      _render();
    }
  }

  Future<void> _choose() async {
    _choosing = true;
    _sync();
    final selected = await Navigator.of(context).push<int>(
      MaterialPageRoute(
        builder: (_) => Theme(
          data: driveTheme(_dark! ? Brightness.dark : Brightness.light),
          child: _Directory(places: _places, selected: _index),
        ),
      ),
    );
    if (!mounted) return;
    _choosing = false;
    if (selected != null) _moveTo(selected);
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    final night = _dark!;
    final theme = driveTheme(night ? Brightness.dark : Brightness.light);
    return Theme(
      data: theme,
      child: AnnotatedRegion<SystemUiOverlayStyle>(
        value: night ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: Scaffold(
          resizeToAvoidBottomInset: false,
          body: Stack(
            fit: StackFit.expand,
            children: [
              if (_catalogFailed)
                const Center(
                  child: Text('Die Orte konnten nicht geladen werden.'),
                )
              else if (_places.isEmpty)
                const Center(child: CircularProgressIndicator())
              else ...[
                IgnorePointer(
                  child: AndroidView(
                    key: ValueKey(_revision),
                    viewType: 'priocar/road',
                    creationParamsCodec: const StandardMessageCodec(),
                    creationParams: {'night': night, 'landmarkTour': true},
                    onPlatformViewCreated: _attach,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: _toggle,
                  onScaleStart: (_) => _initialZoom = _zoom,
                  onScaleUpdate: _drag,
                ),
                if (_failed)
                  Center(
                    child: FilledButton.icon(
                      onPressed: _retry,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Karte neu laden'),
                    ),
                  ),
              ],
              SafeArea(
                minimum: const EdgeInsets.all(12),
                child: Column(
                  children: [
                    _header(night),
                    const Spacer(),
                    if (_places.isNotEmpty) ...[
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: MapAttribution(),
                      ),
                      const SizedBox(height: 6),
                      _selector(theme),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _header(bool night) => Row(
    children: [
      _panel(CloseButton(onPressed: () => Navigator.of(context).maybePop())),
      const Spacer(),
      if (_places.isNotEmpty)
        _panel(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: _playing ? 'Drehung pausieren' : 'Drehung starten',
                icon: Icon(
                  _playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                ),
                onPressed: _toggle,
              ),
              IconButton(
                tooltip: night ? 'Tagansicht' : 'Nachtansicht',
                icon: Icon(
                  night ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
                ),
                onPressed: () {
                  setState(() => _dark = !night);
                  _send('appearance', !night);
                },
              ),
            ],
          ),
        ),
    ],
  );

  Widget _selector(ThemeData theme) {
    final compact = _size.height < 330;
    final label = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact)
          Text(
            'Hamburg in 3D  ·  ${_index + 1} / ${_places.length}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Flexible(
              child: Text(
                _places[_index].name,
                textAlign: TextAlign.center,
                maxLines: compact ? 1 : 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(width: 8),
            Icon(
              Icons.search_rounded,
              size: 19,
              color: theme.colorScheme.primary,
            ),
          ],
        ),
      ],
    );
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 490),
      child: _panel(
        Row(
          children: [
            IconButton(
              tooltip: 'Vorheriger Ort',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: () => _moveTo(_index - 1),
            ),
            Expanded(
              child: Tooltip(
                message: 'Ort suchen',
                child: InkWell(
                  onTap: _choose,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(vertical: 10),
                    child: label,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Nächster Ort',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: () => _moveTo(_index + 1),
            ),
          ],
        ),
        radius: 22,
      ),
    );
  }

  Widget _panel(Widget child, {double radius = 32}) => Material(
    elevation: 4,
    shadowColor: Colors.black45,
    borderRadius: BorderRadius.circular(radius),
    clipBehavior: Clip.antiAlias,
    child: child,
  );
}

String _simplify(String value) => value
    .toLowerCase()
    .replaceAll('ß', 'ss')
    .replaceAll(RegExp('ä|ae'), 'a')
    .replaceAll(RegExp('ö|oe'), 'o')
    .replaceAll(RegExp('ü|ue'), 'u')
    .replaceAll(RegExp('[^a-z0-9]+'), ' ')
    .trim();

class _Directory extends StatefulWidget {
  const _Directory({required this.places, required this.selected});
  final List<_Landmark> places;
  final int selected;

  @override
  State<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends State<_Directory> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final words = _simplify(_query).split(' ');
    final indices = [
      for (final (i, place) in widget.places.indexed)
        if (words.every(_simplify(place.name).contains)) i,
    ];
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          autofocus: true,
          decoration: const InputDecoration(
            hintText: 'Ort suchen',
            border: InputBorder.none,
          ),
          textInputAction: TextInputAction.search,
          onChanged: (value) => setState(() => _query = value),
          onSubmitted: (_) {
            if (indices.isNotEmpty) Navigator.pop(context, indices.first);
          },
        ),
      ),
      body: SafeArea(
        top: false,
        child: indices.isEmpty
            ? const Center(child: Text('Keine Treffer'))
            : ListView.builder(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                itemCount: indices.length,
                itemBuilder: (context, position) {
                  final i = indices[position];
                  return ListTile(
                    selected: i == widget.selected,
                    leading: Text('${i + 1}'),
                    title: Text(widget.places[i].name),
                    trailing: i == widget.selected
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () => Navigator.pop(context, i),
                  );
                },
              ),
      ),
    );
  }
}
