/// Модуль screens/order_detail_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';
import 'measurement_screen.dart';

/// Карточка заказа: платежи, замер, записи, материалы, история, действия и документы.
class OrderDetailScreen extends ConsumerStatefulWidget {
  final String orderId;
  const OrderDetailScreen({super.key, required this.orderId});

  @override
  ConsumerState<OrderDetailScreen> createState() => _OrderDetailScreenState();
}

/// Состояние карточки заказа: загрузка, действия, диалоги и обновление.
class _OrderDetailScreenState extends ConsumerState<OrderDetailScreen> {
  ApiResult<Map<String, dynamic>>? _result;
  String? _error;
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref.read(apiProvider).getOrder(widget.orderId);
      if (!mounted) return;
      setState(() {
        _result = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить заказ';
      });
    }
  }

  Future<void> _run(Future<Map<String, dynamic>> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final detail = await action();
      if (!mounted) return;
      setState(() {
        _result = ApiResult(detail, updatedAt: DateTime.now());
        _busy = false;
      });
    } on OfflineException {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Нет соединения с сервером', error: true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Не удалось выполнить операцию', error: true);
    }
  }



  Future<void> _runReload(Future<dynamic> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      final detail = await ref.read(apiProvider).getOrder(widget.orderId);
      if (!mounted) return;
      setState(() {
        _result = detail;
        _busy = false;
      });
    } on OfflineException {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Нет соединения с сервером', error: true);
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Не удалось выполнить операцию', error: true);
    }
  }

  Future<void> _sharePdf() async {
    try {
      final bytes =
          await ref.read(apiProvider).downloadWorkOrder(widget.orderId);
      final number = _result?.data['number']?.toString() ?? widget.orderId;
      await Printing.sharePdf(bytes: bytes, filename: 'work-order-$number.pdf');
    } catch (e) {
      if (mounted) {
        showMessage(context, 'Не удалось сформировать заказ-наряд', error: true);
      }
    }
  }

  Future<void> _openMeasurement(Map<String, dynamic> order) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => MeasurementScreen(
        orderId: widget.orderId,
        detail: order,
      ),
    ));
    if (saved == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView(label: 'Загрузка заказа…'));
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(),
        body: ErrorState(_error!, onRetry: _load),
      );
    }
    final result = _result!;
    final m = result.data;
    final user = ref.watch(authProvider).user!;
    final p = AppPalette.of(context);
    final totals = Map<String, dynamic>.from(m['totals'] as Map? ?? {});
    final perms =
        Map<String, dynamic>.from(m['permissions'] as Map? ?? {});
    final services = (m['services'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final materials = (m['materials'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final appointments = (m['appointments'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final purchase = (m['purchase_requests'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final issueRequests = (m['issue_requests'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final payments = (m['payments'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final notes = (m['notes'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final history = (m['history'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final auditEvents = (m['audit_events'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final client = m['client'] is Map
        ? Map<String, dynamic>.from(m['client'] as Map)
        : null;
    final garment = m['garment'] is Map
        ? Map<String, dynamic>.from(m['garment'] as Map)
        : null;
    final status = m['status']?.toString() ?? '';
    final isClient = user.isClient;
    final isAdmin = user.isAdmin;
    final canAction = perms['can_action'] == true;
    final canIssueMaterial = isAdmin ||
        user.hasRole('cutter') ||
        user.hasRole('seamstress');
    // Кнопка нового материала доступна только до начала работ.
    final allowNewMaterial = (user.isAdmin || user.hasRole('receiver')) &&
        const ['created', 'awaiting_payment', 'awaiting_materials',
          'awaiting_measurement'].contains(status);

    final actionButtons = <Widget>[];
    if (isClient) {
      if (perms['can_book_measurement'] == true) {
        actionButtons.add(_outlined('Записаться на замер',
            Icons.event_available_outlined, () => _bookSlot('measurement')));
      }
      if (perms['can_book_fitting'] == true) {
        actionButtons.add(_outlined('Записаться на примерку',
            Icons.event_available_outlined, () => _bookSlot('fitting')));
      }
      if (perms['can_cancel'] == true) {
        actionButtons.add(_outlined(
            'Отменить заказ', Icons.cancel_outlined, _cancelOrder,
            danger: true));
      }
    } else {
      if (perms['can_measure'] == true) {
        actionButtons.add(_outlined('Ввести замер', Icons.straighten_rounded,
            () => _openMeasurement(m)));
      }
      if (perms['can_save_parameters'] == true) {
        actionButtons.add(_outlined('Параметры услуги', Icons.tune_rounded,
            () => _openMeasurement(m)));
      }
      if (perms['can_pay_advance'] == true) {
        actionButtons.add(_outlined('Внести аванс',
            Icons.payments_outlined, () => _paymentDialog('advance')));
      }
      if (perms['can_set_final_work'] == true) {
        actionButtons.add(_outlined('Итоговая работа',
            Icons.calculate_outlined, () => _finalWorkDialog(totals)));
      }
      if (perms['can_pay_final'] == true) {
        actionButtons.add(_outlined('Остаток к оплате',
            Icons.payments_outlined, () => _paymentDialog('final')));
      }
      if (perms['can_issue'] == true) {
        actionButtons.add(_outlined(
            'Выдать заказ', Icons.assignment_turned_in_outlined, _issueOrder));
      }
      if (perms['can_book_measurement'] == true) {
        actionButtons.add(_outlined('Записать на замер',
            Icons.event_available_outlined, () => _bookSlot('measurement')));
      }
      if (perms['can_book_fitting'] == true) {
        actionButtons.add(_outlined('Записать на примерку',
            Icons.event_available_outlined, () => _bookSlot('fitting')));
      }
      if (allowNewMaterial) {
        actionButtons.add(_outlined('Новый материал',
            Icons.add_shopping_cart_rounded, _newMaterialDialog));
      }
      if (perms['can_add_note'] == true) {
        actionButtons.add(_outlined('Заметка', Icons.note_add_outlined,
            _noteDialog));
      }
      if (perms['can_manual_notify'] == true) {
        actionButtons.add(_outlined('Уведомить клиента',
            Icons.notifications_active_outlined, _notifyDialog));
      }
      if (perms['can_cancel'] == true) {
        actionButtons.add(_outlined(
            'Отменить заказ', Icons.cancel_outlined, _cancelOrder,
            danger: true));
      }
      if (isAdmin) {
        actionButtons.add(_outlined('Принудительный статус',
            Icons.build_circle_outlined, () => _forceDialog(m)));
        actionButtons.add(_outlined('Принудительный итог',
            Icons.rule_rounded, () => _forceFinalDialog(totals)));
      }
    }

    final actions = <String>{};
    if (canAction) {
      if (status == 'in_progress') {
        if (user.isAdmin || user.hasRole('cutter')) {
          actions.addAll(['cutting', 'fitting', 'quality_check', 'rework']);
        }
        if (user.isAdmin || user.hasRole('seamstress')) {
          actions.addAll(['sewing', 'rework']);
        }
      } else if (status == 'quality_check') {
        if (user.isAdmin || user.hasRole('cutter')) {
          actions.addAll(['quality_check', 'fitting', 'ready', 'rework']);
        }
      } else if (status == 'awaiting_fitting' &&
          appointments.any((a) =>
              a['kind'] == 'fitting' && a['status'] == 'completed')) {
        if (user.isAdmin || user.hasRole('cutter')) {
          actions.addAll(['quality_check', 'ready', 'rework']);
        }
        if (user.isAdmin || user.hasRole('seamstress')) {
          actions.addAll(['sewing', 'rework']);
        }
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(m['number']?.toString() ?? 'Заказ'),
        actions: [
          IconButton(
            tooltip: 'Заказ-наряд PDF',
            onPressed: _busy ? null : _sharePdf,
            icon: const Icon(Icons.picture_as_pdf_outlined),
          ),
          IconButton(
            tooltip: 'Обновить',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          children: [
            if (result.fromCache == true)
              OfflineBanner(updatedAt: result.updatedAt, onRetry: _load),
            if (_busy) const LinearProgressIndicator(minHeight: 2),
            const SizedBox(height: 4),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(m['number']?.toString() ?? '',
                            style: Theme.of(context).textTheme.titleLarge),
                      ),
                      StatusChip(status: status),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 10,
                    runSpacing: 4,
                    children: [
                      Text(
                        'Сейчас: ${m['current_action_label'] ?? '—'}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12.5,
                            color: p.ink),
                      ),
                      Text(
                        'Роль: ${m['responsible_role_label'] ?? '—'}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12.5,
                            color: p.blue),
                      ),
                      if (m['requires_measurement'] == true)
                        Text('Нужен замер',
                            style: TextStyle(
                                fontFamily: 'GolosText',
                                fontSize: 12.5,
                                color: p.muted)),
                    ],
                  ),
                  if (m['cancellation_reason'] != null &&
                      m['cancellation_reason'].toString().isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text('Причина отмены: ${m['cancellation_reason']}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12.5,
                            color: p.red)),
                  ],
                  if (client != null) ...[
                    const SizedBox(height: 10),
                    Text('Клиент: ${client['name'] ?? ''}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12.5,
                            color: p.ink)),
                    if (client['phone'] != null)
                      Text('Телефон: ${client['phone']}',
                          style: TextStyle(
                              fontFamily: 'GolosText',
                              fontSize: 12,
                              color: p.muted)),
                  ],
                  if (m['cutter_name'] != null &&
                      m['cutter_name'].toString().isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text('Закройщик: ${m['cutter_name']}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12.5,
                            color: p.muted)),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            AppCard(
              child: Column(
                children: [
                  InfoRow('Материалы', money(totals['materials_total'])),
                  InfoRow('Работа (примерно)',
                      money(totals['work_estimated'])),
                  InfoRow('Аванс', money(totals['advance_required'])),
                  InfoRow('Внесено', money(totals['paid_total'])),
                  if (totals['final_total'] != null)
                    InfoRow('Итог', money(totals['final_total']), bold: true),
                  if (totals['balance'] != null)
                    InfoRow('Остаток', money(totals['balance']), bold: true),
                ],
              ),
            ),
            if (actionButtons.isNotEmpty || actions.isNotEmpty) ...[
              const SizedBox(height: 14),
              const SectionTitle('Действия'),
              Wrap(spacing: 8, runSpacing: 8, children: [
                ...actionButtons,
                if (actions.isNotEmpty)
                  ...actions.map((a) => _outlined(
                        _actionLabel(a),
                        _actionIcon(a),
                        () => _action(a),
                        filled: a == 'ready',
                      )),
              ]),
            ],
            const SizedBox(height: 14),
            _composition(context, garment, services),
            const SizedBox(height: 14),
            _materials(context, materials, canIssueMaterial),
            const SizedBox(height: 14),
            _measurement(context, m),
            if (appointments.isNotEmpty) ...[
              const SizedBox(height: 14),
              _appointments(context, appointments, perms, user),
            ],
            if (purchase.isNotEmpty) ...[
              const SizedBox(height: 14),
              _purchaseRequests(context, purchase),
            ],
            if (issueRequests.isNotEmpty) ...[
              const SizedBox(height: 14),
              _issueRequests(context, issueRequests),
            ],
            if (payments.isNotEmpty) ...[
              const SizedBox(height: 14),
              _payments(context, payments),
            ],
            if (notes.isNotEmpty) ...[
              const SizedBox(height: 14),
              _notes(context, notes),
            ],
            if (history.isNotEmpty) ...[
              const SizedBox(height: 14),
              _history(context, history),
            ],
            if (auditEvents.isNotEmpty) ...[
              const SizedBox(height: 14),
              const SectionTitle('Полная история изменений (аудит)'),
              for (final event in auditEvents)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AuditEventCard(event: event),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _forceDialog(Map<String, dynamic> m) async {
    List<Map<String, dynamic>> employees;
    try {
      employees = await ref.read(apiProvider).getEmployees();
    } catch (e) {
      if (mounted) {
        showMessage(context,
            e is ApiError ? e.message : 'Не удалось загрузить сотрудников',
            error: true);
      }
      return;
    }
    if (!mounted) return;
    var status = m['status']?.toString() ?? 'created';
    var action = m['current_action']?.toString() ?? 'none';
    var role = m['responsible_role_code']?.toString() ?? 'receiver';
    var responsibleEmployee =
        m['responsible_employee_id']?.toString() ?? '';
    var cutter = m['cutter_id']?.toString() ?? '';
    final reason = TextEditingController();
    final employeeIds = employees.map((e) => e['id'].toString()).toSet();
    if (!employeeIds.contains(responsibleEmployee)) responsibleEmployee = '';
    if (!employeeIds.contains(cutter)) cutter = '';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Принудительное изменение'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                    'Действие обходит обычные проверки статуса, оплаты и '
                    'назначений. Оно будет сохранено в аудите с основанием.'),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: status,
                  decoration: const InputDecoration(labelText: 'Статус'),
                  items: [
                    for (final entry in statusLabels.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (v) => setLocal(() => status = v ?? status),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: action,
                  decoration: const InputDecoration(labelText: 'Текущее действие'),
                  items: [
                    for (final entry in actionLabels.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (v) => setLocal(() => action = v ?? action),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: role,
                  decoration: const InputDecoration(
                      labelText: 'Ответственная роль'),
                  items: [
                    for (final entry in roleLabels.entries)
                      DropdownMenuItem(
                          value: entry.key, child: Text(entry.value)),
                  ],
                  onChanged: (v) => setLocal(() => role = v ?? role),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: responsibleEmployee,
                  decoration: const InputDecoration(
                      labelText: 'Ответственный сотрудник'),
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Не назначен')),
                    for (final e in employees)
                      DropdownMenuItem(
                          value: e['id'].toString(),
                          child: Text(e['name']?.toString() ?? '')),
                  ],
                  onChanged: (v) => setLocal(
                      () => responsibleEmployee = v ?? ''),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: cutter,
                  decoration:
                      const InputDecoration(labelText: 'Закройщик'),
                  items: [
                    const DropdownMenuItem(
                        value: '', child: Text('Без закройщика')),
                    for (final e in employees)
                      DropdownMenuItem(
                          value: e['id'].toString(),
                          child: Text(e['name']?.toString() ?? '')),
                  ],
                  onChanged: (v) => setLocal(() => cutter = v ?? ''),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: reason,
                  maxLines: 2,
                  decoration: const InputDecoration(
                      labelText: 'Основание принудительного действия *'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
              onPressed: () {
                if (reason.text.trim().isEmpty) {
                  showMessage(context,
                      'Укажите основание принудительного действия',
                      error: true);
                  return;
                }
                Navigator.pop(ctx, {
                  'status': status,
                  'current_action': action,
                  'responsible_role_code': role,
                  'responsible_employee_id':
                      responsibleEmployee.isEmpty ? null : responsibleEmployee,
                  'cutter_id': cutter.isEmpty ? null : cutter,
                  'reason': reason.text.trim(),
                });
              },
              child: const Text('Применить'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    await _run(() => ref
        .read(apiProvider)
        .forceOrder(widget.orderId, result));
  }

  Future<void> _forceFinalDialog(Map<String, dynamic> totals) async {
    final amount = TextEditingController(
        text: totals['final_work_price'] == null
            ? ''
            : quantityText(totals['final_work_price']));
    final reason = TextEditingController();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Принудительно назначить итог'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                  'Стоимость работ может быть назначена на любом статусе и '
                  'ниже внесённого аванса. Итог = материалы + эта сумма.'),
              const SizedBox(height: 12),
              TextField(
                controller: amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Стоимость работ, ₽ *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reason,
                maxLines: 2,
                decoration: const InputDecoration(
                    labelText: 'Основание принудительного действия *'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final value = asDoubleOrNull(amount.text);
              if (value == null || value < 0) {
                showMessage(context, 'Некорректная сумма', error: true);
                return;
              }
              if (reason.text.trim().isEmpty) {
                showMessage(context,
                    'Укажите основание принудительного действия',
                    error: true);
                return;
              }
              Navigator.pop(ctx, {
                'amount': value,
                'reason': reason.text.trim(),
              });
            },
            child: const Text('Применить'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    await _run(() => ref
        .read(apiProvider)
        .forceFinal(widget.orderId, result));
  }

  Widget _outlined(String label, IconData icon, VoidCallback onTap,
      {bool danger = false, bool filled = false}) {
    final p = AppPalette.of(context);
    if (filled) {
      return FilledButton.icon(
        onPressed: _busy ? null : onTap,
        icon: Icon(icon, size: 17),
        label: Text(label),
      );
    }
    return OutlinedButton.icon(
      onPressed: _busy ? null : onTap,
      icon: Icon(icon, size: 17, color: danger ? p.red : null),
      label: Text(label,
          style: TextStyle(color: danger ? p.red : p.ink)),
      style: danger
          ? OutlinedButton.styleFrom(
              side: BorderSide(color: p.red.withValues(alpha: 0.6)))
          : null,
    );
  }

  String _actionLabel(String a) => switch (a) {
        'cutting' => 'Раскрой',
        'sewing' => 'Пошив',
        'rework' => 'Доработка',
        'fitting' => 'Примерка',
        'quality_check' => 'Проверка',
        'ready' => 'Готово',
        _ => actionLabels[a] ?? a,
      };

  IconData _actionIcon(String a) => switch (a) {
        'cutting' => Icons.content_cut_rounded,
        'sewing' => Icons.checkroom_outlined,
        'rework' => Icons.replay_rounded,
        'fitting' => Icons.accessibility_new_rounded,
        'quality_check' => Icons.fact_check_outlined,
        'ready' => Icons.verified_outlined,
        _ => Icons.play_arrow,
      };

  Widget _composition(BuildContext context, Map<String, dynamic>? garment,
      List<Map<String, dynamic>> services) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Изделие и услуги'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(garment?['name']?.toString() ?? '—',
                  style: TextStyle(
                      fontFamily: 'Bitter',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.ink)),
              if (garment?['description'] != null &&
                  garment!['description'].toString().isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(garment['description'].toString(),
                    style: TextStyle(
                        fontFamily: 'GolosText',
                        fontSize: 13,
                        color: p.muted)),
              ],
              const SizedBox(height: 10),
              if (services.isEmpty)
                Text('Дополнительных услуг нет',
                    style: TextStyle(
                        fontFamily: 'GolosText',
                        fontSize: 12.5,
                        color: p.muted))
              else
                ...services.map((s) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 5),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(s['name']?.toString() ?? '',
                                style: TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 13,
                                    color: p.ink)),
                          ),
                          Text(
                              '${quantityText(s['quantity'])} × ${money(s['estimated_price'])}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 12.5,
                                  color: p.muted)),
                        ],
                      ),
                    )),
            ],
          ),
        ),
      ],
    );
  }

  Widget _materials(BuildContext context,
      List<Map<String, dynamic>> materials, bool canIssue) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Материалы'),
        if (materials.isEmpty)
          AppCard(
            child: Text('Материалы не требуются',
                style: TextStyle(
                    fontFamily: 'GolosText', fontSize: 13, color: p.muted)),
          )
        else
          ...materials.map((m) {
            final source = m['source']?.toString();
            final available = source == 'warehouse'
                ? (asDouble(m['reserved_qty']) - asDouble(m['issued_qty']))
                : (asDouble(m['required_qty']) - asDouble(m['issued_qty']));
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(m['name']?.toString() ?? '',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink)),
                        ),
                        if (source == 'client')
                          StatusChip(
                              status: 'awaiting_measurement',
                              label: 'Клиента',
                              small: true),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Нужно ${quantityText(m['required_qty'])} ${m['unit']} · '
                      'зарезервировано ${quantityText(m['reserved_qty'])} · '
                      'выдано ${quantityText(m['issued_qty'])}'
                      '${m['unit_price'] != null ? ' · ${money(m['unit_price'])}' : ''}',
                      style: TextStyle(
                          fontFamily: 'GolosText',
                          fontSize: 11.5,
                          color: p.muted),
                    ),
                    if (canIssue && available > 0)
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _issueMaterialDialog(m, available),
                          icon: const Icon(Icons.outbox_outlined, size: 16),
                          label: const Text('Выдать'),
                        ),
                      ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _measurement(BuildContext context, Map<String, dynamic> order) {
    final p = AppPalette.of(context);
    final m = Map<String, dynamic>.from(order['measurements'] as Map? ?? {});
    final fields = (m['fields'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    if (fields.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SectionTitle(order['requires_measurement'] == true
            ? 'Замер'
            : 'Параметры услуг'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ...fields.map((f) {
                final value = f['field_type'] == 'number'
                    ? (f['value_num'] == null
                        ? '—'
                        : '${quantityText(f['value_num'])} ${f['unit'] ?? ''}')
                    : (f['value_text'] ?? '—');
                return InfoRow(
                    '${f['card_name'] ?? ''} · ${f['name']}', value);
              }),
              if ((m['note'] ?? '').toString().isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('Примечание: ${m['note']}',
                      style: TextStyle(
                          fontFamily: 'GolosText',
                          fontSize: 12,
                          color: p.muted)),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _appointments(BuildContext context,
      List<Map<String, dynamic>> appointments, Map<String, dynamic> perms,
      AuthUser user) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Записи'),
        ...appointments.map((a) {
          final booked = a['status'] == 'booked';
          final isFitting = a['kind'] == 'fitting';
          final isClient = user.isClient;
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: AppCard(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${appointmentKindLabels[a['kind']] ?? a['kind']} · ${fmtDateTimeIso(a['starts_at'])}',
                          style: TextStyle(
                              fontFamily: 'GolosText',
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: p.ink),
                        ),
                      ),
                      StatusChip(
                          status: a['status']?.toString(),
                          label: appointmentStatusLabels[
                                  a['status']?.toString()] ??
                              a['status']?.toString(),
                          small: true),
                    ],
                  ),
                  if (a['cutter_name'] != null &&
                      a['cutter_name'].toString().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('Закройщик: ${a['cutter_name']}',
                          style: TextStyle(
                              fontFamily: 'GolosText',
                              fontSize: 12,
                              color: p.muted)),
                    ),
                  if (booked) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 4,
                      children: [
                        if (perms['can_reschedule'] == true)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _rescheduleDialog(a['id'].toString()),
                            child: const Text('Перенести'),
                          ),
                        if (isFitting &&
                            perms['can_complete_fitting'] == true)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _run(() => ref
                                    .read(apiProvider)
                                    .completeAppointment(a['id'].toString())),
                            child: const Text('Завершить примерку'),
                          ),
                        if (perms['can_no_show'] == true)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _confirmNoShow(a['id'].toString()),
                            child: const Text('Неявка'),
                          ),
                        if (perms['can_cancel_appointment'] == true)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _cancelAppointment(
                                    a['id'].toString(), isClient),
                            child: Text(isClient ? 'Отменить' : 'Отменить запись'),
                          ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _purchaseRequests(BuildContext context,
      List<Map<String, dynamic>> items) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Закупки'),
        ...items.map((r) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${r['material']} · ${quantityText(r['quantity'])} ${r['unit']}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink)),
                          if (r['supplier'] != null &&
                              r['supplier'].toString().isNotEmpty)
                            Text('Поставщик: ${r['supplier']}',
                                style: TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 11.5,
                                    color: p.muted)),
                          if (r['unit_price'] != null)
                            Text('Цена: ${money(r['unit_price'])}',
                                style: TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 11.5,
                                    color: p.muted)),
                        ],
                      ),
                    ),
                    StatusChip(
                        status: r['status']?.toString(),
                        label: purchaseStatusLabels[r['status']?.toString()] ??
                            r['status']?.toString(),
                        small: true),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _issueRequests(
      BuildContext context, List<Map<String, dynamic>> items) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Заявки на выдачу'),
        ...items.map((r) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${r['material']} · ${quantityText(r['quantity'])} ${r['unit']}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink)),
                          Text('Получатель: ${r['recipient_name']}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 11.5,
                                  color: p.muted)),
                        ],
                      ),
                    ),
                    StatusChip(
                        status: r['status']?.toString(),
                        label: issueStatusLabels[r['status']?.toString()] ??
                            r['status']?.toString(),
                        small: true),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _payments(
      BuildContext context, List<Map<String, dynamic>> items) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Оплаты'),
        ...items.map((pay) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${paymentKindLabels[pay['kind']] ?? pay['kind']} · ${money(pay['amount'])}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink)),
                          Text(
                              '${paymentMethodLabels[pay['method']] ?? pay['method']} · ${fmtDateTimeIso(pay['paid_at'])}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 11.5,
                                  color: p.muted)),
                        ],
                      ),
                    ),
                    if (pay['accepted_by_name'] != null)
                      Text(pay['accepted_by_name'].toString(),
                          style: TextStyle(
                              fontFamily: 'GolosText',
                              fontSize: 11.5,
                              color: p.muted)),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _notes(BuildContext context, List<Map<String, dynamic>> items) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('Заметки'),
        ...items.map((n) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                        '${n['type_label']} · ${fmtDateTimeIso(n['created_at'])}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 11.5,
                            color: p.muted)),
                    const SizedBox(height: 4),
                    Text(n['text']?.toString() ?? '',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 13,
                            color: p.ink)),
                    if (n['author_name'] != null &&
                        n['author_name'].toString().isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(n['author_name'].toString(),
                            style: TextStyle(
                                fontFamily: 'GolosText',
                                fontSize: 11.5,
                                color: p.muted)),
                      ),
                  ],
                ),
              ),
            )),
      ],
    );
  }

  Widget _history(
      BuildContext context, List<Map<String, dynamic>> items) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SectionTitle('История'),
        AppCard(
          padding: const EdgeInsets.fromLTRB(14, 5, 14, 5),
          child: Column(
            children: items.map((h) {
              final role = h['role_label'] ?? h['role_code'] ?? '';
              final emp = h['employee_name']?.toString();
              final action = h['action_label'];
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      margin: const EdgeInsets.only(top: 5, right: 9),
                      decoration: BoxDecoration(
                          color: statusColor(
                              context, h['to_status']?.toString()),
                          shape: BoxShape.circle),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                              '${statusLabels[h['to_status']] ?? h['to_status']}${action != null ? ' · $action' : ''}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink)),
                          const SizedBox(height: 2),
                          Text(
                              '$role${emp != null && emp.isNotEmpty ? ' · $emp' : ''} · ${fmtDateTimeIso(h['created_at'])}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 11,
                                  color: p.muted)),
                          if ((h['comment'] ?? '').toString().isNotEmpty)
                            Text(h['comment'].toString(),
                                style: TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 11.5,
                                    color: p.ink)),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------- actions
  Future<void> _action(String action) async {
    if (action == 'ready') {
      final ok = await showConfirm(
        context,
        title: 'Поставить готовность?',
        message: 'Заказ перейдёт в статус «Готов к выдаче». '
            'После этого его можно будет выдать клиенту.',
      );
      if (!ok || !mounted) return;
    }
    await _run(() => ref.read(apiProvider).orderAction(widget.orderId, action));
  }

  Future<void> _paymentDialog(String kind) async {
    final order = _result!.data;
    final totals = Map<String, dynamic>.from(order['totals'] as Map? ?? {});
    final amount = kind == 'advance'
        ? asDouble(totals['advance_required'])
        : asDouble(totals['balance']);
    if (amount <= 0) {
      showMessage(context, 'Сумма платежа не определена', error: true);
      return;
    }
    String method = 'cash';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(paymentKindLabels[kind] ?? kind),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: TextEditingController(text: money(amount)),
                readOnly: true,
                decoration: const InputDecoration(labelText: 'Сумма'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: method,
                decoration: const InputDecoration(labelText: 'Способ оплаты'),
                items: paymentMethodLabels.entries
                    .map((e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ))
                    .toList(),
                onChanged: (v) => setLocal(() => method = v ?? 'cash'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'amount': amount,
                'method': method,
              }),
              child: const Text('Оплатить'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    await _run(() => ref.read(apiProvider).registerPayment(
          widget.orderId,
          kind,
          asDouble(result['amount']),
          result['method'].toString(),
          kind == 'advance' ? 'Аванс по заказу' : 'Остаток по заказу',
        ));
  }

  Future<void> _finalWorkDialog(Map<String, dynamic> totals) async {
    double? current = asDoubleOrNull(totals['final_work_price']);
    final result = await showDialog<double>(
      context: context,
      builder: (ctx) {
        final c = TextEditingController(
            text: current == null ? '' : quantityText(current));
        return AlertDialog(
          title: const Text('Итоговая стоимость работ'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Материалы уже учтены в общей стоимости. '
                  'Итог не может быть меньше внесённого аванса.'),
              const SizedBox(height: 12),
              TextField(
                controller: c,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Стоимость работ, ₽'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, asDoubleOrNull(c.text)),
                child: const Text('Сохранить')),
          ],
        );
      },
    );
    if (result == null || !mounted) return;
    await _run(() =>
        ref.read(apiProvider).setFinalWork(widget.orderId, result));
  }

  Future<void> _issueOrder() async {
    final ok = await showConfirm(
      context,
      title: 'Выдать заказ?',
      message: 'Заказ перейдёт в финальный статус «Выдан». '
          'Отменить после этого нельзя.',
    );
    if (!ok || !mounted) return;
    await _run(() => ref.read(apiProvider).issueOrder(widget.orderId));
  }

  Future<void> _cancelOrder() async {
    final order = _result!.data;
    final isClient = ref.read(authProvider).user?.isClient == true;
    final reason = await promptText(
      context,
      title: 'Причина отмены',
      hint: isClient
          ? 'Причина (необязательно)'
          : 'Причина отмены',
      maxLines: 2,
    );
    if (reason == null || !mounted) return;
    if (!isClient && reason.trim().isEmpty) {
      showMessage(context, 'Укажите причину отмены', error: true);
      return;
    }
    final ok = await showConfirm(
      context,
      title: 'Отменить заказ?',
      message: 'Заказ ${order['number']} будет отменён. '
          'Аванс и закупленные материалы остаются у ателье.',
      confirmLabel: 'Отменить заказ',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(() =>
        ref.read(apiProvider).cancelOrder(widget.orderId, reason.trim()));
  }

  Future<void> _noteDialog() async {
    String type = 'internal';
    final text = TextEditingController();
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Добавить заметку'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: type,
                decoration: const InputDecoration(labelText: 'Тип'),
                items: noteTypeLabels.entries
                    .map((e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(e.value),
                        ))
                    .toList(),
                onChanged: (v) => setLocal(() => type = v ?? 'internal'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: text,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Текст заметки',
                  alignLabelWithHint: true,
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, {
                      'type': type,
                      'text': text.text.trim(),
                    }),
                child: const Text('Добавить')),
          ],
        ),
      ),
    );
    if (result == null || (result['text'] ?? '').isEmpty || !mounted) return;
    await _run(() => ref.read(apiProvider).addNote(
        widget.orderId, result['type']!, result['text']!));
  }

  Future<void> _notifyDialog() async {
    final text = await promptText(
      context,
      title: 'Уведомить клиента',
      hint: 'Текст сообщения',
      maxLines: 4,
    );
    if (text == null || text.isEmpty || !mounted) return;
    await _run(
        () => ref.read(apiProvider).manualNotify(widget.orderId, text));
  }

  Future<void> _newMaterialDialog() async {
    final name = TextEditingController();
    final unit = TextEditingController(text: 'м');
    final qty = TextEditingController();
    final supplier = TextEditingController();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новый материал'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Наименование'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: unit,
                decoration: const InputDecoration(labelText: 'Единица'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: qty,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Количество'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: supplier,
                decoration: const InputDecoration(labelText: 'Поставщик'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, {
              'name': name.text.trim(),
              'unit': unit.text.trim(),
              'quantity': asDoubleOrNull(qty.text),
              'supplier': supplier.text.trim(),
            }),
            child: const Text('Создать заявку'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    if ((result['name'] ?? '').toString().isEmpty ||
        (result['quantity'] ?? 0) <= 0) {
      showMessage(context, 'Укажите материал и количество', error: true);
      return;
    }
    await _runReload(() => ref.read(apiProvider).createNewMaterialRequest({
          'order_id': widget.orderId,
          ...result,
        }));
  }

  Future<void> _issueMaterialDialog(
      Map<String, dynamic> material, double available) async {
    final user = ref.read(authProvider).user!;
    List<Map<String, dynamic>> staff;
    try {
      staff = await ref.read(apiProvider).getStaff();
    } on OfflineException {
      if (mounted) {
        showMessage(context, 'Нет соединения с сервером', error: true);
      }
      return;
    } on ApiError catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
      return;
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Не удалось загрузить сотрудников', error: true);
      }
      return;
    }
    if (!mounted) return;
    final recipients = staff
        .where((s) =>
            (s['roles'] as List? ?? []).any((r) =>
                ['cutter', 'seamstress', 'admin'].contains(r.toString())) ||
            s['id'] == user.employeeId)
        .toList();
    if (recipients.isEmpty) {
      showMessage(context, 'Нет доступных получателей', error: true);
      return;
    }
    String employeeId = recipients.any((e) => e['id'] == user.employeeId)
        ? user.employeeId!
        : recipients.first['id'].toString();
    final qty = TextEditingController(text: quantityText(available));
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Заявка на выдачу'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                  '${material['name']} · доступно ${quantityText(available)} ${material['unit']}'),
              const SizedBox(height: 12),
              TextField(
                controller: qty,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Количество'),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: employeeId,
                decoration: const InputDecoration(labelText: 'Получатель'),
                items: recipients
                    .map((e) => DropdownMenuItem(
                          value: e['id'].toString(),
                          child: Text(e['name'].toString()),
                        ))
                    .toList(),
                onChanged: (v) => setLocal(() => employeeId = v ?? employeeId),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'order_material_id': material['id'],
                'quantity': asDoubleOrNull(qty.text),
                'employee_id': employeeId,
              }),
              child: const Text('Создать заявку'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    if ((result['quantity'] ?? 0) <= 0) {
      showMessage(context, 'Укажите количество', error: true);
      return;
    }
    await _runReload(() => ref.read(apiProvider).createIssueRequest({
          'order_id': widget.orderId,
          ...result,
        }));
  }

  Future<void> _bookSlot(String kind) async {
    List<Map<String, dynamic>> slots;
    try {
      slots = await ref.read(apiProvider).getSlots(widget.orderId, kind);
    } on OfflineException {
      if (mounted) {
        showMessage(context, 'Нет соединения с сервером', error: true);
      }
      return;
    } on ApiError catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
      return;
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Не удалось загрузить слоты', error: true);
      }
      return;
    }
    if (!mounted) return;
    if (slots.isEmpty) {
      showMessage(context, 'Свободных слотов нет', error: true);
      return;
    }
    final slotId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SlotSheet(slots: slots),
    );
    if (slotId == null || !mounted) return;
    await _run(() => ref.read(apiProvider).bookAppointment({
          'order_id': widget.orderId,
          'slot_id': slotId,
          'kind': kind,
        }));
  }

  Future<void> _rescheduleDialog(String appointmentId) async {
    final order = _result!.data;
    final appointments = (order['appointments'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .where((a) => a['id'] == appointmentId)
        .toList();
    if (appointments.isEmpty) return;
    final appointment = appointments.first;
    final kind = appointment['kind'].toString();
    List<Map<String, dynamic>> slots;
    try {
      slots = await ref.read(apiProvider).getSlots(widget.orderId, kind);
    } on OfflineException {
      if (mounted) {
        showMessage(context, 'Нет соединения с сервером', error: true);
      }
      return;
    } on ApiError catch (e) {
      if (mounted) showMessage(context, e.message, error: true);
      return;
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Не удалось загрузить слоты', error: true);
      }
      return;
    }
    if (!mounted) return;
    if (slots.isEmpty) {
      showMessage(context, 'Свободных слотов нет', error: true);
      return;
    }
    final slotId = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => _SlotSheet(slots: slots),
    );
    if (slotId == null || !mounted) return;
    await _run(() => ref.read(apiProvider).rescheduleAppointment(
          appointmentId,
          slotId,
        ));
  }

  Future<void> _cancelAppointment(String appointmentId, bool isClient) async {
    bool unavailable = false;
    if (!isClient) {
      final p = AppPalette.of(context);
      final selected = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Отменить запись?'),
          content: Text('Слот можно освободить для другого клиента или '
              'пометить недоступным.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Освободить'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.red),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Недоступен'),
            ),
          ],
        ),
      );
      if (selected == null || !mounted) return;
      unavailable = selected;
    } else {
      final ok = await showConfirm(
        context,
        title: 'Отменить запись?',
        message: 'Слот освободится. Вы сможете записаться на другое время.',
        confirmLabel: 'Отменить',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    await _run(() => ref
        .read(apiProvider)
        .cancelAppointment(appointmentId, slotUnavailable: unavailable));
  }

  Future<void> _confirmNoShow(String appointmentId) async {
    final ok = await showConfirm(
      context,
      title: 'Отметить неявку?',
      message: 'Клиент не пришёл. Слот освободится, заказ останется '
          'в ожидании новой записи.',
      confirmLabel: 'Отметить неявку',
      destructive: true,
    );
    if (!ok || !mounted) return;
    await _run(
        () => ref.read(apiProvider).noShowAppointment(appointmentId));
  }
}

/// Модальное окно выбора свободного слота для записи или переноса.
class _SlotSheet extends StatelessWidget {
  final List<Map<String, dynamic>> slots;
  const _SlotSheet({required this.slots});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Выберите время',
                style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: slots.length,
                separatorBuilder: (_, __) => const SizedBox(height: 6),
                itemBuilder: (ctx, i) {
                  final s = slots[i];
                  final cutter = s['cutter_name'];
                  return AppCard(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 12),
                    onTap: () =>
                        Navigator.of(ctx).pop(s['id'].toString()),
                    child: Row(
                      children: [
                        Icon(Icons.event_available_outlined, size: 18),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(fmtDateTimeIso(s['starts_at']),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600)),
                              if (cutter != null &&
                                  cutter.toString().isNotEmpty)
                                Text(cutter.toString(),
                                    style: Theme.of(ctx)
                                        .textTheme
                                        .bodySmall),
                            ],
                          ),
                        ),
                        const Icon(Icons.chevron_right_rounded),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
