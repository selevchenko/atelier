/// Модуль screens/new_order_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';
import 'admin_screens.dart';
import 'order_detail_screen.dart';

/// Экран создания заказа: клиент, изделие, услуги, материалы и закройщик.
class NewOrderScreen extends ConsumerStatefulWidget {
  const NewOrderScreen({super.key});

  @override
  ConsumerState<NewOrderScreen> createState() => _NewOrderScreenState();
}

/// Состояние нового заказа: справочники, расчёт и отправка.
class _NewOrderScreenState extends ConsumerState<NewOrderScreen> {
  List<Map<String, dynamic>> _clients = [];
  List<Map<String, dynamic>> _cards = [];
  List<Map<String, dynamic>> _staff = [];
  String? _clientId;
  String? _garmentCardId;
  String? _cutterId;
  bool _repair = false;
  final _repairName = TextEditingController();
  final _repairDescription = TextEditingController();
  final Set<String> _services = {};
  final List<Map<String, dynamic>> _extras = [];
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _repairName.dispose();
    _repairDescription.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        ref.read(apiProvider).getClients(),
        ref.read(apiProvider).getCatalog().then((r) => r.data),
        ref.read(apiProvider).getStaff(),
      ]);
      if (!mounted) return;
      final clients = results[0]
          .where((c) => c['activated'] == true && c['account_active'] != false)
          .toList();
      final cards = results[1];
      final staff = results[2]
          .where((s) =>
              (s['roles'] as List? ?? []).contains('cutter'))
          .toList();
      setState(() {
        _clients = clients;
        _cards = cards;
        _staff = staff;
        if (_clientId != null && !_clients.any((c) => c['id'] == _clientId)) {
          _clientId = null;
        }
        if (_garmentCardId != null &&
            !_cards.any((c) => c['id'] == _garmentCardId)) {
          _garmentCardId = null;
        }
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить данные';
      });
    }
  }

  Future<void> _addExtra() async {
    final name = TextEditingController();
    final unit = TextEditingController(text: 'м');
    final qty = TextEditingController();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Материал клиента'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Наименование')),
            const SizedBox(height: 8),
            TextField(
                controller: unit,
                decoration: const InputDecoration(labelText: 'Единица')),
            const SizedBox(height: 8),
            TextField(
                controller: qty,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Количество')),
          ],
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
                  }),
              child: const Text('Добавить')),
        ],
      ),
    );
    if (result == null || !mounted) return;
    final q = result['quantity'] as double?;
    if ((result['name'] as String).isEmpty ||
        (result['unit'] as String).isEmpty ||
        q == null ||
        q <= 0) {
      showMessage(context, 'Укажите материал, единицу и количество', error: true);
      return;
    }
    setState(() => _extras.add(result));
  }

  Future<void> _submit() async {
    if (_clientId == null) {
      showMessage(context, 'Выберите активированного клиента', error: true);
      return;
    }
    if (!_repair && _garmentCardId == null) {
      showMessage(context, 'Выберите изделие или переключите на ремонт',
          error: true);
      return;
    }
    if (_repair && _repairName.text.trim().isEmpty) {
      showMessage(context, 'Укажите наименование вещи клиента', error: true);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final body = {
        'client_id': _clientId,
        'cutter_id': _cutterId,
        if (_repair) 'repair_name': _repairName.text.trim(),
        if (_repair)
          'repair_description': _repairDescription.text.trim(),
        if (!_repair) 'garment_card_id': _garmentCardId,
        'services': _services
            .map((id) => {'card_id': id, 'quantity': 1})
            .toList(),
        'extra_materials': _extras
            .map((e) => {
                  'name': e['name'],
                  'unit': e['unit'],
                  'quantity': e['quantity'],
                  'client': true,
                })
            .toList(),
      };
      final order = await ref
          .read(apiProvider)
          .createOrder(body);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => OrderDetailScreen(orderId: order['id'].toString()),
      ));
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiError ? e.message : 'Не удалось создать заказ';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView());
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Новый заказ')),
          body: ErrorState(_error!, onRetry: _load));
    }
    final p = AppPalette.of(context);
    final garments = _cards.where((c) => c['kind'] == 'garment').toList();
    final services = _cards.where((c) => c['kind'] == 'service').toList();
    return Scaffold(
      appBar: AppBar(title: const Text('Новый заказ')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 32),
        children: [
          if (_clients.isEmpty)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Нет активированных клиентов',
                      style: TextStyle(
                          fontFamily: 'Bitter',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.ink)),
                  const SizedBox(height: 6),
                  Text(
                    'Заказ оформляется на активированного клиента. '
                    'Создайте клиента и дождитесь активации по SMS.',
                    style: TextStyle(
                        fontFamily: 'GolosText',
                        fontSize: 13,
                        color: p.muted),
                  ),
                  const SizedBox(height: 8),
                  SecondaryButton(
                    label: 'Клиенты',
                    onPressed: () async {
                      await Navigator.of(context).push(MaterialPageRoute(
                          builder: (_) => const ClientsScreen()));
                      if (mounted) _load();
                    },
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _clientId,
            decoration: const InputDecoration(labelText: 'Клиент *'),
            items: _clients
                .map((c) => DropdownMenuItem(
                      value: c['id'].toString(),
                      child: Text('${c['name']} · ${c['phone']}'),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _clientId = v),
          ),
          const SizedBox(height: 14),
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Пошив / изделие')),
              ButtonSegment(value: true, label: Text('Ремонт')),
            ],
            selected: {_repair},
            onSelectionChanged: (v) => setState(() => _repair = v.first),
          ),
          const SizedBox(height: 10),
          if (!_repair)
            DropdownButtonFormField<String>(
              value: _garmentCardId,
              decoration: const InputDecoration(labelText: 'Изделие *'),
              items: garments
                  .map((c) => DropdownMenuItem(
                        value: c['id'].toString(),
                        child: Text(c['name'].toString()),
                      ))
                  .toList(),
              onChanged: (v) => setState(() => _garmentCardId = v),
            )
          else ...[
            TextField(
              controller: _repairName,
              decoration: const InputDecoration(
                  labelText: 'Вещь клиента *', hintText: 'Например: брюки'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _repairDescription,
              maxLines: 2,
              decoration: const InputDecoration(
                  labelText: 'Описание', hintText: 'Что нужно сделать'),
            ),
          ],
          const SizedBox(height: 14),
          const SectionTitle('Услуги (необязательно)'),
          if (services.isEmpty)
            Text('Услуг нет', style: TextStyle(color: p.muted, fontSize: 13))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: services.map((s) {
                final id = s['id'].toString();
                return FilterChip(
                  label: Text(s['name'].toString()),
                  selected: _services.contains(id),
                  onSelected: (v) => setState(() {
                    if (v) {
                      _services.add(id);
                    } else {
                      _services.remove(id);
                    }
                  }),
                );
              }).toList(),
            ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: _cutterId,
            decoration: const InputDecoration(
                labelText: 'Закройщик (можно назначить позже)'),
            items: _staff
                .map((s) => DropdownMenuItem(
                      value: s['id'].toString(),
                      child: Text(s['name'].toString()),
                    ))
                .toList(),
            onChanged: (v) => setState(() => _cutterId = v),
          ),
          const SizedBox(height: 14),
          SectionTitle('Материал клиента',
              trailing: TextButton.icon(
                onPressed: _addExtra,
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('Добавить'),
              )),
          if (_extras.isEmpty)
            Text('Материал клиента не указан',
                style: TextStyle(color: p.muted, fontSize: 13))
          else
            ..._extras.asMap().entries.map((entry) {
              final e = entry.value;
              return Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: AppCard(
                  padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                            '${e['name']} · ${quantityText(e['quantity'])} ${e['unit']}',
                            style: TextStyle(
                                fontFamily: 'GolosText',
                                fontSize: 13,
                                color: p.ink)),
                      ),
                      IconButton(
                        onPressed: () =>
                            setState(() => _extras.removeAt(entry.key)),
                        icon: Icon(Icons.close_rounded, color: p.red),
                      ),
                    ],
                  ),
                ),
              );
            }),
          const SizedBox(height: 8),
          Text(
            'Материал клиента учитывается в карточке, но не входит в склад и '
            'аванс. Нормы ателье добавляются автоматически.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
          ),
          const SizedBox(height: 16),
          if (_error != null) ...[
            Text(_error!,
                style: TextStyle(color: p.red, fontSize: 13)),
            const SizedBox(height: 8),
          ],
          PrimaryButton(
            label: 'Оформить заказ',
            icon: Icons.check_rounded,
            onPressed: _submit,
            loading: _saving,
          ),
        ],
      ),
    );
  }
}
