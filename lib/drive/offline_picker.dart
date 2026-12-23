part of 'offline_page.dart';

class _AreaPicker extends StatefulWidget {
  const _AreaPicker(this.drive, this.storage, this.goal);
  final Drive drive;
  final _Storage storage;
  final Place? goal;

  @override
  State<_AreaPicker> createState() => _PickerState();
}

class _Estimate {
  _Estimate(Map data)
    : total = data['total'] as int,
      tiles = data['tiles'] as int,
      roads = data['roads'] as int,
      source = _field(data['source']) ?? 'OpenFreeMap',
      tileCount = data['tileCount'] as int? ?? 0,
      bulk = data['bulk'] as bool?,
      free = data['free'] as int,
      valid = data['valid'] == true,
      error = data['error'] as String?;
  final int total, tiles, roads, free, tileCount;
  final bool? bulk;
  final bool valid;
  final String source;
  final String? error;

  String get mapLabel {
    if (tileCount <= 0) return source;
    if (tileCount == 1) return '$source · 1 Kachel';
    final count = tileCount.toString().replaceAllMapped(
      RegExp(r'\d(?=(\d{3})+$)'),
      (m) => '${m[0]}.',
    );
    return '$source · $count Kacheln';
  }

  String? get issue {
    if (!valid && error?.isNotEmpty == true) return error;
    if (total > free) return 'Zu wenig Speicherplatz für diesen Bereich.';
    if (!valid) return 'Bitte wähle einen kleineren Bereich.';
    return null;
  }
}

class _PickerState extends State<_AreaPicker> {
  MethodChannel? _channel;
  Timer? _timer;
  int _revision = 0;
  bool _sending = false;
  bool _renamed = false;
  Map<String, double>? _bounds;
  _Estimate? _estimate;
  String? _error;
  late final LatLng? _origin = widget.goal?.point ?? _location;
  late LatLng _point = _origin ?? const LatLng(0, 0);
  late bool _overview = _origin == null;
  late String _name = _autoName(widget.goal);
  double? _zoom;
  Size _frame = Size.zero;

  // Fit a city on the short side in personal builds. Start the standard
  // build closer so that the initial estimate fits its smaller tile budget.
  double _cityZoom(LatLng center) {
    final scale = math.cos(center.latitude * math.pi / 180).clamp(0.01, 1.0);
    final bulk = widget.storage.bulk;
    final shortest = _frame.shortestSide * scale / (bulk ? 52 : 9);
    final limit = bulk ? math.min(135, 220 * scale) : math.min(14, 22 * scale);
    final longest = _frame.longestSide * scale / limit;
    // MapLibre's world is 512 logical px across at zoom 0.
    final span = math.max(shortest, longest) * 40075 / 512;
    return (math.log(span) / math.ln2).clamp(0.0, 17.0);
  }

  LatLng? get _location =>
      widget.drive.located && !widget.drive.demo ? widget.drive.here : null;

  String _autoName(Place? goal) {
    final name = goal?.name.trim();
    if (name != null && name.isNotEmpty) {
      return String.fromCharCodes(name.runes.take(60)).trim();
    }
    return 'Karte ${widget.storage.areas.length + 1}';
  }

  @override
  void dispose() {
    _timer?.cancel();
    _channel?.setMethodCallHandler(null);
    super.dispose();
  }

  void _invalidate() {
    _revision++;
    _timer?.cancel();
    _bounds = null;
    _estimate = null;
    _error = null;
  }

  void _created(int id) {
    if (!mounted) return;
    _channel?.setMethodCallHandler(null);
    final native = MethodChannel('priocar/offline-map/$id');
    _channel = native;
    native.setMethodCallHandler((call) async {
      if (!mounted || native != _channel) return;
      if (call.method == 'moving') {
        setState(_invalidate);
        _timer = Timer(const Duration(seconds: 10), _request);
      } else if (call.method == 'onBounds') {
        _changed(call.arguments as Map);
      }
    });
    unawaited(_request());
  }

  Future<void> _request([Place? goal, double? zoom]) async {
    final channel = _channel;
    if (channel == null || !mounted || _sending) return;
    setState(() {
      _invalidate();
      if (goal != null && !_renamed) _name = _autoName(goal);
      // Repeated +/- taps build on the requested view, even while the
      // camera is still flying to a newly selected city. Only onBounds
      // can supply the actual rectangle and enable a download.
      if (goal != null) _point = goal.point;
      if (goal != null || zoom != null) _zoom = zoom ?? _cityZoom(_point);
    });
    final request = _revision;
    _timer = Timer(const Duration(seconds: 10), () {
      if (mounted && request == _revision) {
        setState(() => _error = 'Kartenausschnitt nicht verfügbar.');
      }
    });
    try {
      if (goal == null && zoom == null) {
        await channel.invokeMethod('bounds');
      } else {
        await channel.invokeMethod('move', {
          'lat': _point.latitude,
          'lon': _point.longitude,
          'zoom': _zoom,
        });
      }
    } on Exception catch (e) {
      if (!mounted || request != _revision) return;
      _timer?.cancel();
      setState(() => _error = _message(e));
    }
  }

