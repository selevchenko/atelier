/// Модуль screens/materials_screens.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';

/// Экран закупок: заявки, цены, оплата, приёмка и отмена.
class PurchaseRequestsScreen extends ConsumerStatefulWidget {
  const PurchaseRequestsScreen({super.key});

  @override
  ConsumerState<PurchaseRequestsScreen> createState() =>
      _PurchaseRequestsScreenState();
}

/// Состояние закупок: список, фильтр и действия.
class _PurchaseRequestsScreenState
    extends ConsumerState<PurchaseRequestsScreen> {
  List<Map<String, dynamic>>? _items;
  String? _error;
  bool _loading = true;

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
      final items = await ref.read(apiProvider).getPurchaseRequests();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить закупки';
      });
    }
  }

  Future<void> _newRequest() async {
    final orderNumber = TextEditingController();
    final name = TextEditingController();
    final unit = TextEditingController(text: 'м');
    final qty = TextEditingController();
    final supplier = TextEditingController();
    final note = TextEditingController();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Новая заявка на закупку'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: orderNumber,
                decoration: const InputDecoration(
                    labelText: 'Номер заказа *',
                    hintText: 'АТ-2026-000001'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: name,
                decoration: const InputDecoration(
                    labelText: 'Новый материал *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: unit,
                decoration:
                    const InputDecoration(labelText: 'Единица измерения *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: qty,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Количество *'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: supplier,
                decoration: const InputDecoration(labelText: 'Поставщик'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Примечание'),
              ),
              const SizedBox(height: 8),
              const Text(
                  'Клиент и изделие по заказу кладовщику не показываются.'),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: () {
              final quantity = asDoubleOrNull(qty.text);
              if (orderNumber.text.trim().isEmpty ||
                  name.text.trim().isEmpty ||
                  unit.text.trim().isEmpty ||
                  quantity == null ||
                  quantity <= 0) {
                showMessage(context,
                    'Заполните номер заказа, материал, единицу и количество',
                    error: true);
                return;
              }
              Navigator.pop(ctx, {
                'order_number': orderNumber.text.trim(),
                'name': name.text.trim(),
                'unit': unit.text.trim(),
                'quantity': quantity,
                'supplier': supplier.text.trim(),
                'note': note.text.trim(),
              });
            },
            child: const Text('Создать'),
          ),
        ],
      ),
    );
    if (result == null || !mounted) return;
    try {
      await ref.read(apiProvider).createNewMaterialRequest(result);
      if (mounted) {
        showMessage(context, 'Заявка создана');
        _load();
      }
    } catch (e) {
      if (mounted) {
        showMessage(context,
            e is ApiError ? e.message : 'Не удалось создать заявку',
            error: true);
      }
    }
  }

  Future<void> _price(Map<String, dynamic> req) async {
    final price = TextEditingController(
        text: req['unit_price'] == null ? '' : quantityText(req['unit_price']));
    final supplier =
        TextEditingController(text: req['supplier']?.toString() ?? '');
    final note = TextEditingController(text: req['note']?.toString() ?? '');
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Цена: ${req['material']}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: price,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(
                    labelText: 'Цена за единицу, ₽'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: supplier,
                decoration: const InputDecoration(labelText: 'Поставщик'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: note,
                maxLines: 2,
                decoration: const InputDecoration(labelText: 'Примечание'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Отмена')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Назначить'),
          ),
        ],
      ),
    );
    if (result != true || !mounted) return;
    try {
      await ref.read(apiProvider).setPurchasePrice(
            req['id'].toString(),
            asDouble(price.text),
            supplier: supplier.text.trim(),
            note: note.text.trim(),
          );
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        showMessage(
            context,
            e is ApiError ? e.message : 'Не удалось назначить цену',
            error: true);
      }
    }
  }

  Future<void> _receive(Map<String, dynamic> req) async {
    final ok = await showConfirm(
      context,
      title: 'Материал получен?',
      message: 'Заявка: ${req['material']} · ${quantityText(req['quantity'])} ${req['unit']}. '
          'Материал поступит на склад и будет зарезервирован за заказом.',
      confirmLabel: 'Получено',
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(apiProvider).receivePurchase(req['id'].toString());
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось оформить поступление',
            error: true);
      }
    }
  }

  Future<void> _cancel(Map<String, dynamic> req) async {
    final ok = await showConfirm(
      context,
      title: 'Отменить закупку?',
      message: 'Заявка на ${req['material']} будет отменена.',
      confirmLabel: 'Отменить',
      destructive: true,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(apiProvider).cancelPurchaseRequest(req['id'].toString());
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось отменить закупку',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: 'Загрузка закупок…');
    if (_error != null) return ErrorState(_error!, onRetry: _load);
    final user = ref.watch(authProvider).user;
    final isAdmin = user?.isAdmin == true;
    final canManage = isAdmin || user?.hasRole('storekeeper') == true;
    final canCancelPurchase =
        canManage || user?.hasRole('receiver') == true;
    final canCreate = canManage;
    final items = _items ?? const <Map<String, dynamic>>[];
    final p = AppPalette.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          Text(
            'Кладовщик видит номер заказа, материал и заявителя, но не клиента '
            'и изделие.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
          ),
          if (canCreate) ...[
            const SizedBox(height: 8),
            SecondaryButton(
              label: 'Новая заявка по номеру заказа',
              icon: Icons.add_shopping_cart_rounded,
              onPressed: _newRequest,
            ),
          ],
          const SizedBox(height: 10),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 50),
              child: EmptyState(
                icon: Icons.shopping_cart_outlined,
                title: 'Закупок нет',
                subtitle: 'Новые заявки появятся при нехватке материала',
              ),
            ),
          ...items.map((r) {
            final status = r['status']?.toString();
            final canPrice = const ['created', 'price_set', 'awaiting_payment']
                .contains(status);
            final canCancel = const [
              'created',
              'price_set',
              'awaiting_payment',
              'purchasing'
            ].contains(status);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${r['material']} · ${quantityText(r['quantity'])} ${r['unit']}',
                            style: TextStyle(
                                fontFamily: 'Bitter',
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.ink),
                          ),
                        ),
                        StatusChip(status: status, label: purchaseStatusLabels[status] ?? status, small: true),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                        'Заказ ${r['order_number']} · заявитель ${r['requested_by_name']}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12,
                            color: p.muted)),
                    if (r['unit_price'] != null)
                      Text('Цена: ${money(r['unit_price'])}',
                          style: TextStyle(
                              fontFamily: 'GolosText',
                              fontSize: 12,
                              color: p.ink)),
                    if (r['supplier'] != null &&
                        r['supplier'].toString().isNotEmpty)
                      Text('Поставщик: ${r['supplier']}',
                          style: TextStyle(
                              fontFamily: 'GolosText',
                              fontSize: 12,
                              color: p.muted)),
                    if (canManage ||
                        (canCancelPurchase && canCancel)) ...[
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 4,
                        children: [
                          if (canManage && canPrice)
                            TextButton(
                                onPressed: () => _price(r),
                                child: const Text('Назначить цену')),
                          if (canManage && status == 'purchasing')
                            TextButton(
                                onPressed: () => _receive(r),
                                child: const Text('Получено')),
                          if (canCancelPurchase && canCancel)
                            TextButton(
                                onPressed: () => _cancel(r),
                                child: const Text('Отменить')),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// Экран заявок на выдачу материалов и их обработки.
class IssueRequestsScreen extends ConsumerStatefulWidget {
  const IssueRequestsScreen({super.key});

  @override
  ConsumerState<IssueRequestsScreen> createState() =>
      _IssueRequestsScreenState();
}

/// Состояние заявок на выдачу: список и действия.
class _IssueRequestsScreenState extends ConsumerState<IssueRequestsScreen> {
  List<Map<String, dynamic>>? _items;
  String? _error;
  bool _loading = true;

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
      final items = await ref.read(apiProvider).getIssueRequests();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить заявки';
      });
    }
  }

  Future<void> _issue(Map<String, dynamic> r, {bool force = false}) async {
    String reason = '';
    if (force) {
      final reasonCtrl = TextEditingController();
      final result = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Принудительная выдача'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Будет разрешена выдача сверх резерва и вне '
                  'обычных ограничений статуса заказа. Действие попадёт в аудит.'),
              const SizedBox(height: 12),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                    labelText: 'Основание принудительного действия *'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, reasonCtrl.text.trim()),
              child: const Text('Выдать принудительно'),
            ),
          ],
        ),
      );
      if (result == null || result.isEmpty || !mounted) return;
      reason = result;
    } else {
      final ok = await showConfirm(
        context,
        title: 'Выдать материал?',
        message: '${r['material']} · ${quantityText(r['quantity'])} ${r['unit']}.\n'
            'Заказ ${r['order_number']}, получатель ${r['recipient_name']}.\n'
            'Выдача выполняется ровно в указанном количестве.',
        confirmLabel: 'Выдать',
      );
      if (!ok || !mounted) return;
    }
    try {
      await ref.read(apiProvider).processIssueRequest(
          r['id'].toString(),
          force: force,
          reason: force ? reason : null);
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось выдать материал',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: 'Загрузка заявок…');
    if (_error != null) return ErrorState(_error!, onRetry: _load);
    final user = ref.watch(authProvider).user;
    final isAdmin = user?.isAdmin == true;
    final canIssue = isAdmin || user?.hasRole('storekeeper') == true;
    final items = _items ?? const <Map<String, dynamic>>[];
    final p = AppPalette.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          Text(
            canIssue
                ? 'Выдача — строго по заявке и в указанном количестве. '
                    'Данные клиента и изделия кладовщику не показываются.'
                : 'Здесь видны ваши заявки на материалы и их статус.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 50),
              child: EmptyState(
                icon: Icons.outbox_outlined,
                title: 'Заявок на выдачу нет',
                subtitle: 'Заявка создаётся из карточки заказа',
              ),
            ),
          ...items.map((r) {
            final status = r['status']?.toString();
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${r['material']} · ${quantityText(r['quantity'])} ${r['unit']}',
                            style: TextStyle(
                                fontFamily: 'Bitter',
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.ink),
                          ),
                        ),
                        StatusChip(status: status, label: issueStatusLabels[status] ?? status, small: true),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text('Заказ ${r['order_number']}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12,
                            color: p.muted)),
                    Text('Получатель: ${r['recipient_name']}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12,
                            color: p.ink)),
                    if (canIssue && status == 'created') ...[
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          spacing: 4,
                          children: [
                            TextButton(
                                onPressed: () => _issue(r),
                                child: const Text('Выдать')),
                            if (isAdmin)
                              TextButton(
                                onPressed: () => _issue(r, force: true),
                                child: const Text('Принудительно'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}

/// Экран склада: остатки, движения, приход и корректировка с основанием.
class MaterialsScreen extends ConsumerStatefulWidget {
  const MaterialsScreen({super.key});

  @override
  ConsumerState<MaterialsScreen> createState() => _MaterialsScreenState();
}

/// Состояние склада: список, журнал, приход и корректировка.
class _MaterialsScreenState extends ConsumerState<MaterialsScreen> {
  List<Map<String, dynamic>>? _items;
  String? _error;
  bool _loading = true;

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
      final user = ref.read(authProvider).user;
      final items = user?.isAdmin == true
          ? await ref.read(apiProvider).getAdminMaterials()
          : await ref.read(apiProvider).getMaterials();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить склад';
      });
    }
  }

  Future<void> _movement(Map<String, dynamic> m) async {
    final qty = TextEditingController();
    final basis = TextEditingController();
    final isAdmin = ref.read(authProvider).user?.isAdmin == true;
    bool add = true;
    bool force = false;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('${m['name']}: операция'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Добавить')),
                  ButtonSegment(value: false, label: Text('Корректировка')),
                ],
                selected: {add},
                onSelectionChanged: (v) => setLocal(() => add = v.first),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: qty,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: add
                        ? 'Количество'
                        : 'Изменение (+/-), ${m['unit']}'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: basis,
                decoration: const InputDecoration(
                    labelText: 'Основание (обязательно)'),
              ),
              if (isAdmin && !add)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: const Text('Разрешить остаток ниже резерва'),
                  subtitle: const Text(
                      'Принудительное действие администратора с аудитом'),
                  value: force,
                  onChanged: (v) => setLocal(() => force = v ?? false),
                ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                'add': add,
                'quantity': asDoubleOrNull(qty.text),
                'basis': basis.text.trim(),
                'force': force,
              }),
              child: const Text('Выполнить'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    final value = result['quantity'] as double?;
    if (value == null || value == 0 || (result['basis'] as String).isEmpty) {
      showMessage(context, 'Укажите количество и основание', error: true);
      return;
    }
    try {
      if (result['add'] == true) {
        await ref.read(apiProvider).stockAdd(
            m['id'].toString(), value.abs(), result['basis'] as String);
      } else {
        final force = result['force'] == true;
        await ref.read(apiProvider).stockAdjust(
            m['id'].toString(), value, result['basis'] as String,
            force: force, reason: force ? result['basis'] as String : null);
      }
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось изменить остаток',
            error: true);
      }
    }
  }

  Future<void> _editMaterial(Map<String, dynamic>? m) async {
    final sku = TextEditingController(text: m?['sku']?.toString() ?? '');
    final name = TextEditingController(text: m?['name']?.toString() ?? '');
    final unit = TextEditingController(text: m?['unit']?.toString() ?? '');
    final price = TextEditingController(
        text: m?['price'] == null ? '' : quantityText(m?['price']));
    var active = m == null ? true : m['active'] == true;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(m == null ? 'Новый материал' : 'Материал'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: sku,
                  decoration: InputDecoration(
                      labelText: m == null
                          ? 'Артикул (можно оставить пустым)'
                          : 'Артикул *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: name,
                  decoration: const InputDecoration(labelText: 'Наименование *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: unit,
                  decoration:
                      const InputDecoration(labelText: 'Единица измерения *'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: price,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                      labelText: 'Цена за единицу, ₽ (можно не указывать)'),
                ),
                const SizedBox(height: 4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Активен'),
                  value: active,
                  onChanged: (v) => setLocal(() => active = v),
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
                if (name.text.trim().isEmpty || unit.text.trim().isEmpty) {
                  showMessage(context, 'Укажите наименование и единицу',
                      error: true);
                  return;
                }
                if (m != null && sku.text.trim().isEmpty) {
                  showMessage(context, 'Укажите артикул', error: true);
                  return;
                }
                if (price.text.trim().isNotEmpty &&
                    (asDoubleOrNull(price.text) == null ||
                        asDoubleOrNull(price.text)! < 0)) {
                  showMessage(context, 'Некорректная цена', error: true);
                  return;
                }
                Navigator.pop(ctx, {
                  'sku': sku.text.trim(),
                  'name': name.text.trim(),
                  'unit': unit.text.trim(),
                  'price': price.text.trim().isEmpty
                      ? null
                      : asDoubleOrNull(price.text),
                  'active': active,
                });
              },
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      if (m == null) {
        await ref.read(apiProvider).createMaterial(result);
      } else {
        await ref.read(apiProvider).updateMaterial(m['id'].toString(), result);
      }
      if (mounted) {
        showMessage(context, m == null ? 'Материал создан' : 'Материал сохранён');
        _load();
      }
    } catch (e) {
      if (mounted) {
        showMessage(
            context,
            e is ApiError ? e.message : 'Не удалось сохранить материал',
            error: true);
      }
    }
  }

  Future<void> _journal() async {
    try {
      final items = await ref.read(apiProvider).getMaterialJournal();
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Журнал склада',
                    style: Theme.of(ctx).textTheme.titleLarge),
                const SizedBox(height: 8),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final j = items[i];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${j['material']}: остаток ${quantityText(j['stock_delta'])}, '
                              'резерв ${quantityText(j['reserved_delta'])}',
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            Text(j['basis']?.toString() ?? '',
                                style: Theme.of(ctx).textTheme.bodySmall),
                            Text(
                              '${j['employee_name'] ?? ''} · ${fmtDateTimeIso(j['created_at'])}',
                              style: Theme.of(ctx).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось загрузить журнал',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: 'Загрузка склада…');
    if (_error != null) return ErrorState(_error!, onRetry: _load);
    final user = ref.watch(authProvider).user;
    final isAdmin = user?.isAdmin == true;
    final canManage = isAdmin || user?.hasRole('storekeeper') == true;
    final items = _items ?? const <Map<String, dynamic>>[];
    final p = AppPalette.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          if (canManage)
            Row(
              children: [
                Expanded(
                  child: SecondaryButton(
                    label: 'Журнал склада',
                    icon: Icons.history_rounded,
                    onPressed: _journal,
                  ),
                ),
                if (isAdmin) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: SecondaryButton(
                      label: 'Новый материал',
                      icon: Icons.add_rounded,
                      onPressed: () => _editMaterial(null),
                    ),
                  ),
                ],
              ],
            ),
          if (canManage) const SizedBox(height: 10),
          ...items.map((m) {
            final stock = asDouble(m['stock_qty']);
            final reserved = asDouble(m['reserved_qty']);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(m['name']?.toString() ?? '',
                              style: TextStyle(
                                  fontFamily: 'Bitter',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink)),
                        ),
                        if (m['active'] == false)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: StatusChip(
                                status: 'cancelled',
                                label: 'неактивен',
                                small: true),
                          ),
                        Text(m['unit']?.toString() ?? '',
                            style: TextStyle(
                                fontFamily: 'GolosText',
                                fontSize: 12,
                                color: p.muted)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    InfoRow('Остаток', '${quantityText(stock)} ${m['unit']}'),
                    InfoRow('Резерв', '${quantityText(reserved)} ${m['unit']}'),
                    InfoRow(
                        'Доступно',
                        '${quantityText(stock - reserved)} ${m['unit']}',
                        bold: true),
                    InfoRow('Цена',
                        m['price'] == null ? 'не назначена' : money(m['price'])),
                    if (canManage)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Wrap(
                          spacing: 4,
                          children: [
                            if (isAdmin)
                              TextButton.icon(
                                onPressed: () => _editMaterial(m),
                                icon: const Icon(Icons.tune_rounded, size: 16),
                                label: const Text('Изменить'),
                              ),
                            TextButton.icon(
                              onPressed: () => _movement(m),
                              icon: const Icon(Icons.swap_vert_rounded,
                                  size: 16),
                              label: const Text('Операция'),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}


/// Страница раздела «Материалы» для открытия из меню администратора.
class AdminMaterialsScreen extends StatelessWidget {
  const AdminMaterialsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Материалы')),
      body: const MaterialsScreen(),
    );
  }
}
