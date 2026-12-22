import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';

class ClientsScreen extends ConsumerStatefulWidget {
  const ClientsScreen({super.key});

  @override
  ConsumerState<ClientsScreen> createState() => _ClientsScreenState();
}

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
    bool consent = true;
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

class EmployeesScreen extends ConsumerStatefulWidget {
  const EmployeesScreen({super.key});

  @override
  ConsumerState<EmployeesScreen> createState() => _EmployeesScreenState();
}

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
                          ],
                        ),
                      ),
                      StatusChip(
                        status: e['account_active'] == true ? 'ready' : 'cancelled',
                        label: e['account_active'] == true ? 'Активен' : 'Заблокирован',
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

class AdminCardsScreen extends ConsumerStatefulWidget {
  const AdminCardsScreen({super.key});

  @override
  ConsumerState<AdminCardsScreen> createState() => _AdminCardsScreenState();
}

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

class _NormDraft {
  String materialId;
  final TextEditingController quantity;
  _NormDraft({required this.materialId, required String quantity})
      : quantity = TextEditingController(text: quantity);
}

class _CardEditorScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic>? card;
  const _CardEditorScreen({this.card});

  @override
  ConsumerState<_CardEditorScreen> createState() => _CardEditorScreenState();
}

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

class SchedulesScreen extends ConsumerStatefulWidget {
  const SchedulesScreen({super.key});

  @override
  ConsumerState<SchedulesScreen> createState() => _SchedulesScreenState();
}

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
    final from = TextEditingController(text: formatDateForApi(DateTime.now())!);
    final to = TextEditingController(
        text: formatDateForApi(DateTime.now().add(const Duration(days: 14)))!);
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
      final s = await ref.read(apiProvider).createSchedule(result);
      await ref.read(apiProvider).generateSlots(
            s['id'].toString(),
            result['valid_from'].toString(),
            result['valid_to'].toString(),
          );
      if (mounted) _load();
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось создать график',
            error: true);
      }
    }
  }

  Future<void> _generate(Map<String, dynamic> s) async {
    final from = TextEditingController(text: formatDateForApi(DateTime.now())!);
    final to = TextEditingController(
        text: formatDateForApi(DateTime.now().add(const Duration(days: 14)))!);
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

class TemplatesScreen extends ConsumerStatefulWidget {
  const TemplatesScreen({super.key});

  @override
  ConsumerState<TemplatesScreen> createState() => _TemplatesScreenState();
}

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
