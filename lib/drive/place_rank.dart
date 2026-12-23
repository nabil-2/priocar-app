import 'dart:math' as math;

import 'package:latlong2/latlong.dart' show DistanceHaversine, LatLng;

import 'route.dart' show Place;

final _word = RegExp(r'\p{L}+|[0-9]+', unicode: true);
final _mark = RegExp(r'[\u0300-\u036f]');
final _number = RegExp(r'^[0-9]');
final _postcode = RegExp(r'^[0-9]{5}$');
const _accented = 'àáâãåèéëêìíîïòóôõùúûçñ';
final _accent = RegExp('[$_accented]');
const _folded = 'aaaaaeeeeiiiioooouuucn';

/// Keep the transliterated spelling for duplicate detection. Only use looser
/// umlaut folding when comparing words, so Neue and Neu stay distinct.
List<String> _tokens(String input) {
  final folded = input
      .toLowerCase()
      .replaceAll('a\u0308', 'ä')
      .replaceAll('o\u0308', 'ö')
      .replaceAll('u\u0308', 'ü')
      .replaceAll(_mark, '')
      .replaceAll('ß', 'ss')
      .replaceAll('ä', 'ae')
      .replaceAll('ö', 'oe')
      .replaceAll('ü', 'ue')
      .replaceAllMapped(_accent, (m) => _folded[_accented.indexOf(m[0]!)]);
  final words = <String>[];
  for (final m in _word.allMatches(folded)) {
    var word = m[0]!;
    if (word == 'hbf') word = 'hauptbahnhof';
    if (word == 'st') word = 'sankt';
    if (word.endsWith('str')) word += 'asse';
    if (words.isNotEmpty &&
        !_number.hasMatch(words.last) &&
        word == 'strasse') {
      words.last += word;
    } else if (words.isNotEmpty &&
        _number.hasMatch(words.last) &&
        !_postcode.hasMatch(words.last) &&
        word.length == 1 &&
        !_number.hasMatch(word)) {
      words.last += word;
    } else {
      words.add(word);
    }
  }
  return words;
}

String _plain(String word) =>
    word.replaceAll('ae', 'a').replaceAll('oe', 'o').replaceAll('ue', 'u');

// One insertion, deletion, substitution or adjacent transposition. Avoid a
// full edit-distance matrix for every pair of words on the UI isolate.
bool _typo(String a, String b) {
  if (a.length < 4 || b.length < 4 || (a.length - b.length).abs() > 1) {
    return false;
  }
  if (a.length > b.length) return _typo(b, a);
  var i = 0;
  while (i < a.length && a.codeUnitAt(i) == b.codeUnitAt(i)) {
    i++;
  }
  if (i == a.length) return true;
  if (a.length != b.length) return a.substring(i) == b.substring(i + 1);
  return a.substring(i + 1) == b.substring(i + 1) ||
      i + 1 < a.length &&
          a[i] == b[i + 1] &&
          a[i + 1] == b[i] &&
          a.substring(i + 2) == b.substring(i + 2);
}

int _match(String term, String word) {
  if (term == word) return 14;
  if (_number.hasMatch(term) || _number.hasMatch(word)) return 0;
  final a = _plain(term), b = _plain(word);
  if (a == b) return 13;
  if (a.length >= 2 && b.startsWith(a)) return 9;
  if (_typo(a, b)) return 8;
  if (a.length >= 3 && b.contains(a)) return 6;
  return 0;
}

int _numeric(String term, List<String> numbers) {
  if (numbers.contains(term)) return 20;
  // A missing house number is a useful street fallback. An explicitly
  // different number is worse. Never fuzzy-match 12 to 120 or 12045.
  final postal = _postcode.hasMatch(term);
  var score = 0;
  for (final n in numbers) {
    if (_postcode.hasMatch(n) != postal) continue;
    if (!postal &&
        (n.length - term.length).abs() == 1 &&
        (n.startsWith(term) || term.startsWith(n))) {
      final longer = n.length > term.length ? n : term;
      if (!_number.hasMatch(longer[longer.length - 1])) return 7;
    }
    score = -6;
  }
  return score;
}

