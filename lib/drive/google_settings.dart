part of 'sheets.dart';

const _navigationDocs =
    'https://developers.google.com/maps/documentation/navigation/android-sdk';

String _googleStatus(Drive d) {
  if (d.googleBusy) return 'Einstellungen werden geprüft …';
  if (d.googleIssue != null) return 'Einrichtung prüfen';
  if (d.googleMap) return 'Google-Navigation aktiv';
  if (d.googleEnabled) return 'Aktiviert · Zurzeit Standardkarte';
  if (d.googleSaved) return 'Aus · Schlüssel gespeichert';
  return 'Optional · Eigener API-Schlüssel';
}

class GoogleSettingsPage extends StatefulWidget {
  const GoogleSettingsPage(this.drive, {super.key});
  final Drive drive;

  @override
  State<GoogleSettingsPage> createState() => _GoogleSettingsState();
}

class _GoogleSettingsState extends State<GoogleSettingsPage> {
  static final _format = RegExp(r'^AIza[A-Za-z0-9_-]{35}$');
  final _key = TextEditingController();
  final _scroll = ScrollController();
  Drive get d => widget.drive;
  bool _ready = false, _accepted = false, _replace = false;
  String? _error;

  bool get _inRoute => d.destination != null || d.working;
  bool get _editing => !d.googleSaved || _replace;
  bool get _locked => !_ready || _inRoute || d.googleBusy;

  @override
  void initState() {
    super.initState();
    d.protectKey(true).then((_) {
      if (mounted) setState(() => _ready = true);
    });
  }

  @override
  void dispose() {
    _key.dispose();
    _scroll.dispose();
    unawaited(d.protectKey(false));
    super.dispose();
  }

  Future<void> _paste() async {
    String? value;
    try {
      value = (await Clipboard.getData(Clipboard.kTextPlain))?.text?.trim();
    } catch (_) {
      // Do not surface platform exception details or clipboard contents.
    }
    if (!mounted || _locked || !_editing) return;
    if (value == null || value.isEmpty) {
      setState(() => _error = 'Kein Text in der Zwischenablage.');
      return;
    }
    _key.text = value;
    setState(() => _error = null);
  }

  void _edit(bool enabled) {
    _key.clear();
    setState(() {
      _error = null;
      _replace = enabled;
      _accepted = false;
    });
  }

