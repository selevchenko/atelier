/// Модуль screens/orders_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';
import 'new_order_screen.dart';
import 'order_detail_screen.dart';

/// Экран списка заказов с фильтрами по статусу и роли.
class OrdersScreen extends ConsumerStatefulWidget {
  const OrdersScreen({super.key});

  @override
  ConsumerState<OrdersScreen> createState() => _OrdersScreenState();
}

/// Состояние списка заказов: фильтр, загрузка и переход к карточке.
class _OrdersScreenState extends ConsumerState<OrdersScreen> {
  ApiResult<List<Map<String, dynamic>>>? _result;
  String? _error;
  bool _loading = true;
  String _scope = 'active';

  @override
  void initState() {
    super.initState();
    final user = ref.read(authProvider).user;
    _scope = user?.isClient == true ? 'all' : 'active';
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref.read(apiProvider).getOrders(scope: _scope);
      if (!mounted) return;
      setState(() {
        _result = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить заказы';
      });
    }
  }

  Future<void> _openOrder(String id) async {
    await Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: id)),
    );
    if (mounted) _load();
  }

  Future<void> _createOrder() async {
    final created = await Navigator.of(context).push<bool>(
      MaterialPageRoute(builder: (_) => const NewOrderScreen()),
    );
    if (created == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user;
    final p = AppPalette.of(context);
    final items = _result?.data ?? const <Map<String, dynamic>>[];
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          if (_result?.fromCache == true)
            OfflineBanner(updatedAt: _result?.updatedAt, onRetry: _load),
          if (user?.isAdmin == true || user?.hasRole('receiver') == true) ...[
            const SizedBox(height: 2),
            PrimaryButton(
              label: 'Новый заказ',
              onPressed: _createOrder,
              icon: Icons.add_rounded,
            ),
            const SizedBox(height: 10),
          ],
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Активные'),
                selected: _scope == 'active',
                onSelected: (_) {
                  setState(() => _scope = 'active');
                  _load();
                },
              ),
              ChoiceChip(
                label: const Text('Выданные'),
                selected: _scope == 'completed',
                onSelected: (_) {
                  setState(() => _scope = 'completed');
                  _load();
                },
              ),
              ChoiceChip(
                label: const Text('Все'),
                selected: _scope == 'all',
                onSelected: (_) {
                  setState(() => _scope = 'all');
                  _load();
                },
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (_loading) const Padding(
            padding: EdgeInsets.only(top: 60),
            child: LoadingView(),
          ) else if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 50),
              child: ErrorState(_error!, onRetry: _load),
            ) else if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 50),
              child: EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'Заказов пока нет',
                subtitle: 'При создании заказа приёмщиком он появится здесь',
              ),
            ),
          ...items.map((o) {
            final clientName = o['client_name']?.toString();
            final cutterName = o['cutter_name']?.toString();
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                onTap: () => _openOrder(o['id'].toString()),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(o['number']?.toString() ?? '',
                              style: TextStyle(
                                  fontFamily: 'Bitter',
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink)),
                        ),
                        StatusChip(status: o['status']?.toString(), small: true),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(o['garment_name']?.toString() ?? 'Изделие',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: p.ink)),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 10,
                      runSpacing: 3,
                      children: [
                        if (clientName != null && clientName.isNotEmpty)
                          Text(clientName,
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 12,
                                  color: p.muted)),
                        if (cutterName != null && cutterName.isNotEmpty)
                          Text('Закройщик: $cutterName',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 12,
                                  color: p.muted)),
                        if (o['final_total'] != null)
                          Text('Итог: ${money(o['final_total'])}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 12,
                                  color: p.ink)),
                        if (o['current_action'] != null &&
                            o['current_action'] != 'none')
                          Text(
                              'Сейчас: ${actionLabels[o['current_action']] ?? o['current_action']}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 12,
                                  color: p.blue)),
                      ],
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