int _relevance(List<String> terms, List<List<String>> fields) {
  final words = fields.expand((part) => part).toList();
  final numbers = words.where(_number.hasMatch).toList();
  final title = fields.first;
  final compounds = <String>{
    for (final field in fields)
      for (var i = 1; i < field.length; i++)
        if (!_number.hasMatch(field[i - 1]) && !_number.hasMatch(field[i]))
          field[i - 1] + field[i],
  };
  var score = 0;
  for (final term in terms) {
    if (_number.hasMatch(term)) {
      score += _numeric(term, numbers);
      continue;
    }
    var best = 0;
    for (final word in words) {
      best = math.max(best, _match(term, word));
      if (best == 14) break;
    }
    if (best < 13 && compounds.contains(term)) best = 13;
    score += best;
  }
  // Photon typically ends an address with “postcode city”, or just
  // “city”. Reward a complete locality alongside the requested street/POI,
  // even when a nearby name happens to contain the same city word.
  final phrase = _plain(terms.join(' '));
  final query = ' $phrase ';
  final locality =
      fields.length > 1 &&
      fields.skip(1).any((field) {
        final city = field.where((word) => !_postcode.hasMatch(word)).toList();
        if (city.isEmpty ||
            city.length >= terms.length ||
            city.any(_number.hasMatch)) {
          return false;
        }
        return query.contains(' ${_plain(city.join(' '))} ');
      });
  if (locality) score += 11;
  if (_plain(title.join(' ')) == phrase) {
    score += terms.length == 1 ? 10 : 4;
  } else if (fields.any((part) => _plain(part.join(' ')) == phrase)) {
    score += 3;
  } else if (title.isNotEmpty && _match(terms.first, title.first) >= 9) {
    score += 2;
  }
  return score;
}

const _distance = DistanceHaversine(roundResult: false);

/// Rank the current response only. A bounded proximity bonus breaks close
/// matches, while unrecognised aliases keep their upstream order.
List<Place> rankPlaces(String query, LatLng? origin, List<Place> candidates) {
  if (candidates.length < 2) return candidates;
  final terms = _tokens(query).take(20).toList();
  if (terms.isEmpty) return candidates;
  final located =
      origin != null &&
      origin.latitude.abs() <= 90 &&
      origin.longitude.abs() <= 180;
  final ranked = <({int index, double score, String key, String? postal})>[];
  for (final (index, place) in candidates.indexed) {
    final fields = place.name.split(',').map(_tokens).toList();
    var score = _relevance(terms, fields).toDouble();
    // Providers append a category in parentheses to a primary name. Keep
    // this match ahead of hotels and businesses at the same address.
    final qualifier = place.name.split(',').first.indexOf(' (');
    if (qualifier > 0) {
      final main = _tokens(place.name.substring(0, qualifier));
      if (_plain(main.join(' ')) == _plain(terms.join(' '))) {
        score += terms.length == 1 ? 7 : 4;
      }
    }
    if (score > 0 && located) {
      final meters = _distance(origin, place.point);
      // Distinguish the correct metropolitan area from a namesake thousands
      // of kilometres away. An explicit city, postcode or number still wins.
      if (meters.isFinite) {
        score += 3 / (1 + meters / 4000) + 3 / (1 + meters / 60000);
      }
    }
    final words = fields.expand((part) => part);
    ranked.add((
      index: index,
      score: score,
      key: words.where((word) => !_postcode.hasMatch(word)).join(' '),
      postal: words.where(_postcode.hasMatch).firstOrNull,
    ));
  }
  ranked.sort((a, b) {
    final order = b.score.compareTo(a.score);
    return order != 0 ? order : a.index.compareTo(b.index);
  });
  // Two providers may omit a postcode on one copy of the same address.
  // Never merge distinct known postcodes, house suffixes or distant branches.
  final seen = <String, List<(LatLng, String?)>>{};
  final result = <Place>[];
  for (final item in ranked) {
    final place = candidates[item.index];
    final points = seen[item.key] ??= [];
    final duplicate = points.indexWhere(
      (p) =>
          item.key.isNotEmpty &&
          (item.postal == null || p.$2 == null || p.$2 == item.postal) &&
          _distance(p.$1, place.point) < 40,
    );
    if (duplicate >= 0) {
      final previous = points[duplicate];
      points[duplicate] = (previous.$1, previous.$2 ?? item.postal);
      continue;
    }
    points.add((place.point, item.postal));
    result.add(place);
  }
  return List.unmodifiable(result);
}
