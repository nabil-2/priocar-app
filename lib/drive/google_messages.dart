/// Only known error codes cross the native boundary. Never echo SDK details,
/// an API key, or location information to a log, snackbar or crash report.
String? googleMessage(String? code) => switch (code) {
  null => null,
  'restart' =>
    'Neuer Schlüssel gespeichert. PrioCar in den Android-App-Infos vollständig beenden und neu öffnen. Danach Google erneut aktivieren.',
  'permission' =>
    'Bitte den genauen Standort erlauben und Google erneut aktivieren.',
  'location' =>
    'Kein aktueller Standort. GPS einschalten und erneut versuchen.',
  'auth' =>
    'Google hat den Zugriff abgelehnt. Navigation SDK, Abrechnung, Paketname und Signatur prüfen.',
  'terms' => 'Die Google-Nutzungsbedingungen wurden nicht angenommen.',
  'services' =>
    'Google Play-Dienste sind nicht verfügbar. Bitte installieren oder aktualisieren.',
  'network' => 'Google ist nicht erreichbar. Internetverbindung prüfen.',
  'quota' => 'Google-Kontingent oder Abrechnung prüfen.',
  'invalid' => 'Der Schlüssel hat ein ungültiges Format.',
  'storage' =>
    'Schlüssel konnte nicht sicher gelesen oder gespeichert werden. Eintrag löschen und neu eingeben.',
  'route' => 'Für dieses Ziel hat Google keine Autoroute gefunden.',
  'timeout' => 'Google antwortet nicht. Bitte später erneut versuchen.',
  _ =>
    'Google-Navigation ist nicht verfügbar. Die Standardkarte funktioniert ohne Schlüssel.',
};