  // A previous area must never stay selectable during a drag, pinch, camera
  // move or delayed estimate. Only MapLibre knows the exact visible bounds.
  void _changed(Map info) {
    final box = {
      for (final k in const ['south', 'west', 'north', 'east'])
        k: (info[k] as num?)?.toDouble() ?? double.nan,
    };
    setState(() {
      _invalidate();
      final lat = info['lat'], lon = info['lon'], zoom = info['zoom'];
      if (lat is num && lon is num && lat.isFinite && lon.isFinite) {
        _point = LatLng(lat.toDouble(), lon.toDouble());
      }
      if (zoom is num && zoom.isFinite) _zoom = zoom.toDouble();
      if (!box.values.every((n) => n.isFinite)) {
        _error = 'Kartenausschnitt nicht verfügbar.';
        return;
      }
      final (width, height) = _kilometers(box);
      _overview = width > 350 || height > 350 || (_zoom ?? 18) < 2;
      if (_overview) return;
      if (box['south']! < -85 ||
          box['north']! > 85 ||
          box['south']! >= box['north']! ||
          box['west']! < -180 ||
          box['east']! > 180 ||
          box['east']! <= box['west']!) {
        _error = 'Verschiebe die Karte oder wähle einen kleineren Bereich.';
        return;
      }
      _bounds = box;
      final request = _revision;
      _timer = Timer(
        const Duration(milliseconds: 300),
        () => _calculate(box, request),
      );
    });
  }

  Future<void> _calculate(Map<String, double> box, int request) async {
    try {
      final result = await _offline
          .invokeMapMethod('estimate', box)
          .timeout(const Duration(seconds: 15));
      if (!mounted || request != _revision) return;
      final estimate = _Estimate(result!);
      setState(() => _estimate = estimate);
    } on Object catch (e) {
      if (mounted && request == _revision) setState(() => _error = _message(e));
    }
  }

  Future<void> _search() async {
    final selected = await Navigator.push<Place>(
      context,
      MaterialPageRoute(builder: (_) => SearchPage(widget.drive)),
    );
    if (mounted && selected != null) await _request(selected);
  }

  Future<void> _rename() async {
    final name = await _editName(context, _name);
    if (name != null && mounted) {
      setState(() {
        _name = name;
        _renamed = true;
      });
    }
  }

