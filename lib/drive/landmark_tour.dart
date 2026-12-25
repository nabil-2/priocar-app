import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'design.dart';
import 'map.dart' show MapAttribution, showMapCredits;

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
      district = (row['district'] as String? ?? '').trim(),
      quarter = (row['quarter'] as String? ?? '').trim(),
      lat = (row['lat'] as num).toDouble(),
      lon = (row['lon'] as num).toDouble(),
      height = (row['height'] as num).toDouble(),
      width = (row['width'] as num).toDouble(),
      start = (row['bearing'] as num).toDouble();

  final String name, district, quarter;
  late final location = {
    quarter,
    district,
  }.where((s) => s.isNotEmpty).join(' · ');
  late final searchName = _simplify(name);
  late final searchArea = _simplify(location);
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

// An empty district denotes the full tour. Keep the same relative order in
// each borough so the list numbers and the two map arrows always agree.
typedef _Catalog = Map<String, List<_Landmark>>;
typedef _Selection = ({String district, int index});

class _LandmarkTourState extends State<LandmarkTour>
    with SingleTickerProviderStateMixin {
  late final Ticker _orbit;
  _Catalog _catalog = {'': []};
  String _district = '';
  List<_Landmark> get _places => _catalog[_district]!;
  MethodChannel? _map;
  AssetBundle? _bundle;
  Timer? _watchdog;
  int _lastFlight = 0;
  int? _flight;
  Size _size = Size.zero;
  int _revision = 0, _index = 0;
  bool _catalogFailed = false, _ready = false, _failed = false;
  bool _reduced = false, _accessible = false;
  bool _playing = true, _choosing = false;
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
    final reduce = MediaQuery.disableAnimationsOf(context);
    final accessible = MediaQuery.accessibleNavigationOf(context);
    if (_reduced != reduce || _accessible != accessible) {
      _reduced = reduce;
      _accessible = accessible;
      // Avoid automatic rotation with assistive navigation. Only an explicit
      // motion preference disables a user-requested transfer between stops.
      if (reduce || accessible) _playing = false;
      if (reduce && _flight != null) {
        _flight = null;
        _render();
      }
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
    final catalog = {'': places};
    for (final place in places) {
      if (place.district.isNotEmpty) {
        (catalog[place.district] ??= []).add(place);
      }
    }
    setState(() {
      _catalog = catalog;
      _district = '';
      _index = 0;
      _bearing = places.first.start;
      _catalogFailed = false;
    });
    _render();
  }

  @override
  void dispose() {
    _map?.setMethodCallHandler(null);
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
      } else if (call.method == 'tourArrived' && call.arguments == _flight) {
        // A previous arrival may race a second tap on either arrow.
        _flight = null;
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

  Future<void> _render() async {
    if (_places.isEmpty || _size.isEmpty) return;
    await _send('render', {
      'camera': _places[_index].camera(
        _size,
        _bearing,
        _tilt,
        _zoom,
        _flight != null,
      ),
      if (_flight != null) 'tourFlight': _flight!,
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

  void _moveTo(int index, {String? district}) {
    setState(() {
      _district = district ?? _district;
      _index = index % _places.length;
      _bearing = _places[_index].start;
      _tilt = 57;
      _zoom = 0;
    });
    _fly();
  }

  void _fly() {
    // The map owns the duration. Never let a timer or Play replace a flight
    // in progress with an unanimated orbit frame at the destination.
    _flight = _reduced ? null : ++_lastFlight;
    _sync();
    _render();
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
    final catalog = _catalog;
    final selected = _places[_index];
    final district = _district;
    final page = MaterialPageRoute<_Selection>(
      builder: (_) => Theme(
        data: driveTheme(_dark! ? Brightness.dark : Brightness.light),
        child: _Directory(
          catalog: catalog,
          district: district,
          selected: selected,
        ),
      ),
    );
    final choice = await Navigator.of(context).push(page);
    // Navigator.pop returns the selection before the directory has actually
    // left the screen. Wait until the embedded map is visible again.
    await page.completed;
    if (!mounted) return;
    _choosing = false;
    if (choice != null && _catalog == catalog) {
      _moveTo(choice.index, district: choice.district);
    }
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
                    creationParams: {'night': night},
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
                tooltip: 'Kartendaten und Lizenzen',
                icon: const Icon(Icons.info_outline),
                onPressed: () => showMapCredits(context),
              ),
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
    final scope = _district.isEmpty ? 'Hamburg in 3D' : 'Bezirk $_district';
    final canStep = _places.length > 1;
    final label = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact || _district.isNotEmpty)
          Text(
            '$scope  ·  ${_index + 1} / ${_places.length}',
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
              onPressed: canStep ? () => _moveTo(_index - 1) : null,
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
              onPressed: canStep ? () => _moveTo(_index + 1) : null,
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

final _marks = RegExp(r'[\u0300-\u036f]');
final _separator = RegExp('[^a-z0-9]+');
const _accents = 'àáâãäåçèéêëìíîïñòóôõöøùúûü';
const _plain = 'aaaaaaceeeeiiiinoooooouuuu';
final _accent = RegExp('[$_accents]');

String _simplify(String value) => value
    .toLowerCase()
    .replaceAll(_marks, '')
    .replaceAll('ß', 'ss')
    .replaceAllMapped(_accent, (m) => _plain[_accents.indexOf(m[0]!)])
    .replaceAll('ae', 'a')
    .replaceAll('oe', 'o')
    .replaceAll('ue', 'u')
    .replaceAll(_separator, ' ')
    .trim();

class _Directory extends StatefulWidget {
  const _Directory({
    required this.catalog,
    required this.district,
    required this.selected,
  });
  final _Catalog catalog;
  final String district;
  final _Landmark selected;

  @override
  State<_Directory> createState() => _DirectoryState();
}

class _DirectoryState extends State<_Directory> {
  final _search = TextEditingController();
  late String _district = widget.district;
  late final _districts = widget.catalog.keys.toList()..sort();
  List<_Landmark> get _places => widget.catalog[_district]!;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  // Include neighbourhood matches without letting every landmark in a
  // district outrank the building a user actually typed. Preserve ties.
  List<int> _matches(String query) {
    final places = _places;
    if (query.isEmpty) return List.generate(places.length, (i) => i);
    final words = query.split(' ');
    final exact = <int>[], names = <int>[], areas = <int>[];
    for (final (i, place) in places.indexed) {
      final name = place.searchName;
      if (name == query) {
        exact.add(i);
      } else if (words.every(name.contains)) {
        names.add(i);
      } else if (words.every(
        (word) => name.contains(word) || place.searchArea.contains(word),
      )) {
        areas.add(i);
      }
    }
    return [...exact, ...names, ...areas];
  }

  void _pick(int i) =>
      Navigator.pop<_Selection>(context, (district: _district, index: i));

  Widget _filter(int count) {
    String label(String area) => area.isEmpty ? 'Alle Bezirke' : area;
    final style = Theme.of(context).textTheme;
    return Material(
      color: context.ink,
      child: PopupMenuButton<String>(
        tooltip: 'Bezirk wählen',
        initialValue: _district,
        onOpened: () => FocusScope.of(context).unfocus(),
        onSelected: (area) => setState(() => _district = area),
        itemBuilder: (context) => [
          for (final area in _districts)
            PopupMenuItem(
              value: area,
              child: Row(
                children: [
                  Expanded(child: Text(label(area))),
                  const SizedBox(width: 8),
                  Text(
                    '${widget.catalog[area]!.length}',
                    style: TextStyle(color: context.muted),
                  ),
                ],
              ),
            ),
        ],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Row(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          label(_district),
                          overflow: TextOverflow.ellipsis,
                          style: style.titleSmall?.copyWith(
                            color: context.accent,
                          ),
                        ),
                      ),
                      Icon(Icons.expand_more_rounded, color: context.accent),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  count == 1 ? '1 Ort' : '$count Orte',
                  style: style.labelLarge?.copyWith(color: context.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final query = _simplify(_search.text);
    final indices = _matches(query);
    final grouped = _districts.length > 1;
    return Scaffold(
      appBar: AppBar(
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _search,
            autofocus: MediaQuery.sizeOf(context).height >= 540,
            decoration: InputDecoration(
              hintText: grouped ? 'Gebäude oder Stadtteil' : 'Ort suchen',
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'Suche löschen',
                      onPressed: () => setState(_search.clear),
                      icon: const Icon(Icons.close_rounded),
                    ),
            ),
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: (value) {
              final first = _matches(_simplify(value)).firstOrNull;
              if (first != null) _pick(first);
            },
          ),
        ),
      ),
      body: SafeArea(
        top: false,
        child: CustomScrollView(
          key: ValueKey((_district, query)),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            if (grouped) PinnedHeaderSliver(child: _filter(indices.length)),
            if (indices.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('Keine Treffer'),
                      if (_district.isNotEmpty)
                        TextButton(
                          onPressed: () => setState(() => _district = ''),
                          child: const Text('In allen Bezirken suchen'),
                        ),
                    ],
                  ),
                ),
              )
            else
              SliverList.builder(
                itemCount: indices.length,
                itemBuilder: (context, position) {
                  final i = indices[position];
                  final place = _places[i];
                  final selected = place == widget.selected;
                  final style = Theme.of(context).textTheme;
                  return ListTile(
                    titleTextStyle: style.titleMedium,
                    subtitleTextStyle: style.bodyMedium?.copyWith(
                      color: context.muted,
                    ),
                    selected: selected,
                    selectedColor: context.accent,
                    leading: SizedBox(
                      width: 36,
                      child: Text(
                        '${i + 1}',
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        style: style.labelLarge?.copyWith(
                          color: selected ? context.accent : context.muted,
                        ),
                      ),
                    ),
                    title: Text(place.name),
                    subtitle: place.location.isEmpty
                        ? null
                        : Text(place.location),
                    trailing: selected ? const Icon(Icons.check_rounded) : null,
                    onTap: () => _pick(i),
                  );
                },
              ),
          ],
        ),
      ),
    );
  }
}
