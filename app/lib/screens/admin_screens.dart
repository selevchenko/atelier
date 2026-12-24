/// Модуль screens/admin_screens.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';

/// Экран приёмщика: список и поиск клиентов, создание клиента и переход к его данным.
class ClientsScreen extends ConsumerStatefulWidget {
  const ClientsScreen({super.key});

  @override
  ConsumerState<ClientsScreen> createState() => _ClientsScreenState();
}

/// Состояние экрана клиентов: загрузка, поиск, создание и обновление списка.
class _ClientsScreenState extends ConsumerState<ClientsScreen> {
  List<Map<String, dynamic>>? _items;
  String? _error;
  bool _loading = true;
  String _query = '';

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
      final items =
          await ref.read(apiProvider).getClients(query: _query.trim());
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить клиентов';
      });
    }
  }

  Future<void> _create() async {
    final last = TextEditingController();
    final first = TextEditingController();
    final patronymic = TextEditingController();
    final phone = TextEditingController();
    final email = TextEditingController();
    bool consent = false;
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Новый клиент'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: last,
                    decoration: const InputDecoration(labelText: 'Фамилия *')),
                const SizedBox(height: 8),
                TextField(
                    controller: first,
                    decoration: const InputDecoration(labelText: 'Имя *')),
                const SizedBox(height: 8),
                TextField(
                    controller: patronymic,
                    decoration: const InputDecoration(labelText: 'Отчество')),
                const SizedBox(height: 8),
                TextField(
                    controller: phone,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                        labelText: 'Телефон *', hintText: '+7 999 000-00-01')),
                const SizedBox(height: 8),
                TextField(
                    controller: email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: const InputDecoration(labelText: 'Email')),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Согласие на обработку ПДн'),
                  value: consent,
                  onChanged: (v) => setLocal(() => consent = v),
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
                      'last_name': last.text.trim(),
                      'first_name': first.text.trim(),
                      'patronymic': patronymic.text.trim(),
                      'phone': phone.text.trim(),
                      'email': email.text.trim(),
                      'consent_pd': consent,
                    }),
                child: const Text('Создать')),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      await ref.read(apiProvider).createClient(result);
      if (!mounted) return;
      showMessage(
          context,
          'Клиент создан. Аккаунт не активирован: клиент должен войти по '
          'телефону и запросить SMS-код.');
      _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось создать клиента',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView());
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Клиенты')),
          body: ErrorState(_error!, onRetry: _load));
    }
    final items = _items ?? const <Map<String, dynamic>>[];
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Клиенты'),
        actions: [
          IconButton(
            tooltip: 'Новый клиент',
            onPressed: _create,
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
          children: [
            TextField(
              onChanged: (v) => setState(() => _query = v),
              onSubmitted: (_) => _load(),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search_rounded),
                hintText: 'Фамилия, имя или телефон',
              ),
            ),
            const SizedBox(height: 10),
            if (items.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 50),
                child: EmptyState(
                  icon: Icons.people_outline_rounded,
                  title: 'Клиентов нет',
                  subtitle: 'Создайте клиента перед оформлением заказа',
                ),
              ),
            ...items.map((c) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    child: Row(
                      children: [
                        CircleAvatar(
                          backgroundColor: p.blueWash,
                          foregroundColor: p.blue,
                          child: Text((c['last_name'] ?? '')
                              .toString()
                              .substring(0, 1)
                              .toUpperCase()),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(c['name']?.toString() ?? '',
                                  style: TextStyle(
                                      fontFamily: 'GolosText',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: p.ink)),
                              const SizedBox(height: 2),
                              Text(
                                  '${c['phone']}'
                                  '${(c['email'] ?? '').toString().isNotEmpty ? ' · ${c['email']}' : ''}',
                                  style: TextStyle(
                                      fontFamily: 'GolosText',
                                      fontSize: 12,
                                      color: p.muted)),
                            ],
                          ),
                        ),
                        StatusChip(
                          status: c['activated'] == true ? 'ready' : 'awaiting_payment',
                          label: c['activated'] == true
                              ? 'Активен'
                              : 'Не активирован',
                          small: true,
                        ),
                      ],
                    ),
                  ),
                )),
          ],
        ),
      ),
    );
  }
}

/// Экран администратора: сотрудники, роли, блокировка и возврат доступа.
class EmployeesScreen extends ConsumerStatefulWidget {
  const EmployeesScreen({super.key});

  @override
  ConsumerState<EmployeesScreen> createState() => _EmployeesScreenState();
}

