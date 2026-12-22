import 'package:atelier_app/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('форматирование сумм', () {
    expect(money(6500), '6 500 ₽');
    expect(money(7625.5), '7 625,50 ₽');
  });

  test('статусы и действия имеют русские названия', () {
    expect(statusLabels['in_progress'], 'В работе');
    expect(statusLabels['awaiting_measurement'], 'Ожидает записи на замер');
    expect(actionLabels['quality_check'], 'Проверка');
    expect(roleLabels['storekeeper'], 'Кладовщик');
  });

  test('телефон нормализуется к +7', () {
    expect(phoneNormalize('8 999 000-00-01'), '+79990000001');
    expect(phoneNormalize('+7 (999) 000-00-01'), '+79990000001');
  });
}
