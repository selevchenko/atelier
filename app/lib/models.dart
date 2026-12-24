/// Модели, метки, форматирование денег, телефона, дат и времени.
library;
import 'dart:convert';

double asDouble(dynamic v, [double fallback = 0]) {
  if (v is num) return v.toDouble();
  if (v == null) return fallback;
  return double.tryParse(v.toString().replaceAll(',', '.')) ?? fallback;
}

double? asDoubleOrNull(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toDouble();
  return double.tryParse(v.toString().replaceAll(',', '.'));
}

int asInt(dynamic v, [int fallback = 0]) {
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v == null) return fallback;
  return int.tryParse(v.toString()) ?? fallback;
}

DateTime? asDate(dynamic v) {
  if (v == null || v.toString().isEmpty) return null;
  if (v is DateTime) return v;
  return DateTime.tryParse(v.toString());
}

/// Переводит момент времени в московское время (UTC+3).
DateTime toMsk(DateTime d) => d.toUtc().add(const Duration(hours: 3));

/// Форматирует календарную дату (без пересчёта часового пояса).
String fmtDate(DateTime? d) {
  if (d == null) return '—';
  return '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';
}

String fmtDateIso(dynamic iso) {
  final value = iso?.toString() ?? '';
  if (RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) {
    final parts = value.split('-');
    return '${parts[2]}.${parts[1]}.${parts[0]}';
  }
  final d = asDate(iso);
  return fmtDate(d == null ? null : toMsk(d));
}

String fmtDateTime(DateTime? d) {
  if (d == null) return '—';
  final l = toMsk(d);
  return '${l.day.toString().padLeft(2, '0')}.${l.month.toString().padLeft(2, '0')}.${l.year} '
      '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';
}

String fmtDateTimeIso(dynamic iso) => fmtDateTime(asDate(iso));

/// Текущее время в Москве (UTC+3) независимо от часового пояса устройства.
DateTime mskNow() => toMsk(DateTime.now());

String dateIso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

String money(dynamic v) {
  final n = asDouble(v);
  final s = n.toStringAsFixed(2).replaceAll('.', ',');
  final parts = s.split(',');
  final intPart = parts[0];
  final buf = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buf.write(' ');
    buf.write(intPart[i]);
  }
  final frac = parts[1];
  final display = frac == '00' ? buf.toString() : '$buf,$frac';
  return '$display ₽';
}

String quantityText(dynamic v) {
  final n = asDouble(v);
  if (n == n.roundToDouble()) return n.toInt().toString();
  var s = n.toStringAsFixed(3).replaceAll(RegExp(r'0+$'), '');
  s = s.replaceAll(RegExp(r'\.$'), '');
  return s.replaceAll('.', ',');
}

String phoneNormalize(String raw) {
  var v = raw.trim().replaceAll(RegExp(r'[^0-9+]'), '');
  if (v.startsWith('8') && v.length == 11) {
    v = '+7${v.substring(1)}';
  } else if (v.startsWith('7') && v.length == 11) {
    v = '+$v';
  }
  return v;
}

const statusLabels = {
  'created': 'Оформлен',
  'awaiting_payment': 'Ожидает оплаты',
  'awaiting_materials': 'Ожидает материалы',
  'awaiting_measurement': 'Ожидает записи на замер',
  'in_progress': 'В работе',
  'awaiting_fitting': 'Ожидает примерки',
  'quality_check': 'На проверке',
  'ready': 'Готов к выдаче',
  'issued': 'Выдан',
  'cancelled': 'Отменён',
};

const actionLabels = {
  'none': '—',
  'measurement': 'Замер',
  'cutting': 'Раскрой',
  'sewing': 'Пошив',
  'rework': 'Доработка',
  'fitting': 'Примерка',
  'quality_check': 'Проверка',
};

const roleLabels = {
  'client': 'Клиент',
  'receiver': 'Приёмщик',
  'cutter': 'Закройщик',
  'seamstress': 'Швея',
  'storekeeper': 'Кладовщик',
  'admin': 'Администратор',
};

const auditEntityLabels = {
  'role': 'Роль',
  'client': 'Клиент',
  'employee': 'Сотрудник',
  'account': 'Учётная запись',
  'account_role': 'Роль сотрудника',
  'material': 'Материал',
  'card': 'Карточка',
  'card_measurement_field': 'Поле замера',
  'card_material_norm': 'Норма материала',
  'customer_order': 'Заказ',
  'order_garment': 'Изделие заказа',
  'order_service': 'Услуга заказа',
  'order_material': 'Материал заказа',
  'order_measurement': 'Замер заказа',
  'order_measurement_field': 'Поле замера заказа',
  'order_note': 'Заметка заказа',
  'order_status_history': 'История статуса',
  'payment': 'Платёж',
  'purchase_request': 'Закупка',
  'issue_request': 'Заявка на выдачу',
  'stock_movement': 'Движение склада',
  'work_schedule': 'График',
  'appointment_slot': 'Слот записи',
  'appointment': 'Запись',
  'notification_template': 'Шаблон уведомления',
  'notification': 'Уведомление',
  'auth': 'Вход в систему',
};