/// Состояние экрана сотрудников: список, роли, формы и блокировка.
class _EmployeesScreenState extends ConsumerState<EmployeesScreen> {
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
      final items = await ref.read(apiProvider).getEmployees();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить сотрудников';
      });
    }
  }

  Future<void> _create() async {
    final last = TextEditingController();
    final first = TextEditingController();
    final patronymic = TextEditingController();
    final phone = TextEditingController();
    final email = TextEditingController();
    final login = TextEditingController();
    final password = TextEditingController();
    String role = 'receiver';
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Новый сотрудник'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: last,
                    decoration: const InputDecoration(labelText: 'Фамилия *')),
                const SizedBox(height: 8),
                TextField(
                    controller: first,
                    decoration: const InputDecoration(labelText: 'Имя *')),
                const SizedBox(height: 8),
                TextField(
                    controller: patronymic,
                    decoration: const InputDecoration(labelText: 'Отчество')),
                const SizedBox(height: 8),
                TextField(
                    controller: phone,
                    decoration: const InputDecoration(labelText: 'Телефон *')),
                const SizedBox(height: 8),
                TextField(
                    controller: email,
                    decoration: const InputDecoration(labelText: 'Email')),
                const SizedBox(height: 8),
                TextField(
                    controller: login,
                    decoration: const InputDecoration(labelText: 'Логин *')),
                const SizedBox(height: 8),
                TextField(
                    controller: password,
                    obscureText: true,
                    decoration: const InputDecoration(
                        labelText: 'Пароль * (не короче 8 символов)')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: role,
                  decoration: const InputDecoration(labelText: 'Роль'),
                  items: const [
                    DropdownMenuItem(value: 'receiver', child: Text('Приёмщик')),
                    DropdownMenuItem(value: 'cutter', child: Text('Закройщик')),
                    DropdownMenuItem(value: 'seamstress', child: Text('Швея')),
                    DropdownMenuItem(
                        value: 'storekeeper', child: Text('Кладовщик')),
                    DropdownMenuItem(value: 'admin', child: Text('Администратор')),
                  ],
                  onChanged: (v) => setLocal(() => role = v ?? 'receiver'),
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
                      'last_name': last.text.trim(),
                      'first_name': first.text.trim(),
                      'patronymic': patronymic.text.trim(),
                      'phone': phone.text.trim(),
                      'email': email.text.trim(),
                      'login': login.text.trim(),
                      'password': password.text,
                      'role': role,
                    }),
                child: const Text('Создать')),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    try {
      await ref.read(apiProvider).createEmployee(result);
      if (mounted) {
        showMessage(context, 'Сотрудник создан');
        _load();
      }
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось создать сотрудника',
            error: true);
      }
    }
  }

  Future<void> _edit(Map<String, dynamic> e) async {
    final currentRoles = (e['roles'] as List? ?? [])
        .map((r) => r.toString())
        .toList();
    final last = TextEditingController(text: e['last_name']?.toString() ?? '');
    final first =
        TextEditingController(text: e['first_name']?.toString() ?? '');
    final patronymic =
        TextEditingController(text: e['patronymic']?.toString() ?? '');
    final phone = TextEditingController(text: e['phone']?.toString() ?? '');
    final email = TextEditingController(text: e['email']?.toString() ?? '');
    final blockReason =
        TextEditingController(text: e['block_reason']?.toString() ?? '');
    var role = currentRoles.isNotEmpty ? currentRoles.first : 'receiver';
    var active = e['active'] == true;
    String? blockedUntil =
        e['blocked'] == true ? e['blocked_until']?.toString() : null;
    final today = mskNow();
    final todayDate = DateTime(today.year, today.month, today.day);

    String showDate(String? value) {
      if (value == null || value.isEmpty) return 'не задана';
      final parts = value.split('-');
      if (parts.length != 3) return value;
      return '${parts[2]}.${parts[1]}.${parts[0]}';
    }

    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(e['name']?.toString() ?? 'Сотрудник'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: last,
                    decoration: const InputDecoration(labelText: 'Фамилия *')),
                const SizedBox(height: 8),
                TextField(
                    controller: first,
                    decoration: const InputDecoration(labelText: 'Имя *')),
                const SizedBox(height: 8),
                TextField(
                    controller: patronymic,
                    decoration: const InputDecoration(labelText: 'Отчество')),
                const SizedBox(height: 8),
                TextField(
                    controller: phone,
                    decoration: const InputDecoration(labelText: 'Телефон *')),
                const SizedBox(height: 8),
                TextField(
                    controller: email,
                    decoration: const InputDecoration(labelText: 'Email')),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: role,
                  decoration: const InputDecoration(labelText: 'Роль'),
                  items: [
                    for (final code in const [
                      'receiver',
                      'cutter',
                      'seamstress',
                      'storekeeper',
                      'admin'
                    ])
                      DropdownMenuItem(
                          value: code,
                          child: Text(roleLabels[code] ?? code)),
                  ],
                  onChanged: (v) =>
                      setLocal(() => role = v ?? 'receiver'),
                ),
                const SizedBox(height: 4),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Активен'),
                  subtitle: const Text(
                      'Выключение — постоянная деактивация учётной записи'),
                  value: active,
                  onChanged: (v) {
                    setLocal(() {
                      active = v;
                      if (!v) blockedUntil = null;
                    });
                  },
                ),
                if (active) ...[
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          blockedUntil == null
                              ? 'Временная блокировка не задана'
                              : 'Заблокирован по ${showDate(blockedUntil)}',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ),
                      TextButton(
                        onPressed: () async {
                          final initial = blockedUntil == null
                              ? todayDate
                              : (DateTime.tryParse(blockedUntil!) ??
                                  todayDate);
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate:
                                initial.isBefore(todayDate) ? todayDate : initial,
                            firstDate: todayDate,
                            lastDate: DateTime(todayDate.year + 2, 12, 31),
                          );
                          if (picked != null) {
                            setLocal(() => blockedUntil = dateIso(picked));
                          }
                        },
                        child: Text(blockedUntil == null
                            ? 'Задать дату'
                            : 'Изменить дату'),
                      ),
                      if (blockedUntil != null)
                        IconButton(
                          tooltip: 'Снять блокировку',
                          onPressed: () => setLocal(() {
                            blockedUntil = null;
                            blockReason.clear();
                          }),
                          icon: const Icon(Icons.close_rounded),
                        ),
                    ],
                  ),
                  if (blockedUntil != null) ...[
                    const SizedBox(height: 4),
                    TextField(
                      controller: blockReason,
                      decoration: const InputDecoration(
                          labelText: 'Причина блокировки *'),
                    ),
                  ],
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Отмена')),
            FilledButton(
              onPressed: () {
                if (active && blockedUntil != null &&
                    blockReason.text.trim().isEmpty) {
                  showMessage(context,
                      'Укажите причину временной блокировки', error: true);
                  return;
                }
                Navigator.pop(ctx, {
                  'last_name': last.text.trim(),
                  'first_name': first.text.trim(),
                  'patronymic': patronymic.text.trim(),
                  'phone': phone.text.trim(),
                  'email': email.text.trim(),
                  'role': role,
                  'active': active,
                  'blocked_until': active ? blockedUntil : null,
                  'block_reason':
                      active && blockedUntil != null ? blockReason.text.trim() : null,
                  'reason': active && blockedUntil != null
                      ? blockReason.text.trim()
                      : '',
                });
              },
              child: const Text('Сохранить'),
            ),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;

    final date = DateTime.tryParse(result['blocked_until']?.toString() ?? '');
    final willBlock = forBlock(result, date);
    final oldIsCutter = currentRoles.contains('cutter');
    if (oldIsCutter &&
        (result['active'] != true ||
            result['role'] != 'cutter' ||
            willBlock)) {
      final ok = await showConfirm(
        context,
        title: 'Отменить записи сотрудника?',
        message: 'Все назначенные записи этого закройщика будут отменены, '
            'заказы останутся в ожидании новой записи.',
        confirmLabel: 'Сохранить',
        destructive: true,
      );
      if (!ok || !mounted) return;
    }
    try {
      await ref.read(apiProvider).updateEmployee(e['id'].toString(), result);
      if (mounted) {
        showMessage(context, 'Данные сотрудника сохранены');
        _load();
      }
    } catch (err) {
      if (mounted) {
        showMessage(
            context,
            err is ApiError ? err.message : 'Не удалось сохранить сотрудника',
            error: true);
      }
    }
  }

  bool forBlock(Map<String, dynamic> result, DateTime? date) {
    if (result['active'] != true || date == null) return false;
    return !date.isBefore(DateTime(
        mskNow().year, mskNow().month, mskNow().day));
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView());
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Сотрудники')),
          body: ErrorState(_error!, onRetry: _load));
    }
    final items = _items ?? const <Map<String, dynamic>>[];
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Сотрудники'),
        actions: [
          IconButton(
            tooltip: 'Новый сотрудник',
            onPressed: _create,
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            for (final e in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  onTap: () => _edit(e),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(e['name']?.toString() ?? '',
                                style: TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: p.ink)),
                            const SizedBox(height: 2),
                            Text(
                                '${(e['roles'] as List? ?? []).map((r) => roleLabels[r] ?? r).join(', ')} · ${e['login']}',
                                style: TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 12,
                                    color: p.muted)),
                            if (e['blocked'] == true) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Временно заблокирован до ${fmtDateIso(e['blocked_until'])}: ${e['block_reason'] ?? ''}',
                                style: TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 12,
                                    color: p.red),
                              ),
                            ],
                          ],
                        ),
                      ),
                      StatusChip(
                        status: e['blocked'] == true ||
                                e['active'] != true ||
                                e['account_active'] != true
                            ? 'cancelled'
                            : 'ready',
                        label: e['blocked'] == true
                            ? 'Врем. блок'
                            : (e['active'] != true ||
                                    e['account_active'] != true
                                ? 'Деактивирован'
                                : 'Активен'),
                        small: true,
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Экран журнала аудита: фильтры, поиск, diff старых и новых значений.
class AdminAuditScreen extends ConsumerStatefulWidget {
  const AdminAuditScreen({super.key});

  @override
  ConsumerState<AdminAuditScreen> createState() => _AdminAuditScreenState();
}

/// Состояние журнала аудита: фильтры, пагинация и раскрытие записей.
class _AdminAuditScreenState extends ConsumerState<AdminAuditScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _items = [];
  int _total = 0;
  String _entity = '';
  bool _loading = true;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool more = false}) async {
    if (more) {
      setState(() => _loadingMore = true);
    } else {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final data = await ref.read(apiProvider).getAdminAudit(query: {
        'limit': '100',
        'offset': more ? '${_items.length}' : '0',
        if (_entity.isNotEmpty) 'entity': _entity,
        if (_search.text.trim().isNotEmpty) 'q': _search.text.trim(),
      });
      if (!mounted) return;
      final items = (data['items'] as List? ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();
      setState(() {
        _items = more ? [..._items, ...items] : items;
        _total = asInt(data['total']);
        _loading = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadingMore = false;
        if (!more) {
          _error = e is ApiError ? e.message : 'Не удалось загрузить аудит';
        } else {
          showMessage(context, 'Не удалось загрузить следующую порцию',
              error: true);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView(label: 'Загрузка аудита…'));
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Аудит')),
          body: ErrorState(_error!, onRetry: _load));
    }
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Аудит'),
        actions: [
          IconButton(
            tooltip: 'Обновить',
            onPressed: () => _load(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            TextField(
              controller: _search,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                labelText: 'Поиск по объекту, номеру заказа, сотруднику, diff',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  tooltip: 'Очистить',
                  onPressed: () {
                    _search.clear();
                    _load();
                  },
                  icon: const Icon(Icons.clear_rounded),
                ),
              ),
              onSubmitted: (_) => _load(),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              value: _entity,
              decoration: const InputDecoration(labelText: 'Объект'),
              items: [
                const DropdownMenuItem(value: '', child: Text('Все объекты')),
                for (final entry in auditEntityLabels.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (v) {
                setState(() => _entity = v ?? '');
                _load();
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Найдено: ${_total.toString()}. Показано: ${_items.length}.',
                    style: Theme.of(context)
                        .textTheme
                        .bodySmall
                        ?.copyWith(color: p.muted),
                  ),
                ),
                TextButton(
                  onPressed: _load,
                  child: const Text('Применить'),
                ),
              ],
            ),
            if (_items.isEmpty)
              const Padding(
                padding: EdgeInsets.only(top: 50),
                child: EmptyState(
                  icon: Icons.fact_check_outlined,
                  title: 'Событий нет',
                  subtitle: 'Изменения появятся после действий пользователей',
                ),
              ),
            ..._items.map(_eventCard),
            if (_items.length < _total)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: SecondaryButton(
                  label: _loadingMore ? 'Загрузка…' : 'Загрузить ещё',
                  icon: Icons.expand_more_rounded,
                  onPressed: _loadingMore ? null : () => _load(more: true),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _eventCard(Map<String, dynamic> e) =>
      AuditEventCard(event: e);
}

/// Экран администратора: карточки изделий и услуг, поля замера и нормы материалов.
class AdminCardsScreen extends ConsumerStatefulWidget {
  const AdminCardsScreen({super.key});

  @override
  ConsumerState<AdminCardsScreen> createState() => _AdminCardsScreenState();
}

/// Состояние списка карточек: поиск, обновление и переход к редактору.
class _AdminCardsScreenState extends ConsumerState<AdminCardsScreen> {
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
      final items = await ref.read(apiProvider).getAdminCards();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить карточки';
      });
    }
  }

  Future<void> _edit(Map<String, dynamic>? card) async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => _CardEditorScreen(card: card),
    ));
    if (saved == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView());
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Карточки')),
          body: ErrorState(_error!, onRetry: _load));
    }
    final items = _items ?? const <Map<String, dynamic>>[];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Карточки'),
        actions: [
          IconButton(
            tooltip: 'Новая карточка',
            onPressed: () => _edit(null),
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            for (final c in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  onTap: () => _edit(c),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(c['name']?.toString() ?? '',
                                style: const TextStyle(
                                    fontFamily: 'Bitter',
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700)),
                          ),
                          StatusChip(
                            status: c['kind'] == 'garment'
                                ? 'in_progress'
                                : 'awaiting_measurement',
                            label: c['kind'] == 'garment' ? 'Изделие' : 'Услуга',
                            small: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${c['code']} · ${money(c['approx_work_price'])} · '
                        '${c['requires_measurement'] == true ? 'замер' : 'без замера'}'
                        '${c['active'] == false ? ' · выключена' : ''}',
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 12,
                            color: AppPalette.of(context).muted),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Редактируемая строка поля замера в редакторе карточки.
class _FieldDraft {
  final TextEditingController name;
  final TextEditingController unit;
  final TextEditingController hint;
  String type;
  bool required;
  _FieldDraft({required String name, String unit = '', String hint = '', this.type = 'number', this.required = true})
      : name = TextEditingController(text: name),
        unit = TextEditingController(text: unit),
        hint = TextEditingController(text: hint);
}

/// Редактируемая строка нормы материала в редакторе карточки.
class _NormDraft {
  String materialId;
  final TextEditingController quantity;
  _NormDraft({required this.materialId, required String quantity})
      : quantity = TextEditingController(text: quantity);
}

/// Экран создания и изменения карточки изделия или услуги.
class _CardEditorScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic>? card;
  const _CardEditorScreen({this.card});

  @override
  ConsumerState<_CardEditorScreen> createState() => _CardEditorScreenState();
}

/// Состояние редактора карточки: поля, нормы, валидация и сохранение.
class _CardEditorScreenState extends ConsumerState<_CardEditorScreen> {
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _category = TextEditingController();
  final _description = TextEditingController();
  final _price = TextEditingController();
  final _duration = TextEditingController(text: '1');
  String _kind = 'service';
  bool _requires = false;
  bool _active = true;
  final List<_FieldDraft> _fields = [];
  final List<_NormDraft> _norms = [];
  List<Map<String, dynamic>> _materials = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    final c = widget.card;
    if (c != null) {
      _code.text = c['code']?.toString() ?? '';
      _name.text = c['name']?.toString() ?? '';
      _category.text = c['category']?.toString() ?? '';
      _description.text = c['description']?.toString() ?? '';
      _price.text = quantityText(c['approx_work_price']);
      _duration.text = (c['duration_days'] ?? 1).toString();
      _kind = c['kind']?.toString() ?? 'service';
      _requires = c['requires_measurement'] == true;
      _active = c['active'] != false;
      for (final f in (c['fields'] as List? ?? [])) {
        final m = Map<String, dynamic>.from(f as Map);
        _fields.add(_FieldDraft(
          name: m['name']?.toString() ?? '',
          unit: m['unit']?.toString() ?? '',
          hint: m['hint']?.toString() ?? '',
          type: m['field_type']?.toString() ?? 'number',
          required: m['required'] == true,
        ));
      }
      for (final n in (c['norms'] as List? ?? [])) {
        final m = Map<String, dynamic>.from(n as Map);
        _norms.add(_NormDraft(
          materialId: m['material_id'].toString(),
          quantity: quantityText(m['quantity']),
        ));
      }
    }
    _loadMaterials();
  }

  Future<void> _loadMaterials() async {
    try {
      final m = await ref.read(apiProvider).getMaterials();
      if (!mounted) return;
      setState(() {
        _materials = m;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить материалы';
      });
    }
  }

  @override
  void dispose() {
    _code.dispose();
    _name.dispose();
    _category.dispose();
    _description.dispose();
    _price.dispose();
    _duration.dispose();
    for (final f in _fields) {
      f.name.dispose();
      f.unit.dispose();
      f.hint.dispose();
    }
    for (final n in _norms) {
      n.quantity.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_code.text.trim().isEmpty || _name.text.trim().isEmpty) {
      showMessage(context, 'Укажите код и название', error: true);
      return;
    }
    final body = {
      'code': _code.text.trim(),
      'kind': _kind,
      'name': _name.text.trim(),
      'category': _category.text.trim(),
      'description': _description.text.trim(),
      'approx_work_price': asDouble(_price.text),
      'duration_days': asInt(_duration.text, 1),
      'requires_measurement': _requires,
      'active': _active,
      'fields': _fields
          .where((f) => f.name.text.trim().isNotEmpty)
          .map((f) => {
                'name': f.name.text.trim(),
                'unit': f.unit.text.trim(),
                'hint': f.hint.text.trim(),
                'field_type': f.type,
                'required': f.required,
              })
          .toList(),
      'norms': _norms
          .map((n) => {
                'material_id': n.materialId,
                'quantity': asDouble(n.quantity.text),
              })
          .toList(),
    };
    try {
      if (widget.card == null) {
        await ref.read(apiProvider).createCard(body);
      } else {
        await ref
            .read(apiProvider)
            .updateCard(widget.card!['id'].toString(), body);
      }
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось сохранить карточку',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView());
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Карточка')),
          body: ErrorState(_error!, onRetry: _loadMaterials));
    }
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.card == null ? 'Новая карточка' : 'Карточка'),
        actions: [
          TextButton(onPressed: _save, child: const Text('Сохранить')),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          TextField(
              controller: _code,
              decoration: const InputDecoration(labelText: 'Код *')),
          const SizedBox(height: 8),
          TextField(
              controller: _name,
              decoration: const InputDecoration(labelText: 'Название *')),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _kind,
            decoration: const InputDecoration(labelText: 'Вид'),
            items: const [
              DropdownMenuItem(value: 'garment', child: Text('Изделие')),
              DropdownMenuItem(value: 'service', child: Text('Услуга')),
            ],
            onChanged: (v) => setState(() => _kind = v ?? 'service'),
          ),
          const SizedBox(height: 8),
          TextField(
              controller: _category,
              decoration: const InputDecoration(labelText: 'Категория')),
          const SizedBox(height: 8),
          TextField(
              controller: _description,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Описание')),
          const SizedBox(height: 8),
          TextField(
              controller: _price,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration:
                  const InputDecoration(labelText: 'Примерная работа, ₽')),
          const SizedBox(height: 8),
          TextField(
              controller: _duration,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Срок, дней')),
          const SizedBox(height: 4),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Требуется замер'),
            value: _requires,
            onChanged: (v) => setState(() => _requires = v),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Карточка активна'),
            value: _active,
            onChanged: (v) => setState(() => _active = v),
          ),
          const SectionTitle('Поля замера'),
          ..._fields.asMap().entries.map((entry) {
            final i = entry.key;
            final f = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppCard(
                padding: const EdgeInsets.all(10),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: f.name,
                            decoration:
                                const InputDecoration(labelText: 'Название'),
                          ),
                        ),
                        IconButton(
                          onPressed: () => setState(() {
                            _fields.removeAt(i);
                          }),
                          icon: Icon(Icons.delete_outline_rounded, color: p.red),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: f.unit,
                            decoration:
                                const InputDecoration(labelText: 'Единица'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        DropdownButton<String>(
                          value: f.type,
                          items: const [
                            DropdownMenuItem(
                                value: 'number', child: Text('число')),
                            DropdownMenuItem(
                                value: 'text', child: Text('текст')),
                          ],
                          onChanged: (v) => setState(() => f.type = v ?? 'number'),
                        ),
                        Checkbox(
                          value: f.required,
                          onChanged: (v) =>
                              setState(() => f.required = v == true),
                        ),
                      ],
                    ),
                    TextField(
                      controller: f.hint,
                      decoration: const InputDecoration(labelText: 'Подсказка'),
                    ),
                  ],
                ),
              ),
            );
          }),
          SecondaryButton(
            label: 'Добавить поле',
            icon: Icons.add_rounded,
            onPressed: () => setState(
                () => _fields.add(_FieldDraft(name: '', required: true))),
          ),
          const SizedBox(height: 16),
          const SectionTitle('Нормы материалов'),
          ..._norms.asMap().entries.map((entry) {
            final i = entry.key;
            final n = entry.value;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      value: _materials.any((m) => m['id'] == n.materialId)
                          ? n.materialId
                          : null,
                      decoration: const InputDecoration(labelText: 'Материал'),
                      items: _materials
                          .map((m) => DropdownMenuItem(
                                value: m['id'].toString(),
                                child: Text(m['name'].toString()),
                              ))
                          .toList(),
                      onChanged: (v) =>
                          setState(() => n.materialId = v ?? n.materialId),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: n.quantity,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Кол-во'),
                    ),
                  ),
                  IconButton(
                    onPressed: () => setState(() => _norms.removeAt(i)),
                    icon: Icon(Icons.delete_outline_rounded, color: p.red),
                  ),
                ],
              ),
            );
          }),
          SecondaryButton(
            label: 'Добавить материал',
            icon: Icons.add_rounded,
            onPressed: _materials.isEmpty
                ? null
                : () => setState(() => _norms.add(_NormDraft(
                      materialId: _materials.first['id'].toString(),
                      quantity: '1',
                    ))),
          ),
        ],
      ),
    );
  }
}

