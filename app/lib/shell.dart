/// Ролевые оболочки, нижняя навигация и боковое меню.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'models.dart';
import 'providers.dart';
import 'screens/admin_screens.dart';
import 'screens/appointments_screen.dart';
import 'screens/catalog_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/materials_screens.dart';
import 'screens/notifications_screen.dart';
import 'screens/orders_screen.dart';
import 'screens/reports_screen.dart';
import 'screens/settings_screen.dart';
import 'theme.dart';
import 'ui.dart';

/// Описание вкладки нижней навигации: подпись, иконка и экран.
class _Tab {
  final String title;
  final String label;
  final IconData icon;
  final Widget page;
  const _Tab(this.title, this.label, this.icon, this.page);
}

/// Оболочка клиентского пространства: нижние вкладки и маршруты.
class ClientShell extends StatefulWidget {
  const ClientShell({super.key});

  @override
  State<ClientShell> createState() => _ClientShellState();
}

/// Состояние клиентской оболочки: выбранная вкладка и навигация.
class _ClientShellState extends State<ClientShell> {
  int _index = 0;
  final Set<int> _visited = {0};

  static final _tabs = <_Tab>[
    _Tab('Каталог', 'Каталог', Icons.grid_view_rounded,
        const CatalogScreen(publicMode: false)),
    _Tab('Заказы', 'Заказы', Icons.receipt_long_outlined, const OrdersScreen()),
    _Tab('Уведомления', 'Уведомления', Icons.notifications_none_rounded,
        const NotificationsScreen()),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_tabs[_index].title)),
      drawer: const AppDrawer(),
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < _tabs.length; i++)
            _visited.contains(i) ? _tabs[i].page : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          _visited.add(i);
        }),
        destinations: _tabs
            .map((e) => NavigationDestination(
                  icon: Icon(e.icon),
                  selectedIcon: Icon(e.icon),
                  label: e.label,
                ))
            .toList(),
      ),
    );
  }
}

/// Оболочка сотрудника: боковое меню, рабочие разделы и роль.
class StaffShell extends ConsumerStatefulWidget {
  const StaffShell({super.key});

  @override
  ConsumerState<StaffShell> createState() => _StaffShellState();
}

/// Состояние оболочки сотрудника: раздел, меню и навигация.
class _StaffShellState extends ConsumerState<StaffShell> {
  int _index = 0;
  final Set<int> _visited = {0};

  List<_Tab> _tabsFor(AuthUser user) {
    if (user.hasRole('receiver')) {
      return [
        _Tab('Дашборд', 'Дашборд', Icons.space_dashboard_outlined,
            const DashboardScreen()),
        _Tab('Заказы', 'Заказы', Icons.receipt_long_outlined, const OrdersScreen()),
        _Tab('Записи', 'Записи', Icons.event_available_outlined,
            const AppointmentsScreen()),
      ];
    }
    if (user.hasRole('cutter')) {
      return [
        _Tab('Дашборд', 'Дашборд', Icons.space_dashboard_outlined,
            const DashboardScreen()),
        _Tab('Работа', 'Работа', Icons.content_cut_outlined, const OrdersScreen()),
        _Tab('Записи', 'Записи', Icons.event_available_outlined,
            const AppointmentsScreen()),
      ];
    }
    if (user.hasRole('seamstress')) {
      return [
        _Tab('Дашборд', 'Дашборд', Icons.space_dashboard_outlined,
            const DashboardScreen()),
        _Tab('Работа', 'Работа', Icons.checkroom_outlined, const OrdersScreen()),
        _Tab('Материалы', 'Материалы', Icons.inventory_2_outlined,
            const IssueRequestsScreen()),
      ];
    }
    if (user.hasRole('storekeeper')) {
      return [
        _Tab('Дашборд', 'Дашборд', Icons.space_dashboard_outlined,
            const DashboardScreen()),
        _Tab('Закупки', 'Закупки', Icons.shopping_cart_outlined,
            const PurchaseRequestsScreen()),
        _Tab('Выдача', 'Выдача', Icons.outbox_outlined,
            const IssueRequestsScreen()),
        _Tab('Склад', 'Склад', Icons.inventory_2_outlined,
            const MaterialsScreen()),
      ];
    }
    return [
      _Tab('Дашборд', 'Дашборд', Icons.space_dashboard_outlined,
          const DashboardScreen()),
      _Tab('Заказы', 'Заказы', Icons.receipt_long_outlined, const OrdersScreen()),
      _Tab('Записи', 'Записи', Icons.event_available_outlined,
          const AppointmentsScreen()),
      _Tab('Склад', 'Склад', Icons.inventory_2_outlined,
          const MaterialsScreen()),
      _Tab('Отчёты', 'Отчёты', Icons.bar_chart_outlined, const ReportsScreen()),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authProvider).user!;
    final tabs = _tabsFor(user);
    if (_index >= tabs.length) {
      _index = 0;
      _visited.add(0);
    }
    return Scaffold(
      appBar: AppBar(title: Text(tabs[_index].title)),
      drawer: const AppDrawer(),
      body: IndexedStack(
        index: _index,
        children: [
          for (var i = 0; i < tabs.length; i++)
            _visited.contains(i) ? tabs[i].page : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          _visited.add(i);
        }),
        destinations: tabs
            .map((e) => NavigationDestination(
                  icon: Icon(e.icon),
                  selectedIcon: Icon(e.icon),
                  label: e.label,
                ))
            .toList(),
      ),
    );
  }
}

