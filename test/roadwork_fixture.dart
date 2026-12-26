import 'package:priobike/drive/hamburg_roadworks.dart';
import 'package:priobike/drive/route.dart';

final workNow = DateTime.utc(2026, 12, 26, 10);

String member({
  String id = 'x1',
  String pos = '10 53.55',
  String title = 'Musterstraße / Testort',
  String scope = 'Ein Fahrstreifen gesperrt Richtung Norden',
  String begin = '25.12.2026',
  String end = '27.12.2026',
  String updated = '2026-12-25T10:00:00',
}) =>
    '''
<w:member><hh:baustelle g:id="$id">
  <hh:titel>$title</hh:titel><hh:organisation>Testbetrieb</hh:organisation>
  <hh:umfang>$scope</hh:umfang>
  <hh:baubeginn>$begin</hh:baubeginn><hh:bauende>$end</hh:bauende>
  <hh:letzteaktualisierung>$updated</hh:letzteaktualisierung>
  <hh:istfreigegeben>true</hh:istfreigegeben><hh:iststoerung>true</hh:iststoerung>
  <hh:tns_koordinate_value>
    <g:Point srsName="EPSG:4326"><g:pos>$pos</g:pos></g:Point>
  </hh:tns_koordinate_value>
</hh:baustelle></w:member>
''';

String collection(String members, {DateTime? stamp}) =>
    '''
<w:FeatureCollection xmlns:w="http://www.opengis.net/wfs/2.0"
 xmlns:g="http://www.opengis.net/gml/3.2"
 xmlns:hh="https://registry.gdi-de.org/id/de.hh.up"
 numberReturned="0" numberMatched="unknown" timeStamp="${(stamp ?? workNow).toIso8601String()}">
 $members
</w:FeatureCollection>
''';

RoadworkSnapshot snapshot(String body, {DateTime? stamp}) =>
    RoadworkSnapshot.parse(collection(body, stamp: stamp), stamp ?? workNow);

DriveRoute workRoute({
  String street = 'Musterstraße',
  double lon = 10,
  List<double>? longitudes,
  List<double> lat = const [53.545, 53.555],
  double seconds = 100,
  bool offline = false,
}) => DriveRoute.fromOsrm({
  'code': 'Ok',
  'offline': offline,
  'routes': [
    {
      'geometry': {
        'coordinates': [
          for (final (i, y) in lat.indexed) [longitudes?[i] ?? lon, y],
        ],
      },
      'legs': [
        {
          'steps': [
            for (var i = 0; i < lat.length - 1; i++)
              {
                'name': street,
                'maneuver': {
                  'type': i == 0 ? 'depart' : 'turn',
                  'location': [longitudes?[i] ?? lon, lat[i]],
                },
              },
          ],
        },
      ],
      'duration': seconds,
    },
  ],
});