const auditActionLabels = {
  'insert': 'создание',
  'update': 'изменение',
  'delete': 'удаление',
  'login': 'вход',
  'logout': 'выход',
  'client.activation': 'активация аккаунта',
  'password.reset': 'сброс пароля',
};

const paymentKindLabels = {
  'advance': 'Аванс',
  'final': 'Окончательный платёж',
};

const paymentMethodLabels = {
  'cash': 'Наличные',
  'card': 'Карта',
  'transfer': 'Перевод',
};

const purchaseStatusLabels = {
  'created': 'Создана',
  'price_set': 'Цена назначена',
  'awaiting_payment': 'Ожидает оплаты',
  'purchasing': 'Закупка',
  'received': 'На складе',
  'cancelled': 'Отменена',
};

const issueStatusLabels = {
  'created': 'Создана',
  'issued': 'Выдана',
  'cancelled': 'Отменена',
};

const noteTypeLabels = {
  'client_wish': 'Пожелание клиента',
  'tech_spec': 'ТЗ',
  'fitting_note': 'Замечание примерки',
  'internal': 'Внутренняя',
};

const appointmentKindLabels = {
  'measurement': 'Замер',
  'fitting': 'Примерка',
};

const appointmentStatusLabels = {
  'booked': 'Запланирована',
  'completed': 'Завершена',
  'cancelled': 'Отменена',
  'no_show': 'Неявка',
};

/// Ошибка HTTP-запроса API с кодом и текстом серверного сообщения.
class ApiError implements Exception {
  final int status;
  final String message;
  const ApiError(this.status, this.message);

  @override
  String toString() => message;
}

/// Исключение недоступности API; интерфейс показывает сохранённый кэш.
class OfflineException implements Exception {
  const OfflineException();
}

/// Результат чтения: данные и признак, что они взяты из кэша, а не с сервера.
class ApiResult<T> {
  final T data;
  final bool fromCache;
  final DateTime? updatedAt;
  const ApiResult(this.data, {this.fromCache = false, this.updatedAt});
}

/// Модель аутентифицированного пользователя: id, роли, клиент/сотрудник, телефон и блокировка.
class AuthUser {
  final String id;
  final String login;
  final String name;
  final List<String> roles;
  final String? clientId;
  final String? employeeId;
  final String? phone;
  final String? email;
  final String? kind;
  final bool isAdminFlag;

  AuthUser({
    required this.id,
    required this.login,
    required this.name,
    required this.roles,
    this.clientId,
    this.employeeId,
    this.phone,
    this.email,
    this.kind,
    this.isAdminFlag = false,
  });

  factory AuthUser.fromJson(Map<String, dynamic> j) => AuthUser(
        id: j['id'].toString(),
        login: (j['login'] ?? '').toString(),
        name: (j['name'] ?? j['login'] ?? '').toString(),
        roles: (j['roles'] as List? ?? []).map((e) => e.toString()).toList(),
        clientId: j['client_id']?.toString(),
        employeeId: j['employee_id']?.toString(),
        phone: j['phone']?.toString(),
        email: j['email']?.toString(),
        kind: j['kind']?.toString(),
        isAdminFlag: j['is_admin'] == true,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'login': login,
        'name': name,
        'roles': roles,
        'client_id': clientId,
        'employee_id': employeeId,
        'phone': phone,
        'email': email,
        'kind': kind,
        'is_admin': isAdminFlag,
      };

  bool get isClient => roles.contains('client') && clientId != null;
  bool get isStaff => roles.any(const [
        'receiver',
        'cutter',
        'seamstress',
        'storekeeper',
        'admin',
      ].contains);
  bool get isAdmin => roles.contains('admin') || isAdminFlag;
  bool hasRole(String role) => roles.contains(role);
}

/// Состояние авторизации Riverpod: пользователь, токен и признак загрузки.
class AuthState {
  final String? token;
  final AuthUser? user;
  final bool loading;
  final String? error;

  const AuthState({this.token, this.user, this.loading = false, this.error});

  bool get isAuthenticated => token != null && user != null;
  static const initial = AuthState();

  AuthState copyWith({
    String? token,
    AuthUser? user,
    bool? loading,
    String? error,
    bool clearError = false,
  }) =>
      AuthState(
        token: token ?? this.token,
        user: user ?? this.user,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
      );
}


String auditValueText(dynamic value) {
  if (value == null) return '—';
  if (value is bool) return value ? 'да' : 'нет';
  if (value is Map || value is List) return jsonEncode(value);
  return value.toString();
}

List<Map<String, dynamic>> auditDiffRows(dynamic details) {
  if (details is! Map) return const [];
  final oldRaw = details['old'];
  final newRaw = details['new'];
  final old = oldRaw is Map
      ? Map<String, dynamic>.from(oldRaw)
      : <String, dynamic>{};
  final after = newRaw is Map
      ? Map<String, dynamic>.from(newRaw)
      : <String, dynamic>{};
  final keys = <String>{...old.keys, ...after.keys}.toList()..sort();
  final rows = <Map<String, dynamic>>[];
  for (final key in keys) {
    final before = old[key];
    final now = after[key];
    if (before == now) continue;
    rows.add({'field': key, 'old': before, 'new': now});
  }
  return rows;
}