/// Боковое меню сотрудника с ролевыми разделами и выходом.
class AppDrawer extends ConsumerWidget {
  const AppDrawer({super.key});

  void _open(BuildContext context, Widget page) {
    Navigator.of(context).pop();
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    if (user == null) return const Drawer();
    final p = AppPalette.of(context);
    final isAdmin = user.isAdmin;
    final isReceiver = user.hasRole('receiver');
    final role = user.roles.isEmpty
        ? ''
        : (roleLabels[user.roles.first] ?? user.roles.first);

    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Wordmark(compact: true),
                  const SizedBox(height: 16),
                  Text(user.name,
                      style: TextStyle(
                          fontFamily: 'Bitter',
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: p.ink)),
                  const SizedBox(height: 2),
                  Text('$role · ${user.phone ?? user.login}',
                      style: TextStyle(
                          fontFamily: 'GolosText',
                          fontSize: 12,
                          color: p.muted)),
                ],
              ),
            ),
            const Divider(height: 1),
            _item(context, Icons.person_outline_rounded, 'Профиль',
                const ProfileScreen()),
            _item(context, Icons.settings_outlined, 'Настройки',
                const SettingsScreen()),
            _item(context, Icons.help_outline_rounded, 'Помощь и контакты',
                const InfoScreen(
                    title: 'Помощь и контакты',
                    body: 'Ателье «Ателье»\nТелефон: +7 (999) 000-00-00\n'
                        'Адрес: г. Таганрог, ул. Примерная, 1\n'
                        'Режим работы: пн–сб, 09:00–18:00.\n\n'
                        'По вопросам заказа свяжитесь с приёмщиком. '
                        'В приложении нет чата.')),
            _item(context, Icons.privacy_tip_outlined,
                'Политика конфиденциальности',
                const InfoScreen(
                    title: 'Политика конфиденциальности',
                    body: 'Персональные данные обрабатываются в соответствии с '
                        'Федеральным законом № 152-ФЗ. Приложение собирает '
                        'имя, телефон и сведения о заказе. Полные контактные '
                        'данные клиента недоступны кладовщику. Клиент видит '
                        'только свои заказы и записи; имена сотрудников ему '
                        'не показываются.')),
            _item(context, Icons.info_outline_rounded, 'О приложении',
                const InfoScreen(
                    title: 'О приложении',
                    body: 'Мобильное приложение «Ателье».\n'
                        'Версия 2.0.\n\n'
                        'Учебный прототип для автоматизации деятельности '
                        'ателье по пошиву и ремонту одежды.')),
            if (isReceiver || isAdmin) ...[
              const Divider(height: 20),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Text('РАБОЧИЕ РАЗДЕЛЫ',
                    style: TextStyle(
                        fontFamily: 'GolosText',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: p.muted,
                        letterSpacing: 0.6)),
              ),
              _item(context, Icons.people_outline_rounded, 'Клиенты',
                  const ClientsScreen()),
              _item(context, Icons.shopping_cart_outlined, 'Закупки',
                  const PurchaseRequestsScreen()),
              if (isAdmin)
                _item(context, Icons.outbox_outlined, 'Выдача',
                    const IssueRequestsScreen()),
            ],
            if (isAdmin) ...[
              const Divider(height: 20),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                child: Text('УПРАВЛЕНИЕ',
                    style: TextStyle(
                        fontFamily: 'GolosText',
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                        color: p.muted,
                        letterSpacing: 0.6)),
              ),
              _item(context, Icons.badge_outlined, 'Сотрудники',
                  const EmployeesScreen()),
              _item(context, Icons.style_outlined, 'Карточки',
                  const AdminCardsScreen()),
              _item(context, Icons.inventory_2_outlined, 'Материалы',
                  const AdminMaterialsScreen()),
              _item(context, Icons.calendar_month_outlined, 'Графики',
                  const SchedulesScreen()),
              _item(context, Icons.notifications_active_outlined,
                  'Шаблоны уведомлений', const TemplatesScreen()),
              _item(context, Icons.fact_check_outlined, 'Аудит',
                  const AdminAuditScreen()),
            ],
            const Divider(height: 20),
            ListTile(
              leading: Icon(Icons.logout_rounded, color: p.red),
              title: Text('Выйти',
                  style: TextStyle(
                      fontFamily: 'GolosText',
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      color: p.red)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8)),
              onTap: () async {
                final ok = await showConfirm(
                  context,
                  title: 'Выйти из аккаунта?',
                  message: 'Локальный кэш данных будет очищен.',
                  confirmLabel: 'Выйти',
                  destructive: true,
                );
                if (!ok || !context.mounted) return;
                Navigator.of(context).pop();
                await signOut(ref);
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _item(BuildContext context, IconData icon, String label, Widget page) {
    final p = AppPalette.of(context);
    return ListTile(
      leading: Icon(icon, color: p.ink, size: 21),
      title: Text(label,
          style: TextStyle(
              fontFamily: 'GolosText',
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: p.ink)),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      onTap: () => _open(context, page),
    );
  }
}
