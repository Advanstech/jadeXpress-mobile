import 'package:flutter_test/flutter_test.dart';
import 'package:jadexpress_mobile/features/management/detail_sheets.dart';

void main() {
  group('expenseRecorderName', () {
    test('uses the flattened name the expense list sends', () {
      expect(
        expenseRecorderName({
          'staffName': 'Hanson Peprah',
          'loggedBy': {'id': 'x', 'name': 'Something Else'},
        }),
        'Hanson Peprah',
      );
    });

    test('falls back to loggedBy, then to the embedded brief', () {
      expect(
        expenseRecorderName({
          'loggedBy': {'id': 'x', 'name': 'Suweiba'},
          'recordedBy': {'firstName': 'A', 'lastName': 'B'},
        }),
        'Suweiba',
      );
      expect(
        expenseRecorderName({
          'recordedBy': {'firstName': 'Munzurat', 'lastName': 'Ade'},
        }),
        'Munzurat Ade',
      );
    });

    test('is blank rather than the word null when nobody is named', () {
      expect(expenseRecorderName({'id': 'e1'}), '');
      expect(expenseRecorderName({'recordedBy': null}), '');
      expect(expenseRecorderName({'staffName': '   '}), '');
    });
  });
}
