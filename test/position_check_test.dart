import 'package:flutter_test/flutter_test.dart';
import 'package:priobike/drive/position_check.dart';

void main() {
  test('no confidence gain claimed for identical sources or time skew', () {
    final report = {
      'status': 'duplicate',
      'phoneAge': 100,
      'phoneAccuracy': 5,
      'carAge': 100,
      'carAccuracy': 5,
      'duplicates': 1,
    };
    expect(positionSummary(report), contains('Doppelmeldung'));
    expect(positionSummary(report), isNot(contains('gemeinsame Unsicherheit')));
    expect(
      positionSummary({...report, 'status': 'time'}),
      contains('Zeitversatz'),
    );
    expect(
      positionSummary({...report, 'status': 'outlier'}),
      contains('widersprechen'),
    );
    expect(
      positionSummary({...report, 'status': 'phone', 'carAge': 2400}),
      contains('veraltet'),
    );
  });
}
