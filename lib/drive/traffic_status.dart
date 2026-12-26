part of 'drive.dart';

/// Measurement summaries only. No location, destination or network error
/// strings cross into the user interface.
class TrafficStatus {
  const TrafficStatus._(this.state, this.area, this.samples, this.measured);

  final String state;
  final String? area;
  final int samples;
  final DateTime? measured;

  static TrafficStatus? decode(Object? message) {
    if (message case [String state, String? city, int n, int stamp]) {
      if (!const {
            'loading',
            'ready',
            'cached',
            'unavailable',
            'empty',
            'old',
            'zoom',
            'region',
          }.contains(state) ||
          n < 0 ||
          stamp < 0 ||
          stamp > 8640000000000000 ||
          city != null &&
              !const {
                'Hamburg',
                'Köln',
                'Nantes',
                'Barcelona',
                'Bordeaux',
              }.contains(city)) {
        return null;
      }
      final data = state == 'ready' || state == 'cached';
      if (data && (n == 0 || stamp == 0 || city == null)) return null;
      if (!data && (n > 0 || stamp > 0)) return null;
      return TrafficStatus._(
        state,
        city,
        n,
        data ? DateTime.fromMillisecondsSinceEpoch(stamp) : null,
      );
    }
    return null;
  }

  String get key {
    switch (state) {
      case 'zoom':
        return 'Verkehr · näher zoomen';
      case 'region':
        return 'Verkehr · keine Abdeckung';
      case 'unavailable':
        return 'Verkehr · Abruf gestört';
      case 'cached':
        return 'Verkehr · letzte Messung';
      case 'old':
        return 'Verkehr · Messung zu alt';
      case 'empty':
        return 'Verkehr · keine Messungen';
      case 'ready':
        return 'Verkehr $area';
      default:
        return 'Verkehr lädt …';
    }
  }

  String get detail {
    final at = measured;
    if (at != null) {
      String pair(int value) => value.toString().padLeft(2, '0');
      final refresh = state == 'cached'
          ? ' · Aktualisierung fehlgeschlagen'
          : '';
      final count = samples == 1 ? '1 Abschnitt' : '$samples Abschnitte';
      final label = area == 'Köln' ? 'Datenabruf' : 'letzte Messung';
      return '$area · $count im Abrufgebiet · $label ${pair(at.hour)}:${pair(at.minute)} Uhr$refresh';
    }
    return switch (state) {
      'zoom' => 'Für Verkehr näher an die Straßen zoomen.',
      'region' =>
        'In diesem Gebiet steht keine offene Verkehrsquelle zur Verfügung.',
      'unavailable' =>
        'Abruf fehlgeschlagen. PrioCar versucht es automatisch erneut.',
      'old' => 'Die Messungen sind zu alt. PrioCar prüft sie erneut.',
      'empty' => 'Keine aktuellen Messwerte für dieses Gebiet.',
      _ => 'Verkehrsdaten werden geladen …',
    };
  }
}