  Future<void> _configure(String action) async {
    if (_locked) return;
    String? key;
    if (action == 'activate') {
      if (!_accepted) return;
      if (_editing) {
        key = _key.text.trim();
        if (!_format.hasMatch(key)) {
          setState(
            () => _error = 'Erwartet werden 39 Zeichen mit AIza am Anfang.',
          );
          return;
        }
      }
    }
    FocusScope.of(context).unfocus();
    _edit(false);
    await d.configureGoogle(action, key: key);
    if (mounted && _scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Schlüssel vom Gerät löschen?'),
        content: const Text(
          'PrioCar wechselt zur Standardkarte. Der Schlüssel bleibt in Google Cloud gültig.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Abbrechen'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Löschen'),
          ),
        ],
      ),
    );
    if (mounted && confirmed == true) await _configure('delete');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Google Maps in PrioCar')),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: d,
        builder: (context, _) => SingleChildScrollView(
          controller: _scroll,
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  _googleStatus(d),
                  style: TextStyle(
                    color: d.googleIssue == null
                        ? context.accent
                        : context.gold,
                    fontWeight: FontWeight.w600,
                    fontSize: 17,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Google übernimmt Karte und Navigation. PrioCar sucht online mit Photon und offline in gespeicherten Karten.',
              ),
              if (d.googleBusy)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: LinearProgressIndicator(),
                )
              else if (d.googleIssue case final issue?) ...[
                const SizedBox(height: 8),
                Semantics(
                  liveRegion: true,
                  child: Text(issue, style: TextStyle(color: context.gold)),
                ),
                if (issue == googleMessage('restart') ||
                    issue == googleMessage('permission'))
                  TextButton.icon(
                    onPressed: Geolocator.openAppSettings,
                    icon: const Icon(Icons.settings_outlined),
                    label: const Text('Android-App-Infos öffnen'),
                  ),
              ],
              if (_inRoute)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Text(
                    'Zum Ändern zuerst die aktuelle Route beenden.',
                    style: TextStyle(color: context.gold),
                  ),
                )
              else ...[
                const SizedBox(height: 12),
                if (d.googleEnabled && !_replace) ...[
                  OutlinedButton(
                    onPressed: _locked ? null : () => _configure('disable'),
                    child: const Text('Deaktivieren und Schlüssel behalten'),
                  ),
                  const SizedBox(height: 4),
                ],
                if (_editing)
                  TextField(
                    controller: _key,
                    enabled: !_locked,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    enableIMEPersonalizedLearning: false,
                    smartDashesType: SmartDashesType.disabled,
                    smartQuotesType: SmartQuotesType.disabled,
                    keyboardType: TextInputType.visiblePassword,
                    autofillHints: null,
                    onChanged: (_) {
                      if (_error != null) setState(() => _error = null);
                    },
                    decoration: InputDecoration(
                      labelText: _replace
                          ? 'Neuer API-Schlüssel'
                          : 'API-Schlüssel',
                      prefixIcon: const Icon(Icons.key_rounded),
                      errorText: _error,
                      errorMaxLines: 5,
                      suffixIcon: IconButton(
                        tooltip: 'Schlüssel einfügen',
                        onPressed: _locked ? null : _paste,
                        icon: const Icon(Icons.content_paste_rounded),
                      ),
                    ),
                  ),
                if (d.googleSaved || d.googleIssue == googleMessage('storage'))
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      if (d.googleSaved)
                        TextButton(
                          onPressed: _locked ? null : () => _edit(!_replace),
                          child: Text(
                            _replace ? 'Abbrechen' : 'Schlüssel ersetzen',
                          ),
                        ),
                      if (!_replace)
                        TextButton(
                          onPressed: _locked ? null : _delete,
                          style: TextButton.styleFrom(
                            foregroundColor: context.signalRed,
                          ),
                          child: const Text('Schlüssel löschen'),
                        ),
                    ],
                  ),
                const SectionLabel('Nutzung und Kosten'),
                GroupPanel(
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Text(
                        'Das Google Navigation SDK für Android ist nur für kommerzielle Anwendungen erlaubt. Google erhält den genauen Standort und das Ziel. Pro Ziel können Kosten entstehen.',
                      ),
                    ),
                    CheckboxListTile(
                      value: _accepted,
                      onChanged: _locked
                          ? null
                          : (v) => setState(() => _accepted = v == true),
                      controlAffinity: ListTileControlAffinity.leading,
                      contentPadding: const EdgeInsets.fromLTRB(8, 0, 16, 8),
                      title: const Text(
                        'Ich bestätige die zulässige kommerzielle Nutzung und stimme der Datenübermittlung und möglichen Kosten zu.',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _locked || !_accepted
                      ? null
                      : () => _configure('activate'),
                  child: Text(
                    d.googleEnabled && !_editing
                        ? 'Erneut prüfen'
                        : 'Prüfen und aktivieren',
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Text(
                'Ohne eigenen Schlüssel nutzbar sind Standardnavigation, Hamburg-Beispiel und separate Maps-App.',
                style: TextStyle(color: context.muted),
              ),
              const SizedBox(height: 12),
              const GroupPanel(
                children: [
                  ExpansionTile(
                    shape: Border(),
                    collapsedShape: Border(),
                    childrenPadding: EdgeInsets.fromLTRB(16, 0, 16, 8),
                    expandedCrossAxisAlignment: CrossAxisAlignment.start,
                    title: Text('Schlüssel in Google Cloud einrichten'),
                    children: [
                      Text(
                        'Abrechnung und Navigation SDK for Android aktivieren. Den Schlüssel auf dieses SDK und die Android-App beschränken.',
                      ),
                      SectionLabel('Android-Paket'),
                      SelectableText('de.nabil.priocar'),
                      SectionLabel('SHA-1 dieser Version'),
                      SelectableText(
                        'A9:ED:38:95:27:98:56:4F:EA:72:97:3F:AC:B2:50:A3:00:A4:94:29',
                      ),
                      _Link(
                        'Anleitung von Google',
                        '$_navigationDocs/get-api-key',
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              const Wrap(
                children: [
                  _Link('Google-Richtlinien', '$_navigationDocs/policies'),
                  _Link(
                    'Preise und Abrechnung',
                    '$_navigationDocs/usage-and-billing',
                  ),
                  _Link(
                    'Datenschutz bei Google',
                    'https://policies.google.com/privacy',
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
