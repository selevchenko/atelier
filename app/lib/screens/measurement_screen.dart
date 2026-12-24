/// Модуль screens/measurement_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';

/// Экран замера: значения полей карточки, примечание и сохранение.
class MeasurementScreen extends ConsumerStatefulWidget {
  final String orderId;
  final Map<String, dynamic> detail;
  const MeasurementScreen(
      {super.key, required this.orderId, required this.detail});

  @override
  ConsumerState<MeasurementScreen> createState() => _MeasurementScreenState();
}

/// Состояние замера: поля, обязательность, ошибки и сохранение.
class _MeasurementScreenState extends ConsumerState<MeasurementScreen> {
  final Map<String, TextEditingController> _controllers = {};
  final _note = TextEditingController();
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final fields = _fields;
    for (final f in fields) {
      final id = f['id'].toString();
      final type = f['field_type']?.toString();
      final initial = type == 'number'
          ? (f['value_num'] == null ? '' : quantityText(f['value_num']))
          : (f['value_text']?.toString() ?? '');
      _controllers[id] = TextEditingController(text: initial);
    }
    final m = widget.detail['measurements'];
    if (m is Map && m['note'] != null) {
      _note.text = m['note'].toString();
    }
  }

  List<Map<String, dynamic>> get _fields {
    final m = widget.detail['measurements'];
    if (m is! Map) return const [];
    return (m['fields'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final values = <String, dynamic>{};
    for (final f in _fields) {
      final id = f['id'].toString();
      final text = _controllers[id]?.text.trim() ?? '';
      if (f['field_type'] == 'number') {
        values[id] = {
          'value_num': text.isEmpty ? null : asDoubleOrNull(text),
        };
      } else {
        values[id] = {
          'value_text': text.isEmpty ? null : text,
        };
      }
    }
    setState(() => _loading = true);
    try {
      await ref.read(apiProvider).saveMeasurements(
            widget.orderId,
            values,
            note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      showMessage(
          context, e is ApiError ? e.message : 'Не удалось сохранить замер',
          error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final fields = _fields;
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final f in fields) {
      groups.putIfAbsent(f['card_name']?.toString() ?? '', () => []).add(f);
    }
    final requires = widget.detail['requires_measurement'] == true;
    return Scaffold(
      appBar: AppBar(title: Text(requires ? 'Замер' : 'Параметры заказа')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          Text(
            requires
                ? 'Заполните обязательные поля. После сохранения заказ перейдёт в работу, запись на замер будет завершена.'
                : 'Для заказа без замера укажите параметры услуг. Отдельная запись на замер не создаётся.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
          ),
          const SizedBox(height: 14),
          if (fields.isEmpty)
            const EmptyState(
              title: 'Полей нет',
              subtitle: 'Для выбранных карточек шаблон замера не задан',
            )
          else
            ...groups.entries.map((g) => Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (g.key.isNotEmpty) ...[
                        SectionTitle(g.key),
                      ],
                      ...g.value.map((f) {
                        final id = f['id'].toString();
                        final type = f['field_type']?.toString();
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: TextField(
                            controller: _controllers[id],
                            keyboardType: type == 'number'
                                ? const TextInputType.numberWithOptions(decimal: true)
                                : TextInputType.text,
                            decoration: InputDecoration(
                              labelText:
                                  '${f['name']}${f['required'] == true ? ' *' : ''}${(f['unit'] ?? '').toString().isNotEmpty ? ', ${f['unit']}' : ''}',
                              hintText: f['hint']?.toString(),
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                )),
          const SizedBox(height: 8),
          TextField(
            controller: _note,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: 'Примечание к замеру',
              alignLabelWithHint: true,
            ),
          ),
          const SizedBox(height: 18),
          PrimaryButton(
            label: requires ? 'Сохранить замер' : 'Сохранить параметры',
            onPressed: _save,
            loading: _loading,
          ),
        ],
      ),
    );
  }
}