/// Экран администратора: графики закройщиков, генерация слотов и статусы.
class SchedulesScreen extends ConsumerStatefulWidget {
  const SchedulesScreen({super.key});

  @override
  ConsumerState<SchedulesScreen> createState() => _SchedulesScreenState();
}

/// Состояние экрана графиков: список, создание и генерация слотов.
class _SchedulesScreenState extends ConsumerState<SchedulesScreen> {
  List<Map<String, dynamic>>? _items;
  List<Map<String, dynamic>> _cutters = [];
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
      final results = await Future.wait([
        ref.read(apiProvider).getSchedules(),
        ref.read(apiProvider).getStaff(),
      ]);
      if (!mounted) return;
      setState(() {
        _items = results[0];
        _cutters = results[1]
            .where((e) =>
                (e['roles'] as List? ?? []).contains('cutter'))
            .toList();
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить графики';
      });
    }
  }

  Future<void> _create() async {
    final from = TextEditingController(text: formatDateForApi(mskNow())!);
    final to = TextEditingController(
        text: formatDateForApi(mskNow().add(const Duration(days: 14)))!);
    final start = TextEditingController(text: '09:00');
    final end = TextEditingController(text: '18:00');
    final minutes = TextEditingController(text: '60');
    int weekday = 1;
    String? employeeId = _cutters.isEmpty ? null : _cutters.first['id'].toString();
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Новый график'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: employeeId,
                  decoration: const InputDecoration(labelText: 'Закройщик'),
                  items: _cutters
                      .map((e) => DropdownMenuItem(
                            value: e['id'].toString(),
                            child: Text(e['name'].toString()),
                          ))
                      .toList(),
                  onChanged: (v) => setLocal(() => employeeId = v),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: weekday,
                  decoration: const InputDecoration(labelText: 'День недели'),
                  items: const [
                    DropdownMenuItem(value: 1, child: Text('Понедельник')),
                    DropdownMenuItem(value: 2, child: Text('Вторник')),
                    DropdownMenuItem(value: 3, child: Text('Среда')),
                    DropdownMenuItem(value: 4, child: Text('Четверг')),
                    DropdownMenuItem(value: 5, child: Text('Пятница')),
                    DropdownMenuItem(value: 6, child: Text('Суббота')),
                    DropdownMenuItem(value: 7, child: Text('Воскресенье')),
                  ],
                  onChanged: (v) => setLocal(() => weekday = v ?? 1),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: TextField(
                            controller: start,
                            decoration:
                                const InputDecoration(labelText: 'Начало'))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: TextField(
                            controller: end,
                            decoration:
                                const InputDecoration(labelText: 'Конец'))),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                    controller: minutes,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        labelText: 'Длительность слота, мин')),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                        child: TextField(
                            controller: from,
                            decoration:
                                const InputDecoration(labelText: 'С даты'))),
                    const SizedBox(width: 8),
                    Expanded(
                        child: TextField(
                            controller: to,
                            decoration:
                                const InputDecoration(labelText: 'По дату'))),
                  ],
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
                      'employee_id': employeeId,
                      'weekday': weekday,
                      'start_time': start.text.trim(),
                      'end_time': end.text.trim(),
                      'slot_minutes': asInt(minutes.text, 60),
                      'valid_from': from.text.trim(),
                      'valid_to': to.text.trim(),
                      'generate_slots': true,
                    }),
                child: const Text('Создать')),
          ],
        ),
      ),
    );
    if (result == null || !mounted) return;
    if (result['employee_id'] == null) {
      showMessage(context, 'Выберите закройщика', error: true);
      return;
    }
    try {
      await ref.read(apiProvider).createSchedule(result);
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось создать график',
            error: true);
      }
    }
  }

  Future<void> _generate(Map<String, dynamic> s) async {
    final from = TextEditingController(text: formatDateForApi(mskNow())!);
    final to = TextEditingController(
        text: formatDateForApi(mskNow().add(const Duration(days: 14)))!);
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Сгенерировать слоты'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
                controller: from,
                decoration: const InputDecoration(labelText: 'С даты')),
            const SizedBox(height: 8),
            TextField(
                controller: to,
                decoration: const InputDecoration(labelText: 'По дату')),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Отмена')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, {
                    'from': from.text.trim(),
                    'to': to.text.trim(),
                  }),
              child: const Text('Сгенерировать')),
        ],
      ),
    );
    if (result == null || !mounted) return;
    try {
      final r = await ref
          .read(apiProvider)
          .generateSlots(s['id'].toString(), result['from']!, result['to']!);
      if (mounted) {
        showMessage(context, 'Создано слотов: ${r['created']}');
        _load();
      }
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось сгенерировать слоты',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView());
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Графики')),
          body: ErrorState(_error!, onRetry: _load));
    }
    final items = _items ?? const <Map<String, dynamic>>[];
    const weekdays = ['', 'Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];
    return Scaffold(
      appBar: AppBar(
        title: const Text('Графики'),
        actions: [
          IconButton(
            tooltip: 'Новый график',
            onPressed: _cutters.isEmpty ? null : _create,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            for (final s in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s['employee_name']?.toString() ?? '',
                                style: const TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600)),
                            Text(
                              '${weekdays[asInt(s['weekday'])]} · ${s['start_time']}–${s['end_time']} · ${s['slot_minutes']} мин · ${fmtDateIso(s['valid_from'])}–${s['valid_to'] == null ? '…' : fmtDateIso(s['valid_to'])}',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                      TextButton(
                        onPressed: () => _generate(s),
                        child: const Text('Слоты'),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Экран администратора: шаблоны уведомлений и их изменение.
class TemplatesScreen extends ConsumerStatefulWidget {
  const TemplatesScreen({super.key});

  @override
  ConsumerState<TemplatesScreen> createState() => _TemplatesScreenState();
}

/// Состояние экрана шаблонов: загрузка, выбор и сохранение.
class _TemplatesScreenState extends ConsumerState<TemplatesScreen> {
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
      final items = await ref.read(apiProvider).getTemplates();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить шаблоны';
      });
    }
  }

  Future<void> _edit(Map<String, dynamic> t) async {
    final title = TextEditingController(text: t['title_template']?.toString());
    final body = TextEditingController(text: t['body_template']?.toString());
    bool active = t['active'] == true;
    bool manual = t['is_manual'] == true;
    final result = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(t['name']?.toString() ?? 'Шаблон'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: title,
                    decoration: const InputDecoration(labelText: 'Заголовок')),
                const SizedBox(height: 8),
                TextField(
                    controller: body,
                    maxLines: 5,
                    decoration: const InputDecoration(
                        labelText: 'Текст',
                        alignLabelWithHint: true)),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Активен'),
                  value: active,
                  onChanged: (v) => setLocal(() => active = v),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ручной шаблон'),
                  value: manual,
                  onChanged: (v) => setLocal(() => manual = v),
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
                child: const Text('Сохранить')),
          ],
        ),
      ),
    );
    if (result != true || !mounted) return;
    try {
      await ref.read(apiProvider).updateTemplate(t['id'].toString(), {
        'title_template': title.text.trim(),
        'body_template': body.text.trim(),
        'active': active,
        'is_manual': manual,
      });
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось сохранить шаблон',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView());
    if (_error != null) {
      return Scaffold(
          appBar: AppBar(title: const Text('Шаблоны уведомлений')),
          body: ErrorState(_error!, onRetry: _load));
    }
    final items = _items ?? const <Map<String, dynamic>>[];
    return Scaffold(
      appBar: AppBar(title: const Text('Шаблоны уведомлений')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
          children: [
            for (final t in items)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: AppCard(
                  onTap: () => _edit(t),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(t['name']?.toString() ?? '',
                                style: const TextStyle(
                                    fontFamily: 'Bitter',
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700)),
                          ),
                          StatusChip(
                            status: t['active'] == true ? 'ready' : 'cancelled',
                            label: t['active'] == true ? 'Активен' : 'Выключен',
                            small: true,
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(t['code']?.toString() ?? '',
                          style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
