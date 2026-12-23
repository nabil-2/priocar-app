import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/maps_share/resolve.dart';

void main() {
  test('Maps place uses the pin, even if the map is centered elsewhere', () async {
    final result = await resolveMapsShare(
      'Wildes Fräulein\nhttps://www.google.com/maps/place/Wildes+Fr%C3%A4ulein/'
      '@53.5,9.95,17z/data=!4m6!3m5!8m2!3d53.5426633!4d9.9976344!16s%2Fg%2F11c5hy3m_4?entry=tts',
    );
    expect(result?.waypoint?.lat, 53.5426633);
    expect(result?.waypoint?.lon, 9.9976344);
    expect(result?.waypoint?.address, 'Wildes Fräulein');
    expect(result?.query, isNull);
  });

  test('Maps searches, dropped pins and plain coordinate pairs', () async {
    for (final share in [
      'https://www.google.com/maps/search/?api=1&query=53.55%2C%209.99',
      'https://maps.google.de/?q=loc%3A53.55%2C9.99&ll=31,42',
      'https://google.de/maps/place/53.55,9.99/@51.20,7.00,9z',
      'https://maps.google.com/maps?q=53.55,9.99',
      Uri.encodeComponent('https://maps.google.com/?q=53.55%2C9.99'),
      'geo:0,0?q=53.55,9.99(Hamburg)',
      'google.navigation:q=53.55,9.99',
      ' 53.55, 9.99 ',
    ]) {
      final result = await resolveMapsShare(share);
      expect(result?.waypoint?.lat, 53.55, reason: share);
      expect(result?.waypoint?.lon, 9.99, reason: share);
    }
    final result = await resolveMapsShare('geo:34,-55?q=-33.85,-70.10(Centro)');
    expect(result?.waypoint?.lat, -33.85);
    expect(result?.waypoint?.lon, -70.10);
    expect(result?.waypoint?.address, 'Centro');
  });

  test('Google directions use the destination only', () async {
    for (final share in [
      'https://www.google.com/maps/dir/?api=1&origin=50,10&destination=53.55%2C9.99&waypoints=52,11',
      'https://maps.google.com/?saddr=50,10&daddr=53.55,9.99&q=invalid',
      'https://www.google.de/maps/dir/50,10/52,11/53.55,9.99/@54,10,9z/data=!3d49!4d3',
      'https://www.google.de/maps/dir//53.55,9.99/',
    ]) {
      final result = await resolveMapsShare(share);
      expect(result?.waypoint?.lat, 53.55, reason: share);
      expect(result?.waypoint?.lon, 9.99, reason: share);
    }
  });

  test(
    'Decode names without mixing up spaces, ampersands or literal pluses',
    () async {
      const cases = {
        'https://www.google.de/maps/dir/A/B/St.+Pauli/@55,9,13z': 'St. Pauli',
        'https://www.google.com/maps/place/HafenCity/@51,1,18z': 'HafenCity',
        'https://www.google.com/maps/dir/?api=1&destination=Hamburg+Hbf':
            'Hamburg Hbf',
        'https://maps.google.com/?q=B%C3%A4cker+%26+Caf%C3%A9': 'Bäcker & Café',
        'https://www.google.com/maps/search/9F5FHRP4%2B9V': '9F5FHRP4+9V',
        'https://www.google.com/maps/search/S%2FU+Jungfernstieg':
            'S/U Jungfernstieg',
      };
      for (final entry in cases.entries) {
        final result = await resolveMapsShare(entry.key);
        expect(result?.waypoint, isNull);
        expect(result?.query, entry.value);
      }
    },
  );

  test(
    'Do not geocode arbitrary messages, malformed coordinates or camera centers',
    () async {
      for (final share in [
        'unrelated message',
        'https://google.com/search?q=Hamburg',
        'https://maps.google.de/?ll=53.55,9.99',
        'https://www.google.com/maps/@53.55,9.99,12z',
        'https://www.google.com/maps/place/@53.55,9.99,12z',
        'https://www.google.com/maps/dir/from/@53.55,9.99,12z',
        'https://www.google.com/maps/?api=1&map_action=map&center=53.55,9.99',
        'https://www.google.com/maps/search/?query=%E0',
        'geo:53.55,9.99?z=12',
        '91,45',
        'https://maps.google.com/?q=50,-181',
        'https://maps.google.com/?q=https://example.com/',
        'https://www.google.com/maps/place//data=!4m2!3m1!1s0x123:0xabcdef',
      ]) {
        expect(await resolveMapsShare(share), isNull, reason: share);
      }
      expect(await resolveMapsShare('x' * 17000), isNull);
    },
  );

  test(
    'Resolve short links with no tracking parameters or landing page fetch',
    () async {
      final requested = <String>[];
      final result = await resolveMapsShare(
        'Hier ist das Ziel\nhttps://goo.gl/maps/AbcDeFg?extra=private#fragment',
        redirect: (uri) async {
          requested.add(uri.toString());
          if (uri.host == 'goo.gl') {
            return Uri.parse('https://maps.app.goo.gl/ABcdEFg?g_st=ic');
          }
          return Uri.parse(
            'https://www.google.com/maps/place/Hamburg/@1,2,12z/data=!3d53.55!4d9.99',
          );
        },
      );
      expect(requested, [
        'https://goo.gl/maps/AbcDeFg',
        'https://maps.app.goo.gl/ABcdEFg',
      ]);
      expect(result?.waypoint?.address, 'Hamburg');
      expect(result?.waypoint?.lat, 53.55);
    },
  );

  test(
    'Reject user info, unrelated hosts, non-Maps paths, ports and downgrades at every hop',
    () async {
      for (final address in [
        'https://maps.app.goo.gl.example.org/Abcde',
        'https://maps.app.goo.gl@localhost/Abcde',
        'https://user@maps.app.goo.gl/Abcde',
        'https://maps.app.goo.gl:4444/Abcde',
        'https://maps.app.goo.gl/path/subpath',
        'https://goo.gl/abcde',
        'http://maps.app.goo.gl/abcde',
        'https://www.google.com.evil.example/maps/place/abcde',
        'https://localhost/maps?q=1,2',
      ]) {
        final result = await resolveMapsShare(
          address,
          redirect: (_) async => fail('Unexpected network request'),
        );
        expect(result, isNull, reason: address);
        var calls = 0;
        final viaShort = await resolveMapsShare(
          'https://maps.app.goo.gl/abcde',
          redirect: (_) async {
            calls++;
            return Uri.parse(address);
          },
        );
        expect(viaShort, isNull);
        expect(calls, 1);
      }
    },
  );

  test('Limit repeated redirects and recover from network failures', () async {
    const short = 'https://maps.app.goo.gl/abcd';
    var calls = 0;
    final cycle = await resolveMapsShare(
      short,
      redirect: (uri) async {
        calls++;
        return uri;
      },
    );
    expect(cycle, isNull);
    expect(calls, 1);
    calls = 0;
    final tooMany = await resolveMapsShare(
      short,
      redirect: (_) async {
        calls++;
        return Uri.parse('$short$calls');
      },
    );
    expect(tooMany, isNull);
    expect(calls, 3);
    for (final error in [
      const SocketException('No connection'),
      TimeoutException('No response'),
    ]) {
      expect(
        await resolveMapsShare(short, redirect: (_) async => throw error),
        isNull,
      );
    }
  });

  test(
    'a selected place overrides a residual query, keeping map centres out',
    () async {
      final result = await resolveMapsShare(
        'https://www.google.de/maps/place/Hafen/@51,10,12z/data=!3d53.54!4d9.982!16s%2Fg%2F123?q=Cafe',
      );
      expect(result?.waypoint?.lat, 53.54);
      expect(result?.waypoint?.lon, 9.982);
      expect(result?.waypoint?.address, 'Hafen');
    },
  );

  test(
    'conflicting place pins cannot silently select the first coordinates',
    () async {
      final result = await resolveMapsShare(
        'https://www.google.de/maps/place/Park/data=!3d53.54!4d9.982/data=!3d52.0!4d10.0',
      );
      expect(result?.waypoint, isNull);
      expect(result?.query, 'Park');
    },
  );
}
