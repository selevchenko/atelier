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

  test('время API в UTC показывается по Москве', () {
    final t = DateTime.utc(2026, 12, 24, 9, 5);
    expect(toMsk(t).hour, 12);
    expect(fmtDateTime(t), '24.12.2026 12:05');
    expect(fmtDateTimeIso('2026-12-24T09:05:00.000Z'), '24.12.2026 12:05');
    expect(fmtDateTime(null), '—');
  });

  test('календарные даты не пересчитываются как моменты времени', () {
    expect(fmtDateIso('2026-12-24'), '24.12.2026');
    expect(dateIso(DateTime(2026, 12, 24)), '2026-12-24');
    expect(asDate('2026-12-24T09:05:00Z')!.toUtc().hour, 9);
  });

  test('количества и числа разбираются из JSON', () {
    expect(asDouble('12,5'), 12.5);
    expect(asDoubleOrNull(''), null);
    expect(asInt('42'), 42);
    expect(quantityText(2.0), '2');
    expect(quantityText(2.5), '2,5');
    expect(quantityText(0.125), '0,125');
  });

  test('все статусы заказа имеют подписи', () {
    for (final code in [
      'created',
      'awaiting_payment',
      'awaiting_materials',
      'awaiting_measurement',
      'in_progress',
      'awaiting_fitting',
      'quality_check',
      'ready',
      'issued',
      'cancelled',
    ]) {
      expect(statusLabels[code], isNotEmpty, reason: code);
    }
  });

  test('все действия заказа имеют подписи', () {
    for (final code in [
      'none',
      'measurement',
      'cutting',
      'sewing',
      'rework',
      'fitting',
      'quality_check',
    ]) {
      expect(actionLabels[code], isNotEmpty, reason: code);
    }
  });

  test('diff аудита показывает только изменённые поля', () {
    final rows = auditDiffRows({
      'old': {'phone': '+79990000001', 'name': 'Иван', 'same': 1},
      'new': {'phone': '+79990000077', 'name': 'Иван', 'same': 1},
    });
    expect(rows, hasLength(1));
    expect(rows.first['field'], 'phone');
    expect(rows.first['old'], '+79990000001');
    expect(rows.first['new'], '+79990000077');
    expect(auditValueText(true), 'да');
    expect(auditValueText(null), '—');
  });

  test('пустой diff аудита безопасен', () {
    expect(auditDiffRows(null), isEmpty);
    expect(auditDiffRows({'old': null, 'new': null}), isEmpty);
  });

  test('телефон без номера страны остаётся нормализованным', () {
    expect(phoneNormalize('+7 999 000 00 01'), '+79990000001');
    expect(phoneNormalize('8(999)0000001'), '+79990000001');
  });
}
