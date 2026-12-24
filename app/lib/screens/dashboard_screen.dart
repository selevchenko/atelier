/// Модуль screens/dashboard_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';
import 'admin_screens.dart';
import 'new_order_screen.dart';

/// Рабочий стол роли: сводка, ближайшие записи, очередь заказов и показатели.
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

/// Состояние рабочего стола: загрузка, обновление и ролевые блоки.
class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  Map<String, dynamic>? _data;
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
      final d = await ref.read(apiProvider).getDashboard();
      if (!mounted) return;
      setState(() {
        _data = d;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить сводку';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: 'Загрузка сводки…');
    if (_error != null) return ErrorState(_error!, onRetry: _load);
    final d = _data!;
    final user = ref.watch(authProvider).user!;
    final p = AppPalette.of(context);
    final orders = Map<String, dynamic>.from(
        d['orders_by_status'] as Map? ?? {});
    final purchases = Map<String, dynamic>.from(
        d['purchase_requests_by_status'] as Map? ?? {});
    final issues = Map<String, dynamic>.from(
        d['issue_requests_by_status'] as Map? ?? {});
    final role = d['role']?.toString();

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        children: [
          Text(user.name, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          Text(
            '${d['role_label'] ?? roleLabels[role] ?? ''} · сегодня '
            '${fmtDate(mskNow())}',
            style: TextStyle(
                fontFamily: 'GolosText', fontSize: 13, color: p.muted),
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (role != 'storekeeper')
                _stat(context, 'Активных заказов', _summarizeOrders(orders),
                    Icons.receipt_long_outlined),
              if (role != 'storekeeper')
                _stat(context, 'Записей сегодня',
                    '${d['today_appointments'] ?? 0}', Icons.event_available_outlined),
              ValueListenableBuilder<bool>(
                valueListenable: notificationsEnabledNotifier,
                builder: (context, enabled, _) => enabled
                    ? _stat(
                        context,
                        'Непрочитанных уведомлений',
                        '${d['unread_notifications'] ?? 0}',
                        Icons.notifications_none_rounded)
                    : const SizedBox.shrink(),
              ),
              if (purchases.isNotEmpty)
                _stat(context, 'Закупок в очереди',
                    _summarizePurchases(purchases), Icons.shopping_cart_outlined),
              if (issues.isNotEmpty)
                _stat(context, 'Выдач в очереди',
                    '${issues['created'] ?? 0}', Icons.outbox_outlined),
            ],
          ),
          if (user.isClient || user.hasRole('receiver') || user.isAdmin) ...[
            const SizedBox(height: 16),
            if (!user.isClient)
              PrimaryButton(
                label: 'Новый заказ',
                icon: Icons.add_rounded,
                onPressed: () async {
                  await Navigator.of(context).push(MaterialPageRoute(
                      builder: (_) => const NewOrderScreen()));
                  if (mounted) _load();
                },
              ),
            if (!user.isClient) const SizedBox(height: 8),
            if (!user.isClient)
              SecondaryButton(
                label: 'Клиенты',
                icon: Icons.people_outline_rounded,
                onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const ClientsScreen())),
              ),
          ],
          if (user.hasRole('cutter')) ...[
            const SizedBox(height: 16),
            Text(
              'Записи на замер и примерку отображаются во вкладке «Записи». '
              'Заказы с замерами и примерками — во вкладке «Работа».',
              style: TextStyle(
                  fontFamily: 'GolosText', fontSize: 12.5, color: p.muted),
            ),
          ],
          if (user.hasRole('seamstress')) ...[
            const SizedBox(height: 16),
            Text(
              'Заказы на пошив и доработку — во вкладке «Работа». '
              'Заявки на материалы — во вкладке «Материалы».',
              style: TextStyle(
                  fontFamily: 'GolosText', fontSize: 12.5, color: p.muted),
            ),
          ],
          if (user.hasRole('storekeeper')) ...[
            const SizedBox(height: 16),
            Text(
              'Кладовщик работает по заявкам: номер заказа и ФИО сотрудника, '
              'без данных клиента и изделия.',
              style: TextStyle(
                  fontFamily: 'GolosText', fontSize: 12.5, color: p.muted),
            ),
          ],
          if (user.isAdmin) ...[
            const SizedBox(height: 18),
            const SectionTitle('Администрирование'),
            AppCard(
              padding: const EdgeInsets.all(4),
              child: Column(
                children: [
                  _adminLink(context, Icons.badge_outlined, 'Сотрудники',
                      const EmployeesScreen()),
                  _adminLink(context, Icons.style_outlined,
                      'Карточки', const AdminCardsScreen()),
                  _adminLink(context, Icons.calendar_month_outlined,
                      'Графики', const SchedulesScreen()),
                  _adminLink(context, Icons.notifications_active_outlined,
                      'Шаблоны уведомлений', const TemplatesScreen()),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _summarizeOrders(Map<String, dynamic> orders) {
    final active = orders.entries
        .where((e) => e.key != 'issued' && e.key != 'cancelled')
        .fold<int>(0, (s, e) => s + asInt(e.value));
    return '$active';
  }

  String _summarizePurchases(Map<String, dynamic> p) =>
      '${asInt(p['created']) + asInt(p['price_set']) + asInt(p['awaiting_payment']) + asInt(p['purchasing'])}';

  Widget _stat(BuildContext context, String label, String value, IconData icon) {
    final p = AppPalette.of(context);
    return SizedBox(
      width: 171,
      child: AppCard(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: p.blue, size: 20),
            const SizedBox(height: 10),
            Text(value,
                style: TextStyle(
                    fontFamily: 'Bitter',
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                    height: 1)),
            const SizedBox(height: 4),
            Text(label,
                style: TextStyle(
                    fontFamily: 'GolosText', fontSize: 11.5, color: p.muted)),
          ],
        ),
      ),
    );
  }

  Widget _adminLink(BuildContext context, IconData icon, String label, Widget page) {
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20),
      title: Text(label),
      trailing: const Icon(Icons.chevron_right_rounded),
      onTap: () => Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => page)),
    );
  }
}
