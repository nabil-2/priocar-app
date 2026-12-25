part of 'sheets.dart';

class RouteOptionsPage extends StatelessWidget {
  const RouteOptionsPage(this.drive, {super.key});
  final Drive drive;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Routenoptionen'),
      actions: const [ChapterButton(Chapter.planning)],
    ),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: drive,
        builder: (context, _) {
          final selected = drive.routePreferences;
          final enabled = !drive.working;
          void update(int bits) =>
              drive.setRoutePreferences(RoutePreferences.restore(bits));
          Widget mode(
            bool shortest,
            String title,
            String detail,
            IconData icon,
          ) {
            final active = selected.shortest == shortest;
            return ListTile(
              enabled: enabled,
              leading: Icon(
                icon,
                color: active ? context.accent : context.muted,
              ),
              title: Text(title),
              subtitle: Text(detail),
              selected: active,
              trailing: active
                  ? Icon(Icons.check_rounded, color: context.accent)
                  : null,
              onTap: enabled
                  ? () => update((selected.bits & 14) | (shortest ? 1 : 0))
                  : null,
            );
          }

          Widget allow(String title, int bit) => SwitchListTile.adaptive(
            title: Text(title),
            value: (selected.bits & bit) == 0,
            onChanged: enabled
                ? (allowed) => update(
                    allowed ? selected.bits & ~bit : selected.bits | bit,
                  )
                : null,
          );
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              if (!enabled) const _SettingsNote('Route wird berechnet …'),
              const SectionLabel('Bevorzugte Route'),
              GroupPanel(
                children: [
                  mode(
                    false,
                    'Schnellste Route',
                    'Nach geschätzter Fahrzeit, ohne Live-Verkehr.',
                    Icons.schedule_rounded,
                  ),
                  mode(
                    true,
                    'Kürzeste Strecke',
                    'Weniger Kilometer, auch wenn die Fahrt länger dauert.',
                    Icons.straighten_rounded,
                  ),
                ],
              ),
              const SectionLabel('Erlauben'),
              GroupPanel(
                children: [
                  allow('Mautstraßen', 2),
                  allow('Autobahnen', 4),
                  allow('Fähren', 8),
                  SwitchListTile.adaptive(
                    title: const Text('Tunnel'),
                    subtitle: const Text(
                      'Wenn möglich eine andere Strecke wählen',
                    ),
                    value: !drive.routing.avoidTunnels,
                    onChanged: enabled
                        ? (v) => drive.routing.configure(tunnels: !v)
                        : null,
                  ),
                ],
              ),
              _SettingsLink(
                Icons.departure_board_outlined,
                'Verkehr & Routes API',
                (_) => RoutingSettings(drive),
                detail: drive.routing.status,
              ),
              _SettingsNote(
                [
                  if (drive.offlineMode)
                    'BRouter · offline'
                  else
                    selected.router,
                  if (selected.avoid.isNotEmpty && !drive.offlineMode)
                    'Ausweichrouten können unvermeidbare Abschnitte enthalten.',
                ].join(' · '),
              ),
            ],
          );
        },
      ),
    ),
  );
}