  Future<void> _download() async {
    final bounds = _bounds;
    if (bounds == null ||
        _estimate == null ||
        _estimate!.issue != null ||
        _sending) {
      return;
    }
    setState(() => _sending = true);
    try {
      final id = await _offline.invokeMethod<String>('download', {
        ...bounds,
        'name': _name,
      });
      if (id == null || id.isEmpty) throw const FormatException();
      if (mounted) Navigator.pop(context, true);
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() => _sending = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(_message(e))));
    }
  }

  Widget _map() {
    return Column(
      children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: context.accent,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: ColoredBox(
                    color: context.surface,
                    child: LayoutBuilder(
                      builder: (context, space) {
                        _frame = space.biggest;
                        return Stack(
                          fit: StackFit.expand,
                          children: [
                            AndroidView(
                              viewType: 'priocar/offline-map',
                              creationParams: {
                                'lat': _point.latitude,
                                'lon': _point.longitude,
                                'zoom':
                                    _zoom ??
                                    (_origin == null ? 0.0 : _cityZoom(_point)),
                              },
                              creationParamsCodec: const StandardMessageCodec(),
                              onPlatformViewCreated: _created,
                              gestureRecognizers: {
                                Factory<EagerGestureRecognizer>(
                                  EagerGestureRecognizer.new,
                                ),
                              },
                            ),
                            if (space.maxHeight >= 130 && space.maxWidth >= 165)
                              Positioned(
                                bottom: 12,
                                right: 12,
                                child: Material(
                                  elevation: 2,
                                  borderRadius: BorderRadius.circular(24),
                                  color: context.surface,
                                  child: Column(
                                    children: [
                                      for (final direction in [1, -1])
                                        IconButton(
                                          tooltip: direction > 0
                                              ? 'Vergrößern'
                                              : 'Verkleinern',
                                          onPressed: _zoom == null
                                              ? null
                                              : () => _request(
                                                  null,
                                                  (_zoom! + direction).clamp(
                                                    0.0,
                                                    18.0,
                                                  ),
                                                ),
                                          icon: Icon(
                                            direction > 0
                                                ? Icons.add
                                                : Icons.remove,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final (label, url) in const [
              ('OpenFreeMap', 'https://openfreemap.org/'),
              ('© OpenMapTiles', 'https://openmaptiles.org/'),
              ('© OpenStreetMap', copyrightUrl),
            ])
              Flexible(
                child: Semantics(
                  link: true,
                  child: InkWell(
                    onTap: () => openLink(url),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 5,
                        vertical: 10,
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: TextStyle(color: context.muted, fontSize: 12),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    );
  }

  (double, double) _kilometers(Map<String, double> box) {
    final width =
        (box['east']! - box['west']!) *
        111.195 *
        math.cos((box['north']! + box['south']!) * math.pi / 360);
    final height = (box['north']! - box['south']!) * 111.195;
    return (width, height);
  }

  String _dimensions(Map<String, double> box) {
    String km(double distance) =>
        distance.toStringAsFixed(1).replaceFirst('.', ',');
    final (width, height) = _kilometers(box);
    return 'ca. ${km(width)} × ${km(height)} km';
  }

  Widget _controls() {
    final estimate = _estimate;
    final storage = widget.storage;
    final issue = _error ?? estimate?.issue;
    final bulk = estimate?.bulk ?? storage.bulk;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_overview) ...[
            FilledButton.icon(
              onPressed: _search,
              icon: const Icon(Icons.search),
              label: const Text('Ort suchen', textAlign: TextAlign.center),
            ),
            const SizedBox(height: 8),
            const Text(
              'Wähle einen Ort aus der Suche oder deinen gespeicherten Orten. Du kannst die Karte auch verschieben und näher heranzoomen.',
            ),
            if (_zoom != null)
              TextButton.icon(
                onPressed: () => _request(null, _cityZoom(_point)),
                icon: const Icon(Icons.zoom_in_map),
                label: const Text('Zur Kartenmitte zoomen'),
              ),
          ] else
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(_name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text(
                _bounds == null ? 'Bereich im Rahmen' : _dimensions(_bounds!),
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: _rename,
            ),
          if (issue != null)
            Semantics(
              liveRegion: true,
              child: Text(issue, style: TextStyle(color: context.signalRed)),
            )
          else if (estimate == null && !_overview)
            const Text('Größe wird ermittelt …'),
          if (_error != null)
            TextButton(
              onPressed: _request,
              child: const Text('Erneut versuchen'),
            ),
          if (estimate != null && estimate.total > 0) ...[
            Text(
              estimate.mapLabel,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 6),
            Text(
              estimate.roads == 0
                  ? 'Karte ${_bytes(estimate.tiles)} · Straßendaten vorhanden'
                  : 'Karte ${_bytes(estimate.tiles)} · Straßendaten ${_bytes(estimate.roads)}',
            ),
            // The picker can outlive a network change. Show the configured
            // policy here. WorkManager checks the live connection at transfer time.
            Text(
              '${_bytes(estimate.free)} frei · ${storage.wifiOnly ? 'Nur über WLAN' : 'Mobile Daten erlaubt'}',
              style: TextStyle(color: context.muted),
            ),
          ],
          if (!_overview) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: estimate != null && issue == null && !_sending
                  ? _download
                  : null,
              icon: const Icon(Icons.file_download_outlined),
              label: Text(
                _sending
                    ? 'Wird vorgemerkt …'
                    : estimate == null || issue != null
                    ? 'Herunterladen'
                    : 'Ca. ${_bytes(estimate.total)} laden',
                textAlign: TextAlign.center,
              ),
            ),
            const SizedBox(height: 10),
          ],
          Text(
            bulk
                ? 'Wähle bis zu 150 × 150 km. PrioCar lädt alle Kacheln im Rahmen mit einem Download.'
                : 'Verschiebe und zoome die Karte im Rahmen. Pro Ausschnitt sind bis zu 50 MB Kartendaten und 3.000 Kacheln möglich.',
            style: TextStyle(color: context.muted),
          ),
          const SizedBox(height: 6),
          Text(
            'Benachbarte Karten teilen sich die Straßendaten von BRouter. Die Schätzung enthält nur zusätzlich benötigte Daten.',
            style: TextStyle(color: context.muted),
          ),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () => openLink('https://brouter.de/'),
              child: const Text('BRouter'),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_sending,
    child: Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: AppBar(
        title: const Text('Kartenausschnitt'),
        actions: [
          if (_location case final point?)
            IconButton(
              tooltip: 'Mein Standort',
              icon: const Icon(Icons.my_location),
              onPressed: _sending
                  ? null
                  : () => _request(Place('Mein Standort', point)),
            ),
          IconButton(
            tooltip: 'Ort suchen',
            onPressed: _sending ? null : _search,
            icon: const Icon(Icons.search),
          ),
        ],
      ),
      body: SafeArea(
        child: IgnorePointer(
          ignoring: _sending,
          child: LayoutBuilder(
            builder: (context, space) {
              final wide =
                  space.maxWidth >= 600 ||
                  (space.maxWidth >= 440 &&
                      space.maxWidth > 1.3 * space.maxHeight);
              return Flex(
                direction: wide ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: wide ? 6 : 5, child: _map()),
                  Expanded(flex: 4, child: _controls()),
                ],
              );
            },
          ),
        ),
      ),
    ),
  );
}
