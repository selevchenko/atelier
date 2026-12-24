/// REST API v2: маршруты, аутентификация, роли, бизнес-операции и отчёты.
library;
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bcrypt/bcrypt.dart';
import 'package:dart_jsonwebtoken/dart_jsonwebtoken.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:postgres/postgres.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'db.dart';

const _roleClient = 'client';
const _roleReceiver = 'receiver';
const _roleCutter = 'cutter';
const _roleSeamstress = 'seamstress';
const _roleStorekeeper = 'storekeeper';
const _roleAdmin = 'admin';

const _staffRoles = [
  _roleReceiver,
  _roleCutter,
  _roleSeamstress,
  _roleStorekeeper,
  _roleAdmin,
];

const _statusLabels = {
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

const _actionLabels = {
  'none': '—',
  'measurement': 'Замер',
  'cutting': 'Раскрой',
  'sewing': 'Пошив',
  'rework': 'Доработка',
  'fitting': 'Примерка',
  'quality_check': 'Проверка',
};

const _roleLabels = {
  'client': 'Клиент',
  'receiver': 'Приёмщик',
  'cutter': 'Закройщик',
  'seamstress': 'Швея',
  'storekeeper': 'Кладовщик',
  'admin': 'Администратор',
};

const _paymentKindLabels = {
  'advance': 'Аванс',
  'final': 'Окончательный платёж',
};

const _paymentMethodLabels = {
  'cash': 'Наличные',
  'card': 'Карта',
  'transfer': 'Перевод',
};

const _purchaseStatusLabels = {
  'created': 'Создана',
  'price_set': 'Цена назначена',
  'awaiting_payment': 'Ожидает оплаты',
  'purchasing': 'Закупка',
  'received': 'На складе',
  'cancelled': 'Отменена',
};

const _noteTypeLabels = {
  'client_wish': 'Пожелание клиента',
  'tech_spec': 'ТЗ',
  'fitting_note': 'Замечание примерки',
  'internal': 'Внутренняя',
};

const _appointmentKindLabels = {
  'measurement': 'Замер',
  'fitting': 'Примерка',
};

const _appointmentStatusLabels = {
  'booked': 'Запланирована',
  'completed': 'Завершена',
  'cancelled': 'Отменена',
  'no_show': 'Неявка',
};

const _ttl = Duration(hours: 8);
const _smsTtl = Duration(minutes: 5);
const _smsAttempts = 5;

/// Исключение REST API v2 с HTTP-статусом и сообщением.
class V2Exception implements Exception {
  final int status;
  final String message;
  V2Exception(this.status, this.message);
}

/// Пользователь API: аккаунт, роли, клиент/сотрудник, телефон, блокировка и сессия.
class V2User {
  final String id;
  final String login;
  final String name;
  final List<String> roles;
  final String? clientId;
  final String? employeeId;
  final String? phone;
  final String? email;
  final bool active;
  final bool employeeActive;
  final String? blockedUntil;
  final String? blockReason;
  final DateTime? activatedAt;
  final String? sessionId;

  const V2User({
    required this.id,
    required this.login,
    required this.name,
    required this.roles,
    required this.active,
    this.employeeActive = true,
    this.blockedUntil,
    this.blockReason,
    this.clientId,
    this.employeeId,
    this.phone,
    this.email,
    this.activatedAt,
    this.sessionId,
  });

  bool get isClient => roles.contains(_roleClient) && clientId != null;
  bool get isStaff => roles.any(_staffRoles.contains);
  bool get isAdmin => roles.contains(_roleAdmin);
  bool get isActivated => activatedAt != null;
  bool get isTemporarilyBlocked => employeeId != null && _isBlockedUntil(blockedUntil);

  /// Обработчик REST API v2: hasAnyRole.
  bool hasAnyRole(List<String> codes) => roles.any(codes.contains);

  /// Обработчик REST API v2: toJson.
  Map<String, dynamic> toJson() => {
        'id': id,
        'login': login,
        'name': name,
        'roles': roles,
        'client_id': clientId,
        'employee_id': employeeId,
        'phone': phone,
        'email': email,
        'kind': isClient ? 'client' : 'employee',
        'is_admin': isAdmin,
        if (employeeId != null) 'employee_active': employeeActive,
        if (blockedUntil != null) 'blocked_until': blockedUntil,
        if (blockReason != null) 'block_reason': blockReason,
      };
}

/// Разобранные claims JWT: subject, jti, срок и роль.
class _Claims {
  final String accountId;
  final String sessionId;
  const _Claims(this.accountId, this.sessionId);
}

Response jsonResponse(Object? body, {int status = 200}) => Response(
      status,
      body: jsonEncode(body),
      headers: {'content-type': 'application/json; charset=utf-8'},
      encoding: utf8,
    );

Response _error(int status, String message) =>
    jsonResponse({'error': message}, status: status);

String _iso(Object? value) {
  if (value == null) return '';
  if (value is DateTime) return value.toUtc().toIso8601String();
  return value.toString();
}


String _timeText(Object? value) {
  if (value == null) return '';
  final m = RegExp(r'(\d{2}:\d{2})').firstMatch(value.toString());
  return m?.group(1) ?? value.toString();
}

String _dateText(Object? value) {
  if (value == null) return '';
  if (value is DateTime) return value.toIso8601String().substring(0, 10);
  final m = RegExp(r'(\d{4}-\d{2}-\d{2})').firstMatch(value.toString());
  return m?.group(1) ?? value.toString();
}

double? _num(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString().replaceAll(',', '.'));
}

int? _int(Object? value) {
  if (value == null) return null;
  if (value is int) return value;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

bool _boolValue(Object? value, [bool fallback = false]) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final v = value.toLowerCase();
    return v == 'true' || v == '1' || v == 'да';
  }
  return fallback;
}

Map<String, dynamic> _map(Object? value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return {};
}

List<dynamic> _list(Object? value) {
  if (value is List) return value;
  return const [];
}

String _trim(Object? value) => value?.toString().trim() ?? '';

String _fio(Map<String, dynamic> row, String prefix) {
  /// Обработчик REST API v2: key.
  String key(String name) => prefix.isEmpty ? name : '${prefix}_$name';
  final parts = [
    row[key('last_name')],
    row[key('first_name')],
    row[key('patronymic')],
  ].whereType<String>().map((e) => e.trim()).where((e) => e.isNotEmpty);
  return parts.join(' ');
}

String _phoneNormalize(String raw) {
  var v = raw.trim().replaceAll(RegExp(r'[^0-9+]'), '');
  if (v.startsWith('8') && v.length == 11) {
    v = '+7${v.substring(1)}';
  } else if (v.startsWith('7') && v.length == 11) {
    v = '+$v';
  }
  return v;
}

String _intString(Object? value) {
  final n = _num(value);
  if (n == null) return '—';
  if (n == n.roundToDouble()) return n.toInt().toString();
  return n.toStringAsFixed(3).replaceAll('.', ',');
}

/// Текущая календарная дата в европейской части России (UTC+3).
String _mskToday() {
  final msk = DateTime.now().toUtc().add(const Duration(hours: 3));
  /// Обработчик REST API v2: two.
  String two(int v) => v.toString().padLeft(2, '0');
  return '${msk.year.toString().padLeft(4, '0')}-${two(msk.month)}-${two(msk.day)}';
}

bool _isBlockedUntil(String? blockedUntil) =>
    blockedUntil != null && blockedUntil.compareTo(_mskToday()) >= 0;

({int limit, int offset}) _pageParams(Request req,
    {int defaultLimit = 100, int maxLimit = 500}) {
  final qp = req.url.queryParameters;
  final limit = (_int(qp['limit']) ?? defaultLimit).clamp(1, maxLimit);
  final offset = (_int(qp['offset']) ?? 0).clamp(0, 1000000);
  return (limit: limit, offset: offset);
}

({List<ResultRow> rows, bool hasMore}) _trimPageRows(
    Result result, ({int limit, int offset}) page) {
  final rows = result.toList();
  final hasMore = rows.length > page.limit;
  if (hasMore) rows.removeLast();
  return (rows: rows, hasMore: hasMore);
}

DateTime _mskNow() => DateTime.now().toUtc().add(const Duration(hours: 3));

bool _isIsoDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final d = DateTime.tryParse(value);
  if (d == null) return false;
  /// Обработчик REST API v2: two.
  String two(int v) => v.toString().padLeft(2, '0');
  return d.year.toString().padLeft(4, '0') == value.substring(0, 4) &&
      two(d.month) == value.substring(5, 7) &&
      two(d.day) == value.substring(8, 10);
}

/// Простой ограничитель частоты для учебного однопроцессного API.
final Map<String, List<DateTime>> _rateBuckets = {};

bool _rateLimited(String key, int max, Duration window) {
  final now = DateTime.now();
  final bucket = _rateBuckets.putIfAbsent(key, () => []);
  bucket.removeWhere((t) => now.difference(t) > window);
  if (bucket.length >= max) return true;
  bucket.add(now);
  if (_rateBuckets.length > 5000) {
    _rateBuckets.removeWhere((_, v) {
      v.removeWhere((t) => now.difference(t) > window);
      return v.isEmpty;
    });
  }
  return false;
}

/// REST API v2: обработчики маршрутов, аутентификация, роли, идемпотентность, отчёты и аудит.
class ApiV2 {
  final Db db;
  final String secret;
  final File pdfFont;
  final bool smsDebug;
  final List<String> allowedOrigins;

  ApiV2(
    this.db, {
    required this.secret,
    required this.pdfFont,
    this.smsDebug = false,
    this.allowedOrigins = const [],
  });

  final Random _random = Random.secure();

  // ------------------------------------------------------------- helpers
  Future<Map<String, dynamic>> _json(Request req) async {
    const maxBody = 1024 * 1024;
    final declared = req.contentLength;
    if (declared != null && declared > maxBody) {
      throw V2Exception(413, 'Слишком большой запрос');
    }
    final text = await req.readAsString();
    if (text.length > maxBody) {
      throw V2Exception(413, 'Слишком большой запрос');
    }
    if (text.trim().isEmpty) return {};
    final decoded = jsonDecode(text);
    if (decoded is Map) return Map<String, dynamic>.from(decoded);
    throw V2Exception(422, 'Ожидается JSON-объект');
  }

  Future<Response> _public(
      Future<Response> Function(Session s) action) async {
    try {
      return await db.tx('', action);
    } catch (e) {
      return _errorResponse(e);
    }
  }

  Future<Response> _authorized(
    Request req,
    Future<Response> Function(Session s, V2User user) action,
  ) async {
    final claims = _claimsFromRequest(req);
    if (claims == null) {
      return _error(401, 'Требуется вход');
    }
    try {
      return await db.tx(claims.accountId, (s) async {
        final session = await s.execute(
          sql('''SELECT 1
                   FROM atelier.session
                  WHERE id = @jti:uuid
                    AND account_id = @sub:uuid
                    AND revoked_at IS NULL
                    AND expires_at > now()'''),
          parameters: {'jti': claims.sessionId, 'sub': claims.accountId},
        );
        if (session.isEmpty) {
          throw V2Exception(401, 'Сессия завершена. Войдите заново');
        }
        final user = await _loadUser(s, claims.accountId,
            sessionId: claims.sessionId);
        if (user == null || !user.active) {
          throw V2Exception(403, 'Учётная запись заблокирована или не найдена');
        }
        if (user.employeeId != null && !user.employeeActive) {
          throw V2Exception(403, 'Учётная запись сотрудника деактивирована');
        }
        if (user.isTemporarilyBlocked) {
          throw V2Exception(403,
              'Сотрудник временно заблокирован до ${user.blockedUntil}');
        }
        if (user.isClient && !user.isActivated) {
          throw V2Exception(403, 'Аккаунт не активирован');
        }
        return action(s, user);
      });
    } catch (e) {
      return _errorResponse(e);
    }
  }

  Response _errorResponse(Object e) {
    if (e is V2Exception) {
      return _error(e.status, e.message);
    }
    if (e is ServerException) {
      final code = e.code;
      final message = e.message;
      switch (code) {
        case '42501':
          return _error(403, message.isEmpty ? 'Недостаточно прав' : message);
        case 'P0002':
          return _error(404, message.isEmpty ? 'Запись не найдена' : message);
        case 'P0001':
          return _error(409, message.isEmpty ? 'Операция недоступна' : message);
        case '23505':
          return _error(409, 'Такая запись уже существует');
        case '23503':
          return _error(409, 'Связанная запись не найдена');
        case '23514':
        case '22023':
        case '22007':
        case '22008':
        case '22P02':
          return _error(
              422, message.isEmpty ? 'Некорректные данные' : message);
        case '55000':
          return _error(409, 'Запись изменить нельзя');
        default:
          stderr.writeln('API v2 database error [$code]: $message');
          return _error(500, 'Ошибка сервера');
      }
    }
    if (e is PgException) {
      stderr.writeln('API v2 database error: $e');
      return _error(500, 'Ошибка сервера');
    }
    if (e is FormatException) {
      return _error(422, 'Некорректный формат данных');
    }
    stderr.writeln('API v2 error: $e');
    return _error(500, 'Ошибка сервера');
  }

  _Claims? _claimsFromRequest(Request req) {
    final raw = req.headers['authorization'];
    if (raw == null || !raw.toLowerCase().startsWith('bearer ')) {
      return null;
    }
    final token = raw.substring(7).trim();
    if (token.isEmpty) return null;
    try {
      final jwt = JWT.verify(token, SecretKey(secret));
      final payload = jwt.payload;
      if (payload is! Map) return null;
      final sub = payload['sub'];
      final jti = payload['jti'];
      if (sub is! String || jti is! String) return null;
      return _Claims(sub, jti);
    } catch (_) {
      return null;
    }
  }

  String _sign(String accountId, String sessionId) {
    return JWT({'sub': accountId, 'jti': sessionId})
        .sign(SecretKey(secret), expiresIn: _ttl);
  }

  Future<String> _createSession(Session s, String accountId) async {
    final r = await s.execute(
      sql('''INSERT INTO atelier.session (id, account_id, expires_at)
             VALUES (gen_random_uuid(), @account:uuid,
                     now() + interval '8 hours')
             RETURNING id::text'''),
      parameters: {'account': accountId},
    );
    return r.first[0] as String;
  }

  Future<void> _auditAuth(
    Session s,
    String accountId,
    String action, [
    Map<String, dynamic>? details,
  ]) async {
    await s.execute(
      sql('''SELECT atelier.fn_audit_auth(@account:uuid, @action:text,
                                        @details:text::jsonb)'''),
      parameters: {
        'account': accountId,
        'action': action,
        'details': jsonEncode(details ?? <String, dynamic>{}),
      },
    );
  }

  Future<V2User?> _loadUser(Session s, String accountId,
      {String? sessionId}) async {
    final r = await s.execute(
      sql('''
        SELECT a.id::text AS id, a.login, a.active, a.activated_at,
               a.client_id::text AS client_id,
               a.employee_id::text AS employee_id,
               COALESCE(e.active, true) AS employee_active,
               to_char(a.blocked_until, 'YYYY-MM-DD') AS blocked_until,
               a.block_reason,
               COALESCE(NULLIF(btrim(concat_ws(' ', c.last_name, c.first_name,
                                                c.patronymic)), ''),
                        NULLIF(btrim(concat_ws(' ', e.last_name, e.first_name,
                                                e.patronymic)), ''),
                        a.login) AS name,
               COALESCE(c.phone, e.phone) AS phone,
               COALESCE(c.email, e.email) AS email,
               COALESCE((
                   SELECT json_agg(rr.code ORDER BY
                       CASE WHEN rr.code = 'admin' THEN 0 ELSE 1 END,
                       rr.code)
                     FROM atelier.account_role ar
                     JOIN atelier.role rr ON rr.id = ar.role_id
                    WHERE ar.account_id = a.id
               ), '[]'::json)::text AS roles_json
          FROM atelier.account a
          LEFT JOIN atelier.client c ON c.id = a.client_id
          LEFT JOIN atelier.employee e ON e.id = a.employee_id
         WHERE a.id = @id:uuid
      '''),
      parameters: {'id': accountId},
    );
    if (r.isEmpty) return null;
    final m = r.first.toColumnMap();
    final roles = (jsonDecode((m['roles_json'] as String?) ?? '[]') as List)
        .map((e) => e.toString())
        .toList();
    return V2User(
      id: m['id'] as String,
      login: m['login'] as String,
      name: (m['name'] as String?)?.trim().isNotEmpty == true
          ? (m['name'] as String).trim()
          : m['login'] as String,
      roles: roles,
      clientId: m['client_id'] as String?,
      employeeId: m['employee_id'] as String?,
      phone: m['phone'] as String?,
      email: m['email'] as String?,
      active: m['active'] as bool,
      employeeActive: (m['employee_active'] as bool?) ?? true,
      blockedUntil: m['blocked_until'] as String?,
      blockReason: m['block_reason'] as String?,
      activatedAt: m['activated_at'] as DateTime?,
      sessionId: sessionId,
    );
  }

  void _requireRoles(V2User user, List<String> roles) {
    if (!user.hasAnyRole(roles)) {
      throw V2Exception(403, 'Недостаточно прав');
    }
  }

  Future<Response> _sendCode(Request req, String purpose) async {
    final body = await _json(req);
    final phone = _phoneNormalize(_trim(body['phone']));
    if (phone.isEmpty) {
      throw V2Exception(422, 'Укажите телефон в формате +7 999 000-00-01.');
    }
    if (_rateLimited('sms:$purpose:$phone', 5,
        const Duration(minutes: 15))) {
      throw V2Exception(429, 'Слишком много запросов кода. Повторите позже');
    }
    return _public((s) async {
      final r = await s.execute(
        sql('''
          SELECT a.id::text AS id, a.activated_at
            FROM atelier.account a
            JOIN atelier.client c ON c.id = a.client_id
           WHERE c.phone = @phone:text
             AND a.active
        '''),
        parameters: {'phone': phone},
      );
      if (r.isEmpty) {
        throw V2Exception(404, 'Обратитесь в ателье');
      }
      final row = r.first.toColumnMap();
      final accountId = row['id'] as String;
      final activated = row['activated_at'] != null;

      if (purpose == 'activation' && activated) {
        throw V2Exception(409,
            'Аккаунт уже активирован. Войдите по телефону и паролю');
      }
      if (purpose == 'password_reset' && !activated) {
        throw V2Exception(409,
            'Аккаунт не активирован. Сначала активируйте его по SMS');
      }

      await s.execute(sql('''
        DELETE FROM atelier.sms_code
         WHERE expires_at <= now() OR consumed_at IS NOT NULL
      '''));
      final code =
          (100000 + _random.nextInt(900000)).toString(); // 6 цифр
      final hash = BCrypt.hashpw(code, BCrypt.gensalt(logRounds: 10));
      await s.execute(
        sql('''UPDATE atelier.sms_code
                  SET consumed_at = now()
                WHERE account_id = @account:uuid
                  AND purpose = @purpose:text::atelier.sms_purpose
                  AND consumed_at IS NULL'''),
        parameters: {'account': accountId, 'purpose': purpose},
      );
      await s.execute(
        sql('''INSERT INTO atelier.sms_code
                   (id, account_id, purpose, code_hash, expires_at)
               VALUES (gen_random_uuid(), @account:uuid,
                       @purpose:text::atelier.sms_purpose, @hash:text,
                       now() + interval '5 minutes')'''),
        parameters: {
          'account': accountId,
          'purpose': purpose,
          'hash': hash,
        },
      );
      return jsonResponse({
        'ok': true,
        'purpose': purpose,
        'expires_in_seconds': _smsTtl.inSeconds,
        if (smsDebug) 'debug_code': code,
      });
    });
  }

  Future<({bool ok, String? error})> _checkSmsCode(
    Session s,
    String accountId,
    String purpose,
    String code,
  ) async {
    final r = await s.execute(
      sql('''
        SELECT id::text AS id, code_hash, attempts
          FROM atelier.sms_code
         WHERE account_id = @account:uuid
           AND purpose = @purpose:text::atelier.sms_purpose
           AND consumed_at IS NULL
           AND expires_at > now()
         ORDER BY created_at DESC
         LIMIT 1
      '''),
      parameters: {'account': accountId, 'purpose': purpose},
    );
    if (r.isEmpty) {
      return (ok: false, error: 'Срок действия кода истёк или код не запрашивался. Запросите новый код.');
    }
    final row = r.first.toColumnMap();
    final attempts = row['attempts'] as int;
    if (attempts >= _smsAttempts) {
      return (ok: false, error: 'Превышено число попыток. Запросите новый код');
    }
    bool valid;
    try {
      valid = BCrypt.checkpw(code, row['code_hash'] as String);
    } catch (_) {
      valid = false;
    }
    if (!valid) {
      await s.execute(
        sql('''UPDATE atelier.sms_code
                  SET attempts = attempts + 1
                WHERE id = @id:uuid'''),
        parameters: {'id': row['id']},
      );
      return (ok: false, error: 'Код подтверждения неверный. Проверьте 4 цифры из SMS и срок действия кода.');
    }
    await s.execute(
      sql('''UPDATE atelier.sms_code
                SET consumed_at = now()
              WHERE id = @id:uuid'''),
      parameters: {'id': row['id']},
    );
    return (ok: true, error: null);
  }

  /// Обработчик REST API v2: health.
  Future<Response> health(Request req) async {
    try {
      await db.tx('', (s) async {
        await s.execute(sql('SELECT 1'));
        return true;
      });
      return jsonResponse({'ok': true, 'db': true});
    } catch (_) {
      return jsonResponse({'ok': false, 'db': false}, status: 503);
    }
  }

  // ------------------------------------------------------------- auth routes
  /// Обработчик REST API v2: login.
  Future<Response> login(Request req) async {
    final body = await _json(req);
    final rawLogin = _trim(body['login'] ?? body['phone']);
    final password = _trim(body['password']);
    if (rawLogin.isEmpty || password.isEmpty) {
      throw V2Exception(422, 'Укажите телефон или логин и пароль. Поля не могут быть пустыми.');
    }
    final loginKey = RegExp(r'[0-9]').hasMatch(rawLogin)
        ? _phoneNormalize(rawLogin)
        : rawLogin.toLowerCase();
    if (_rateLimited('login:$loginKey', 20, const Duration(minutes: 10))) {
      throw V2Exception(429, 'Слишком много попыток входа. Повторите позже');
    }
    return _public((s) async {
      var r = await s.execute(
        sql('''SELECT a.id::text AS id, a.password_hash, a.active, a.activated_at,
                      a.client_id::text AS client_id,
                      a.employee_id::text AS employee_id,
                      COALESCE(e.active, true) AS employee_active,
                      to_char(a.blocked_until, 'YYYY-MM-DD') AS blocked_until
                 FROM atelier.account a
                 LEFT JOIN atelier.employee e ON e.id = a.employee_id
                WHERE a.login = @login:text'''),
        parameters: {'login': rawLogin},
      );
      var usedLogin = rawLogin;
      if (r.isEmpty && RegExp(r'[0-9]').hasMatch(rawLogin)) {
        final phone = _phoneNormalize(rawLogin);
        if (phone != rawLogin) {
          r = await s.execute(
            sql('''SELECT a.id::text AS id, a.password_hash, a.active,
                          a.activated_at, a.client_id::text AS client_id,
                          a.employee_id::text AS employee_id,
                          COALESCE(e.active, true) AS employee_active,
                          to_char(a.blocked_until, 'YYYY-MM-DD') AS blocked_until
                     FROM atelier.account a
                     LEFT JOIN atelier.employee e ON e.id = a.employee_id
                    WHERE a.login = @login:text'''),
            parameters: {'login': phone},
          );
          usedLogin = phone;
        }
      }
      if (r.isEmpty) {
        throw V2Exception(401, 'Телефон/логин или пароль указаны неверно. Проверьте раскладку и регистр.');
      }
      final row = r.first.toColumnMap();
      final hash = row['password_hash'] as String?;
      if (hash == null) {
        if (row['client_id'] != null) {
          throw V2Exception(403,
              'Аккаунт не активирован. Запросите SMS-код');
        }
        throw V2Exception(401, 'Телефон/логин или пароль указаны неверно. Проверьте раскладку и регистр.');
      }
      bool ok;
      try {
        ok = BCrypt.checkpw(password, hash);
      } catch (_) {
        ok = false;
      }
      if (!ok) {
        throw V2Exception(401, 'Телефон/логин или пароль указаны неверно. Проверьте раскладку и регистр.');
      }
      await s.execute(sql('''
        DELETE FROM atelier.session
         WHERE expires_at <= now() OR revoked_at IS NOT NULL
      '''));
      if (!(row['active'] as bool)) {
        throw V2Exception(403, 'Учётная запись заблокирована');
      }
      if (row['employee_id'] != null && row['employee_active'] == false) {
        throw V2Exception(403, 'Учётная запись сотрудника деактивирована');
      }
      if (_isBlockedUntil(row['blocked_until'] as String?)) {
        throw V2Exception(403,
            'Сотрудник временно заблокирован до ${row['blocked_until']}');
      }
      if (row['client_id'] != null && row['activated_at'] == null) {
        throw V2Exception(403, 'Аккаунт не активирован. Запросите SMS-код');
      }
      final accountId = row['id'] as String;
      final sessionId = await _createSession(s, accountId);
      final token = _sign(accountId, sessionId);
      final user = await _loadUser(s, accountId, sessionId: sessionId);
      await _auditAuth(s, accountId, 'login', {'login': usedLogin});
      return jsonResponse({
        'token': token,
        'account': user!.toJson(),
        'login': usedLogin,
      });
    });
  }

  /// Обработчик REST API v2: me.
  Future<Response> me(Request req) {
    return _authorized(req, (s, user) async {
      return jsonResponse({'account': user.toJson()});
    });
  }

  /// Обработчик REST API v2: logout.
  Future<Response> logout(Request req) {
    return _authorized(req, (s, user) async {
      await s.execute(
        sql('''UPDATE atelier.session
                  SET revoked_at = now()
                WHERE id = @jti:uuid'''),
        parameters: {'jti': user.sessionId},
      );
      await _auditAuth(s, user.id, 'logout');
      return jsonResponse({'ok': true});
    });
  }

  /// Обработчик REST API v2: requestActivation.
  Future<Response> requestActivation(Request req) => _sendCode(req, 'activation');

  /// Обработчик REST API v2: requestPasswordReset.
  Future<Response> requestPasswordReset(Request req) =>
      _sendCode(req, 'password_reset');

  /// Обработчик REST API v2: confirmActivation.
  Future<Response> confirmActivation(Request req) async {
    final body = await _json(req);
    final phone = _phoneNormalize(_trim(body['phone']));
    final code = _trim(body['code']);
    final password = _trim(body['password']);
    if (phone.isEmpty || code.isEmpty) {
      throw V2Exception(422, 'Укажите телефон и код подтверждения из SMS.');
    }
    if (password.length < 8) {
      throw V2Exception(422, 'Пароль должен быть не короче 8 символов');
    }

    return _public((s) async {
      final r = await s.execute(
        sql('''
          SELECT a.id::text AS id, a.activated_at
            FROM atelier.account a
            JOIN atelier.client c ON c.id = a.client_id
           WHERE c.phone = @phone:text
             AND a.active
        '''),
        parameters: {'phone': phone},
      );
      if (r.isEmpty) {
        throw V2Exception(404, 'Обратитесь в ателье');
      }
      final accountId = r.first.toColumnMap()['id'] as String;
      if (r.first.toColumnMap()['activated_at'] != null) {
        throw V2Exception(409,
            'Аккаунт уже активирован. Войдите по телефону и паролю');
      }

      final check = await _checkSmsCode(s, accountId, 'activation', code);
      if (!check.ok) {
        return _error(422, check.error ?? 'Код подтверждения неверный. Проверьте 4 цифры из SMS и срок действия кода.');
      }

      final hash = BCrypt.hashpw(password, BCrypt.gensalt(logRounds: 10));
      await s.execute(
        sql('''UPDATE atelier.account
                  SET password_hash = @hash:text,
                      activated_at = now()
                WHERE id = @id:uuid'''),
        parameters: {'hash': hash, 'id': accountId},
      );
      final sessionId = await _createSession(s, accountId);
      final token = _sign(accountId, sessionId);
      final user = await _loadUser(s, accountId, sessionId: sessionId);
      await _auditAuth(s, accountId, 'client.activation');
      return jsonResponse({'token': token, 'account': user!.toJson()});
    });
  }

  /// Обработчик REST API v2: confirmPasswordReset.
  Future<Response> confirmPasswordReset(Request req) async {
    final body = await _json(req);
    final phone = _phoneNormalize(_trim(body['phone']));
    final code = _trim(body['code']);
    final password = _trim(body['password']);
    if (phone.isEmpty || code.isEmpty) {
      throw V2Exception(422, 'Укажите телефон и код подтверждения из SMS.');
    }
    if (password.length < 8) {
      throw V2Exception(422, 'Пароль должен быть не короче 8 символов');
    }
    return _public((s) async {
      final r = await s.execute(
        sql('''
          SELECT a.id::text AS id, a.activated_at
            FROM atelier.account a
            JOIN atelier.client c ON c.id = a.client_id
           WHERE c.phone = @phone:text
             AND a.active
        '''),
        parameters: {'phone': phone},
      );
      if (r.isEmpty) {
        throw V2Exception(404, 'Обратитесь в ателье');
      }
      final accountId = r.first.toColumnMap()['id'] as String;
      if (r.first.toColumnMap()['activated_at'] == null) {
        throw V2Exception(409, 'Аккаунт не активирован');
      }
      final check = await _checkSmsCode(s, accountId, 'password_reset', code);
      if (!check.ok) {
        return _error(422, check.error ?? 'Код подтверждения неверный. Проверьте 4 цифры из SMS и срок действия кода.');
      }
      final hash = BCrypt.hashpw(password, BCrypt.gensalt(logRounds: 10));
      await s.execute(
        sql('''UPDATE atelier.account
                  SET password_hash = @hash:text
                WHERE id = @id:uuid'''),
        parameters: {'hash': hash, 'id': accountId},
      );
      await s.execute(
        sql('''UPDATE atelier.session
                  SET revoked_at = now()
                WHERE account_id = @id:uuid
                  AND revoked_at IS NULL'''),
        parameters: {'id': accountId},
      );
      await _auditAuth(s, accountId, 'password.reset');
      return jsonResponse({'ok': true});
    });
  }

  // ------------------------------------------------------------- catalog
  /// Обработчик REST API v2: catalog.
  Future<Response> catalog(Request req) {
    return _public((s) async {
      final r = await s.execute(sql('''
        SELECT id::text AS id, code, kind::text AS kind, name, category,
               description, approx_work_price, duration_days,
               requires_measurement, active
          FROM atelier.card
         WHERE active
         ORDER BY kind, category NULLS LAST, name
      '''));
      return jsonResponse({
        'items': r.map((e) {
          final m = e.toColumnMap();
          return _cardSummary(m);
        }).toList()
      });
    });
  }

  /// Обработчик REST API v2: catalogCard.
  Future<Response> catalogCard(Request req, String id) {
    return _public((s) async {
      final r = await s.execute(
        sql('''
          SELECT id::text AS id, code, kind::text AS kind, name, category,
                 description, approx_work_price, duration_days,
                 requires_measurement, active
            FROM atelier.card
           WHERE id = @id:uuid AND active
        '''),
        parameters: {'id': id},
      );
      if (r.isEmpty) throw V2Exception(404, 'Карточка не найдена');
      final card = _cardSummary(r.first.toColumnMap());
      final fields = await s.execute(
        sql('''SELECT id::text AS id, name, unit, hint, field_type::text AS field_type,
                      required, sort_order
                 FROM atelier.card_measurement_field
                WHERE card_id = @id:uuid
                ORDER BY sort_order, name'''),
        parameters: {'id': id},
      );
      final norms = await s.execute(
        sql('''SELECT m.id::text AS material_id, m.name, m.unit, n.quantity,
                      m.price
                 FROM atelier.card_material_norm n
                 JOIN atelier.material m ON m.id = n.material_id
                WHERE n.card_id = @id:uuid
                ORDER BY m.name'''),
        parameters: {'id': id},
      );
      card['fields'] = fields.map((e) {
        final m = e.toColumnMap();
        return {
          'id': m['id'],
          'name': m['name'],
          'unit': m['unit'],
          'hint': m['hint'],
          'field_type': m['field_type'],
          'required': m['required'],
          'sort_order': m['sort_order'],
        };
      }).toList();
      card['norms'] = norms.map((e) {
        final m = e.toColumnMap();
        return {
          'material_id': m['material_id'],
          'name': m['name'],
          'unit': m['unit'],
          'quantity': _num(m['quantity']),
          'price': _num(m['price']),
        };
      }).toList();
      return jsonResponse(card);
    });
  }

  Map<String, dynamic> _cardSummary(Map<String, dynamic> m) => {
        'id': m['id'],
        'code': m['code'],
        'kind': m['kind'],
        'name': m['name'],
        'category': m['category'],
        'description': m['description'],
        'approx_work_price': _num(m['approx_work_price']),
        'duration_days': m['duration_days'],
        'requires_measurement': m['requires_measurement'],
        'active': m['active'],
      };

  // ------------------------------------------------------------- clients
  /// Обработчик REST API v2: clients.
  Future<Response> clients(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleReceiver, _roleAdmin]);
      final query = _trim(req.url.queryParameters['query']);
      final page = _pageParams(req, defaultLimit: 50);
      final r = await s.execute(
        sql('''
          SELECT c.id::text AS id, c.last_name, c.first_name, c.patronymic,
                 c.phone, c.email, c.consent_pd, c.created_at,
                 a.id::text AS account_id, a.activated_at, a.active AS account_active
            FROM atelier.client c
            JOIN atelier.account a ON a.client_id = c.id
           WHERE (@query:text = ''
                  OR c.phone ILIKE '%' || @query:text || '%'
                  OR c.last_name ILIKE '%' || @query:text || '%'
                  OR c.first_name ILIKE '%' || @query:text || '%')
           ORDER BY c.last_name, c.first_name
           LIMIT @limit:int OFFSET @offset:int
        '''),
        parameters: {
          'query': query,
          'limit': page.limit + 1,
          'offset': page.offset,
        },
      );
      final pageRows = _trimPageRows(r, page);
      return jsonResponse({
        'items': pageRows.rows.map((e) {
          final m = e.toColumnMap();
          return {
            'id': m['id'],
            'name': _fio(m, ''),
            'last_name': m['last_name'],
            'first_name': m['first_name'],
            'patronymic': m['patronymic'],
            'phone': m['phone'],
            'email': m['email'],
            'consent_pd': m['consent_pd'],
            'account_id': m['account_id'],
            'activated': m['activated_at'] != null,
            'account_active': m['account_active'],
            'created_at': _iso(m['created_at']),
          };
        }).toList(),
        'limit': page.limit,
        'offset': page.offset,
        'has_more': pageRows.hasMore,
      });
    });
  }

  /// Обработчик REST API v2: createClient.
  Future<Response> createClient(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleReceiver, _roleAdmin]);
      final body = await _json(req);
      final lastName = _trim(body['last_name']);
      final firstName = _trim(body['first_name']);
      final phone = _phoneNormalize(_trim(body['phone']));
      final email = _trim(body['email']);
      final patronymic = _trim(body['patronymic']);
      if (lastName.isEmpty || firstName.isEmpty || phone.isEmpty) {
        throw V2Exception(422, 'Укажите фамилию, имя и телефон');
      }
      if (!RegExp(r'^\+?[0-9][0-9 ()-]{9,19}$').hasMatch(phone)) {
        throw V2Exception(422, 'Телефон должен быть в формате +7 999 000-00-01.');
      }
      final consent = _boolValue(body['consent_pd'], false);
      final clientRes = await s.execute(
        sql('''
          INSERT INTO atelier.client
              (id, last_name, first_name, patronymic, phone, email,
               address, consent_pd, consent_at)
          VALUES
              (gen_random_uuid(), @last:text, @first:text,
               NULLIF(@patronymic:text, ''), @phone:text,
               NULLIF(@email:text, ''), NULLIF(@address:text, ''),
               @consent:boolean,
               CASE WHEN @consent:boolean THEN now() ELSE NULL END)
          RETURNING id::text AS id, last_name, first_name, patronymic,
                    phone, email, consent_pd, created_at
        '''),
        parameters: {
          'last': lastName,
          'first': firstName,
          'patronymic': patronymic,
          'phone': phone,
          'email': email,
          'address': _trim(body['address']),
          'consent': consent,
        },
      );
      final client = clientRes.first.toColumnMap();
      final clientId = client['id'] as String;
      final accountRes = await s.execute(
        sql('''
          INSERT INTO atelier.account
              (id, login, password_hash, client_id, active, activated_at)
          VALUES (gen_random_uuid(), @login:text, NULL, @client:uuid, true, NULL)
          RETURNING id::text AS id
        '''),
        parameters: {'login': phone, 'client': clientId},
      );
      final accountId = accountRes.first[0] as String;
      await s.execute(
        sql('''INSERT INTO atelier.account_role (account_id, role_id)
               SELECT @account:uuid, id FROM atelier.role WHERE code = 'client'
               ON CONFLICT DO NOTHING'''),
        parameters: {'account': accountId},
      );
      return jsonResponse({
        'client': {
          'id': clientId,
          'name': _fio(client, ''),
          'last_name': client['last_name'],
          'first_name': client['first_name'],
          'patronymic': client['patronymic'],
          'phone': client['phone'],
          'email': client['email'],
          'consent_pd': client['consent_pd'],
          'created_at': _iso(client['created_at']),
        },
        'account': {
          'id': accountId,
          'login': phone,
          'activated': false,
        },
      }, status: 201);
    });
  }

  // ------------------------------------------------------------- orders
  /// Обработчик REST API v2: listOrders.
  Future<Response> listOrders(Request req) {
    return _authorized(req, (s, user) async {
      if (user.hasAnyRole([_roleStorekeeper]) && !user.isAdmin) {
        throw V2Exception(403, 'Кладовщик не видит заказы');
      }
      final scope = _trim(req.url.queryParameters['scope']);
      final statusFilter = _trim(req.url.queryParameters['status']);
      if (statusFilter.isNotEmpty && !_statusLabels.containsKey(statusFilter)) {
        throw V2Exception(422, 'Неизвестный статус заказа');
      }

      final where = <String>[];
      final params = <String, Object?>{};
      if (user.isClient) {
        where.add('o.client_id = @client:uuid');
        params['client'] = user.clientId!;
      } else if (user.isAdmin || user.roles.contains(_roleReceiver)) {
        // все заказы
      } else if (user.roles.contains(_roleCutter)) {
        where.add('''(o.cutter_id = @emp:uuid
            OR (o.cutter_id IS NULL AND o.status NOT IN
                ('created', 'awaiting_payment', 'awaiting_materials', 'cancelled'))
            OR EXISTS (SELECT 1 FROM atelier.order_status_history h
                        WHERE h.order_id = o.id AND h.employee_id = @emp:uuid)
            OR EXISTS (SELECT 1 FROM atelier.appointment a
                        WHERE a.order_id = o.id AND a.cutter_id = @emp:uuid))''');
        params['emp'] = user.employeeId;
      } else if (user.roles.contains(_roleSeamstress)) {
        where.add('''(o.status IN ('in_progress', 'quality_check')
            OR EXISTS (SELECT 1 FROM atelier.order_status_history h
                        WHERE h.order_id = o.id AND h.employee_id = @emp:uuid))''');
        params['emp'] = user.employeeId;
      } else {
        throw V2Exception(403, 'Недостаточно прав');
      }

      if (statusFilter.isNotEmpty) {
        where.add('o.status = @status:text::atelier.order_status');
        params['status'] = statusFilter;
      } else {
        final effectiveScope = scope.isNotEmpty
            ? scope
            : (user.isClient ? 'all' : 'active');
        if (effectiveScope == 'active') {
          where.add("o.status NOT IN ('issued', 'cancelled')");
        } else if (effectiveScope == 'completed') {
          where.add("o.status = 'issued'");
        } else if (effectiveScope != 'all') {
          throw V2Exception(422, 'Неизвестный фильтр заказов');
        }
      }

      final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
      final page = _pageParams(req, defaultLimit: 100);
      final r = await s.execute(
        sql('''
          SELECT o.id::text AS id, o.number, o.status::text AS status,
                 o.current_action::text AS current_action,
                 o.requires_measurement, o.responsible_role_code,
                 o.created_at, o.updated_at, o.issued_at,
                 o.materials_total, o.work_estimated, o.advance_required,
                 o.final_work_price, o.final_total,
                 o.cutter_id::text AS cutter_id,
                 c.last_name AS client_last_name,
                 c.first_name AS client_first_name,
                 c.patronymic AS client_patronymic,
                 c.phone AS client_phone,
                 ec.last_name AS cutter_last_name,
                 ec.first_name AS cutter_first_name,
                 ec.patronymic AS cutter_patronymic,
                 (SELECT COALESCE(SUM(p.amount), 0)
                    FROM atelier.payment p
                   WHERE p.order_id = o.id) AS paid_total,
                 (SELECT g.name FROM atelier.order_garment g
                   WHERE g.order_id = o.id LIMIT 1) AS garment_name
            FROM atelier.customer_order o
            JOIN atelier.client c ON c.id = o.client_id
            LEFT JOIN atelier.employee ec ON ec.id = o.cutter_id
            $whereSql
           ORDER BY o.created_at DESC
           LIMIT @limit:int OFFSET @offset:int
        '''),
        parameters: {
          ...params,
          'limit': page.limit + 1,
          'offset': page.offset,
        },
      );

      final pageRows = _trimPageRows(r, page);
      return jsonResponse({
        'items': pageRows.rows.map((e) {
          final m = e.toColumnMap();
          final paid = _num(m['paid_total']) ?? 0;
          final finalTotal = _num(m['final_total']);
          final balance = finalTotal == null ? null : finalTotal - paid;
          final showClientNames = user.isClient ||
              user.isAdmin ||
              user.roles.contains(_roleReceiver) ||
              user.roles.contains(_roleCutter);
          return {
            'id': m['id'],
            'number': m['number'],
            'status': m['status'],
            'status_label': _statusLabels[m['status']] ?? m['status'],
            'current_action': m['current_action'],
            'current_action_label':
                _actionLabels[m['current_action']] ?? m['current_action'],
            'requires_measurement': m['requires_measurement'],
            'responsible_role_code': m['responsible_role_code'],
            'responsible_role_label':
                _roleLabels[m['responsible_role_code']] ??
                    m['responsible_role_code'],
            'created_at': _iso(m['created_at']),
            'updated_at': _iso(m['updated_at']),
            'issued_at': m['issued_at'] == null ? null : _iso(m['issued_at']),
            'client_name':
                showClientNames ? _fio(m, 'client') : null,
            'client_phone':
                showClientNames && user.roles.contains(_roleReceiver) ||
                        showClientNames && user.isAdmin
                    ? m['client_phone']
                    : null,
            'cutter_name': user.isClient
                ? null
                : _fio(m, 'cutter').isEmpty
                    ? null
                    : _fio(m, 'cutter'),
            'garment_name': m['garment_name'],
            'materials_total': _num(m['materials_total']),
            'work_estimated': _num(m['work_estimated']),
            'advance_required': _num(m['advance_required']),
            'final_work_price': _num(m['final_work_price']),
            'final_total': finalTotal,
            'paid_total': paid,
            'balance': balance,
          };
        }).toList(),
        'limit': page.limit,
        'offset': page.offset,
        'has_more': pageRows.hasMore,
      });
    });
  }

  /// Обработчик REST API v2: orderDetail.
  Future<Response> orderDetail(Request req, String id) {
    return _authorized(req, (s, user) async {
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: createOrder.
  Future<Response> createOrder(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleReceiver, _roleAdmin]);
      final body = await _json(req);
      final key = _trim(req.headers['idempotency-key'] ?? body['idempotency_key']);
      final clientId = _trim(body['client_id']);
      if (clientId.isEmpty) throw V2Exception(422, 'Выберите клиента');

      final garmentCardId = _trim(body['garment_card_id']);
      final cutterId = _trim(body['cutter_id']);
      final services = _list(body['services']);
      final extras = _list(body['extra_materials']);

      var existed = false;
      if (key.isNotEmpty) {
        final existing = await s.execute(
          sql('''SELECT 1 FROM atelier.customer_order
                   WHERE idempotency_key = @key:text'''),
          parameters: {'key': key},
        );
        existed = existing.isNotEmpty;
      }

      final r = await s.execute(
        sql('''
          SELECT atelier.fn_create_order(
              @client:uuid,
              NULLIF(@cutter:text, '')::uuid,
              NULLIF(@garment:text, '')::uuid,
              NULLIF(@repair_name:text, ''),
              NULLIF(@repair_description:text, ''),
              @services:text::jsonb,
              @extras:text::jsonb,
              NULLIF(@key:text, '')) AS id
        '''),
        parameters: {
          'client': clientId,
          'cutter': cutterId,
          'garment': garmentCardId,
          'repair_name': _trim(body['repair_name']),
          'repair_description': _trim(body['repair_description']),
          'services': jsonEncode(services),
          'extras': jsonEncode(extras),
          'key': key,
        },
      );
      final orderId = r.first[0] as String;
      if (!existed) await _notifyPurchaseRequests(s, orderId);
      return jsonResponse(await _loadOrderDetail(s, user, orderId), status: 201);
    });
  }

  /// Обработчик REST API v2: cancelOrder.
  Future<Response> cancelOrder(Request req, String id) {
    return _authorized(req, (s, user) async {
      final body = await _json(req);
      final reason = _trim(body['reason']);
      await s.execute(
        sql('SELECT atelier.fn_cancel_order(@id:uuid, NULLIF(@reason:text, \'\'))'),
        parameters: {'id': id, 'reason': reason},
      );
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: orderAction.
  Future<Response> orderAction(Request req, String id) {
    return _authorized(req, (s, user) async {
      final body = await _json(req);
      final action = _trim(body['action']);
      final comment = _trim(body['comment']);
      await s.execute(
        sql('''SELECT atelier.fn_order_action(@id:uuid, @action:text,
                                            NULLIF(@comment:text, ''))'''),
        parameters: {'id': id, 'action': action, 'comment': comment},
      );
      if (action == 'fitting') {
        await _notifyClient(s, id, 'fitting_required', actionType: 'book');
      }
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: saveMeasurements.
  Future<Response> saveMeasurements(Request req, String id) {
    return _authorized(req, (s, user) async {
      final body = await _json(req);
      final order = await s.execute(
        sql('''SELECT requires_measurement
                 FROM atelier.customer_order
                WHERE id = @id:uuid'''),
        parameters: {'id': id},
      );
      if (order.isEmpty) throw V2Exception(404, 'Заказ не найден');
      final requires = order.first[0] as bool;
      final values = _map(body['values']);
      final valuesJson = jsonEncode(values);
      var note = _trim(body['note']);
      if (!body.containsKey('note')) {
        final currentNote = await s.execute(
          sql('''SELECT note FROM atelier.order_measurement
                   WHERE order_id = @id:uuid'''),
          parameters: {'id': id},
        );
        if (currentNote.isNotEmpty) {
          note = (currentNote.first[0] as String?) ?? '';
        }
      }
      if (requires) {
        await s.execute(
          sql('''SELECT atelier.fn_save_measurements(
                    @id:uuid, @values:text::jsonb, NULLIF(@note:text, ''))'''),
          parameters: {'id': id, 'values': valuesJson, 'note': note},
        );
      } else {
        await s.execute(
          sql('''SELECT atelier.fn_save_order_fields(
                    @id:uuid, @values:text::jsonb, NULLIF(@note:text, ''))'''),
          parameters: {'id': id, 'values': valuesJson, 'note': note},
        );
      }
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: addNote.
  Future<Response> addNote(Request req, String id) {
    return _authorized(req, (s, user) async {
      final body = await _json(req);
      final type = _trim(body['type']);
      final text = _trim(body['text']);
      await s.execute(
        sql('''SELECT atelier.fn_add_note(@id:uuid, @type:text, @text:text)'''),
        parameters: {'id': id, 'type': type, 'text': text},
      );
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: registerPayment.
  Future<Response> registerPayment(Request req, String id) {
    return _authorized(req, (s, user) async {
      final body = await _json(req);
      final kind = _trim(body['kind']);
      final amount = _num(body['amount']);
      final method = _trim(body['method']);
      final purpose = _trim(body['purpose']);
      final key = _trim(
          req.headers['idempotency-key'] ?? body['idempotency_key']);
      if (amount == null) throw V2Exception(422, 'Укажите сумму');
      await s.execute(
        sql('''SELECT atelier.fn_register_payment(
                  @id:uuid, @kind:text, @amount:numeric, @method:text,
                  NULLIF(@purpose:text, ''), NULLIF(@key:text, ''))'''),
        parameters: {
          'id': id,
          'kind': kind,
          'amount': amount,
          'method': method,
          'purpose': purpose,
          'key': key,
        },
      );
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: setFinalWork.
  Future<Response> setFinalWork(Request req, String id) {
    return _authorized(req, (s, user) async {
      final body = await _json(req);
      final amount = _num(body['amount']);
      if (amount == null) throw V2Exception(422, 'Укажите стоимость работ');
      await s.execute(
        sql('''SELECT atelier.fn_set_final_work(@id:uuid, @amount:numeric)'''),
        parameters: {'id': id, 'amount': amount},
      );
      final totals = await s.execute(
        sql('''SELECT final_total,
                      (SELECT COALESCE(SUM(amount), 0) FROM atelier.payment
                        WHERE order_id = @id:uuid) AS paid_total
                 FROM atelier.customer_order WHERE id = @id:uuid'''),
        parameters: {'id': id},
      );
      if (totals.isNotEmpty) {
        final row = totals.first.toColumnMap();
        final finalTotal = _num(row['final_total']);
        final paid = _num(row['paid_total']) ?? 0;
        await _notifyClient(s, id, 'order_ready', vars: {
          'final_total': _moneyText(finalTotal),
          'balance': _moneyText((finalTotal ?? 0) - paid),
        });
      }
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: issueOrder.
  Future<Response> issueOrder(Request req, String id) {
    return _authorized(req, (s, user) async {
      await s.execute(
        sql('SELECT atelier.fn_issue_order(@id:uuid)'),
        parameters: {'id': id},
      );
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: workOrder.
  Future<Response> workOrder(Request req, String id) {
    return _authorized(req, (s, user) async {
      final detail = await _loadOrderDetail(s, user, id);
      final bytes = await _buildWorkOrderPdf(detail);
      return Response.ok(bytes, headers: {
        'content-type': 'application/pdf',
        'content-disposition': 'inline; filename="work-order-$id.pdf"',
      });
    });
  }

  Future<Uint8List> _buildWorkOrderPdf(Map<String, dynamic> o) async {
    final doc = pw.Document();
    final fontData = await pdfFont.readAsBytes();
    final font = pw.Font.ttf(ByteData.view(fontData.buffer));
    final boldPath = pdfFont.path.replaceAll('DejaVuSans.ttf', 'DejaVuSans-Bold.ttf');
    final boldData = await File(boldPath).readAsBytes();
    final bold = pw.Font.ttf(ByteData.view(boldData.buffer));

    final client = _map(o['client']);
    final garment = _map(o['garment']);
    final services = (o['services'] as List).cast<Map<String, dynamic>>();
    final materials = (o['materials'] as List).cast<Map<String, dynamic>>();
    final measurements = _map(o['measurements']);
    final fields = (measurements['fields'] as List? ?? [])
        .cast<Map<String, dynamic>>();
    final totals = _map(o['totals']);

    final serviceRows = services.map((s) {
      return [
        s['name'],
        _intString(s['quantity']),
        _moneyText(s['estimated_price']),
        _moneyText(s['estimated_total']),
      ];
    }).toList();

    final materialRows = materials.map((m) {
      return [
        m['name'],
        _intString(m['required_qty']),
        m['unit'] ?? '',
        m['unit_price'] == null ? '—' : _moneyText(m['unit_price']),
        m['amount'] == null ? '—' : _moneyText(m['amount']),
      ];
    }).toList();

    final measurementRows = fields.map((f) {
      final value = f['field_type'] == 'number'
          ? _intString(f['value_num'])
          : (f['value_text'] ?? '—');
      return [f['card_name'] ?? '', f['name'], value, f['unit'] ?? ''];
    }).toList();

    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(36, 40, 36, 40),
      theme: pw.ThemeData.withFont(base: font, bold: bold),
      build: (ctx) => [
        pw.Header(
          level: 0,
          child: pw.Row(
            mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('АТЕЛЬЕ',
                      style: pw.TextStyle(
                          font: bold, fontSize: 22, letterSpacing: 2)),
                  pw.Text('пошив и ремонт одежды',
                      style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
              pw.Text('ЗАКАЗ-НАРЯД\n${o['number']}',
                  textAlign: pw.TextAlign.right,
                  style: pw.TextStyle(font: bold, fontSize: 12)),
            ],
          ),
        ),
        pw.SizedBox(height: 14),
        pw.Table(
          columnWidths: const {
            0: pw.FlexColumnWidth(2),
            1: pw.FlexColumnWidth(3),
          },
          children: [
            _kv('Заказ', o['number']),
            _kv('Клиент', client['name'] ?? '—'),
            _kv('Телефон', client['phone'] ?? '—'),
            _kv('Состояние', o['status_label'] ?? o['status']),
            _kv('Создан', _iso(o['created_at']).substring(0, 10)),
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Text('Изделие', style: pw.TextStyle(font: bold, fontSize: 12)),
        pw.SizedBox(height: 5),
        pw.Text(
          '${garment['name'] ?? '—'}'
          '${garment['kind'] == 'new_tailoring' ? ' (новый пошив)' : ' (ремонт)'}',
          style: const pw.TextStyle(fontSize: 10),
        ),
        if (services.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          pw.Text('Услуги', style: pw.TextStyle(font: bold, fontSize: 12)),
          pw.SizedBox(height: 5),
          pw.TableHelper.fromTextArray(
            headers: ['Услуга', 'Кол-во', 'Цена', 'Сумма'],
            data: serviceRows,
            headerStyle: pw.TextStyle(font: bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerRight,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
            },
          ),
        ],
        pw.SizedBox(height: 12),
        pw.Text('Материалы', style: pw.TextStyle(font: bold, fontSize: 12)),
        pw.SizedBox(height: 5),
        if (materialRows.isEmpty)
          pw.Text('Материалы не требуются', style: const pw.TextStyle(fontSize: 10))
        else
          pw.TableHelper.fromTextArray(
            headers: ['Материал', 'Кол-во', 'Ед.', 'Цена', 'Сумма'],
            data: materialRows,
            headerStyle: pw.TextStyle(font: bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerRight,
              2: pw.Alignment.center,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
            },
          ),
        if (measurementRows.isNotEmpty) ...[
          pw.SizedBox(height: 12),
          pw.Text('Замер / параметры',
              style: pw.TextStyle(font: bold, fontSize: 12)),
          pw.SizedBox(height: 5),
          pw.TableHelper.fromTextArray(
            headers: ['Карточка', 'Поле', 'Значение', 'Ед.'],
            data: measurementRows,
            headerStyle: pw.TextStyle(font: bold, fontSize: 8),
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.center,
            },
          ),
        ],
        pw.SizedBox(height: 12),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              _moneyRow('Материалы', totals['materials_total']),
              _moneyRow('Работа (примерно)',
                  totals['work_estimated']),
              _moneyRow('Аванс', totals['advance_required']),
              _moneyRow('Внесено', totals['paid_total']),
              if (totals['final_total'] != null)
                _moneyRow('Итог', totals['final_total']),
              if (totals['balance'] != null)
                _moneyRow('Остаток', totals['balance']),
            ],
          ),
        ),
        pw.SizedBox(height: 16),
        pw.Text(
          'Документ сформирован по данным заказа. Внутренние заметки и '
          'персональные данные сотрудников в документ не включаются.',
          style: const pw.TextStyle(fontSize: 8),
        ),
      ],
    ));
    return doc.save();
  }

  pw.TableRow _kv(String key, String value) => pw.TableRow(
        children: [
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Text(key, style: const pw.TextStyle(fontSize: 10)),
          ),
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 4),
            child: pw.Text(value, style: const pw.TextStyle(fontSize: 10)),
          ),
        ],
      );

  pw.Widget _moneyRow(String label, Object? value) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 3),
        child: pw.Text('$label: ${_moneyText(value)}',
            style: const pw.TextStyle(fontSize: 10)),
      );

  // ------------------------------------------------------------- appointments
  /// Обработчик REST API v2: slots.
  Future<Response> slots(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleClient, _roleReceiver, _roleAdmin]);
      final orderId = _trim(req.url.queryParameters['order_id']);
      final kind = _trim(req.url.queryParameters['kind']);
      if (orderId.isEmpty) throw V2Exception(422, 'Не указан заказ');
      if (kind != 'measurement' && kind != 'fitting') {
        throw V2Exception(422, 'Неизвестный вид записи');
      }
      final orderRes = await s.execute(
        sql('''
          SELECT o.client_id::text AS client_id, o.cutter_id::text AS cutter_id,
                 o.requires_measurement, o.status::text AS status,
                 atelier.fn_effective_cutter(o.client_id, o.id)::text AS effective_cutter
            FROM atelier.customer_order o
           WHERE o.id = @id:uuid
        '''),
        parameters: {'id': orderId},
      );
      if (orderRes.isEmpty) throw V2Exception(404, 'Заказ не найден');
      final order = orderRes.first.toColumnMap();
      if (user.isClient && order['client_id'] != user.clientId) {
        throw V2Exception(404, 'Заказ не найден');
      }
      if (kind == 'measurement') {
        if (!(order['requires_measurement'] as bool)) {
          throw V2Exception(409, 'Для этого заказа замер не требуется');
        }
        if (order['status'] != 'awaiting_measurement') {
          throw V2Exception(409, 'Заказ не ожидает записи на замер');
        }
      } else if (order['status'] != 'awaiting_fitting') {
        throw V2Exception(409, 'Заказ не ожидает примерки');
      }

      final cutter = (order['effective_cutter'] as String?) ??
          (order['cutter_id'] as String?);
      final page = _pageParams(req, defaultLimit: 100);
      final res = await s.execute(
        sql('''
          SELECT sl.id::text AS id, sl.starts_at, sl.ends_at,
                 sl.cutter_id::text AS cutter_id,
                 e.last_name, e.first_name, e.patronymic
            FROM atelier.appointment_slot sl
            JOIN atelier.employee e ON e.id = sl.cutter_id
           WHERE sl.status = 'free'
             AND sl.starts_at > now()
             AND (sl.starts_at AT TIME ZONE 'Europe/Moscow')::date
                 BETWEEN atelier.fn_msk_today()
                     AND (atelier.fn_msk_today() + interval '1 month')::date
             AND atelier.fn_employee_has_role(sl.cutter_id, 'cutter')
             AND (NULLIF(@cutter:text, '') IS NULL
                  OR sl.cutter_id = @cutter:text::uuid)
           ORDER BY sl.starts_at
           LIMIT @limit:int OFFSET @offset:int
        '''),
        parameters: {
          'cutter': cutter ?? '',
          'limit': page.limit + 1,
          'offset': page.offset,
        },
      );
      final pageRows = _trimPageRows(res, page);
      return jsonResponse({
        'items': pageRows.rows.map((e) {
          final m = e.toColumnMap();
          return {
            'id': m['id'],
            'starts_at': _iso(m['starts_at']),
            'ends_at': _iso(m['ends_at']),
            if (!user.isClient) 'cutter_id': m['cutter_id'],
            if (!user.isClient) 'cutter_name': _fio(m, ''),
          };
        }).toList(),
        'limit': page.limit,
        'offset': page.offset,
        'has_more': pageRows.hasMore,
      });
    });
  }

  /// Обработчик REST API v2: bookAppointment.
  Future<Response> bookAppointment(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleClient, _roleReceiver, _roleAdmin]);
      final body = await _json(req);
      final orderId = _trim(body['order_id']);
      final slotId = _trim(body['slot_id']);
      final kind = _trim(body['kind']);
      final key = _trim(
          req.headers['idempotency-key'] ?? body['idempotency_key']);
      if (orderId.isEmpty || slotId.isEmpty) {
        throw V2Exception(422, 'Выберите заказ и свободный слот для записи.');
      }
      var existed = false;
      if (key.isNotEmpty) {
        final existing = await s.execute(
          sql('''SELECT 1 FROM atelier.appointment
                   WHERE idempotency_key = @key:text'''),
          parameters: {'key': key},
        );
        existed = existing.isNotEmpty;
      }
      final booked = await s.execute(
        sql('''SELECT atelier.fn_book_slot(@order:uuid, @slot:uuid, @kind:text,
                                         NULLIF(@key:text, ''))'''),
        parameters: {
          'order': orderId,
          'slot': slotId,
          'kind': kind,
          'key': key,
        },
      );
      final appointmentId = booked.first[0] as String;
      if (!existed) {
        final when = await _appointmentWhen(s, appointmentId);
        await _notifyClient(
          s,
          orderId,
          'appointment_booked',
          vars: {
            'kind': _appointmentKindLabels[kind] ?? kind,
            'when': when,
          },
          actionType: 'book',
        );
      }
      return jsonResponse(await _loadOrderDetail(s, user, orderId));
    });
  }

  /// Обработчик REST API v2: appointments.
  Future<Response> appointments(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [
        _roleClient,
        _roleReceiver,
        _roleCutter,
        _roleAdmin,
      ]);
      final from = _trim(req.url.queryParameters['from']);
      final to = _trim(req.url.queryParameters['to']);
      final status = _trim(req.url.queryParameters['status']);
      final where = <String>[];
      final params = <String, Object?>{};
      if (user.isClient) {
        where.add('a.client_id = @client:uuid');
        params['client'] = user.clientId;
      } else if (user.roles.contains(_roleCutter)) {
        where.add('a.cutter_id = @emp:uuid');
        params['emp'] = user.employeeId;
      } else if (user.roles.contains(_roleReceiver) || user.isAdmin) {
        // все записи
      } else {
        throw V2Exception(403, 'Недостаточно прав');
      }
      if (status.isNotEmpty) {
        if (!_appointmentStatusLabels.containsKey(status)) {
          throw V2Exception(422, 'Неизвестный статус записи');
        }
        where.add('a.status = @status:text::atelier.appointment_status');
        params['status'] = status;
      }
      if (from.isNotEmpty) {
        where.add('s.starts_at::date >= @from:text::date');
        params['from'] = from;
      }
      if (to.isNotEmpty) {
        where.add('s.starts_at::date <= @to:text::date');
        params['to'] = to;
      }
      final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
      final page = _pageParams(req, defaultLimit: 200);
      final res = await s.execute(
        sql('''
          SELECT a.id::text AS id, a.kind::text AS kind,
                 a.status::text AS status, s.starts_at, s.ends_at,
                 o.number, o.id::text AS order_id,
                 c.last_name AS client_last_name,
                 c.first_name AS client_first_name,
                 c.patronymic AS client_patronymic,
                 ec.last_name AS cutter_last_name,
                 ec.first_name AS cutter_first_name,
                 ec.patronymic AS cutter_patronymic
            FROM atelier.appointment a
            JOIN atelier.appointment_slot s ON s.id = a.slot_id
            JOIN atelier.customer_order o ON o.id = a.order_id
            JOIN atelier.client c ON c.id = a.client_id
            LEFT JOIN atelier.employee ec ON ec.id = a.cutter_id
            $whereSql
           ORDER BY s.starts_at DESC
           LIMIT @limit:int OFFSET @offset:int
        '''),
        parameters: {
          ...params,
          'limit': page.limit + 1,
          'offset': page.offset,
        },
      );
      final pageRows = _trimPageRows(res, page);
      return jsonResponse({
        'items': pageRows.rows.map((e) {
          final m = e.toColumnMap();
          final showName = !user.isClient;
          return {
            'id': m['id'],
            'order_id': m['order_id'],
            'order_number': m['number'],
            'client_name': showName ? _fio(m, 'client') : null,
            'kind': m['kind'],
            'kind_label': _appointmentKindLabels[m['kind']] ?? m['kind'],
            'status': m['status'],
            'status_label':
                _appointmentStatusLabels[m['status']] ?? m['status'],
            'starts_at': _iso(m['starts_at']),
            'ends_at': _iso(m['ends_at']),
            'cutter_name': showName ? _fio(m, 'cutter') : null,
          };
        }).toList(),
        'limit': page.limit,
        'offset': page.offset,
        'has_more': pageRows.hasMore,
      });
    });
  }

  Future<({String orderId, String kind})> _appointmentInfo(
      Session s, V2User user, String id) async {
    final r = await s.execute(
      sql('''
        SELECT a.order_id::text AS order_id, a.kind::text AS kind,
               a.client_id::text AS client_id
          FROM atelier.appointment a
         WHERE a.id = @id:uuid
      '''),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw V2Exception(404, 'Запись не найдена');
    final m = r.first.toColumnMap();
    if (user.isClient && m['client_id'] != user.clientId) {
      throw V2Exception(404, 'Запись не найдена');
    }
    return (orderId: m['order_id'] as String, kind: m['kind'] as String);
  }

  Future<String> _appointmentWhen(Session s, String appointmentId) async {
    final r = await s.execute(
      sql('''
        SELECT to_char(sl.starts_at AT TIME ZONE 'Europe/Moscow',
                       'DD.MM.YYYY HH24:MI')
          FROM atelier.appointment a
          JOIN atelier.appointment_slot sl ON sl.id = a.slot_id
         WHERE a.id = @id:uuid
      '''),
      parameters: {'id': appointmentId},
    );
    if (r.isEmpty) return '';
    return (r.first[0] as String?) ?? '';
  }

  /// Обработчик REST API v2: cancelAppointment.
  Future<Response> cancelAppointment(Request req, String id) {
    return _authorized(req, (s, user) async {
      final info = await _appointmentInfo(s, user, id);
      final body = await _json(req);
      final unavailable = !user.isClient && _boolValue(body['slot_unavailable']);
      await s.execute(
        sql('''SELECT atelier.fn_cancel_appointment(
                  @id:uuid, @unavailable:boolean, NULLIF(@reason:text, ''))'''),
        parameters: {
          'id': id,
          'unavailable': unavailable,
          'reason': _trim(body['reason']),
        },
      );
      if (!user.isClient) {
        await _notifyClient(
          s,
          info.orderId,
          'appointment_cancelled',
          vars: {
            'kind': _appointmentKindLabels[info.kind] ?? info.kind,
          },
          actionType: 'book',
        );
      }
      return jsonResponse(await _loadOrderDetail(s, user, info.orderId));
    });
  }

  /// Обработчик REST API v2: noShowAppointment.
  Future<Response> noShowAppointment(Request req, String id) {
    return _authorized(req, (s, user) async {
      final info = await _appointmentInfo(s, user, id);
      await s.execute(
        sql('SELECT atelier.fn_no_show(@id:uuid)'),
        parameters: {'id': id},
      );
      await _notifyClient(
        s,
        info.orderId,
        'no_show',
        vars: {
          'kind': _appointmentKindLabels[info.kind] ?? info.kind,
        },
        actionType: 'book',
      );
      return jsonResponse(await _loadOrderDetail(s, user, info.orderId));
    });
  }

  /// Обработчик REST API v2: completeAppointment.
  Future<Response> completeAppointment(Request req, String id) {
    return _authorized(req, (s, user) async {
      final info = await _appointmentInfo(s, user, id);
      await s.execute(
        sql('SELECT atelier.fn_complete_appointment(@id:uuid)'),
        parameters: {'id': id},
      );
      return jsonResponse(await _loadOrderDetail(s, user, info.orderId));
    });
  }

  /// Обработчик REST API v2: rescheduleAppointment.
  Future<Response> rescheduleAppointment(Request req, String id) {
    return _authorized(req, (s, user) async {
      final info = await _appointmentInfo(s, user, id);
      final body = await _json(req);
      final newSlot = _trim(body['slot_id']);
      final key = _trim(
          req.headers['idempotency-key'] ?? body['idempotency_key']);
      if (newSlot.isEmpty) throw V2Exception(422, 'Выберите новый свободный слот для переноса записи.');
      if (key.isNotEmpty) {
        final existing = await s.execute(
          sql('''SELECT id::text AS id, order_id::text AS order_id,
                        slot_id::text AS slot_id
                   FROM atelier.appointment
                  WHERE idempotency_key = @key:text'''),
          parameters: {'key': key},
        );
        if (existing.isNotEmpty) {
          final m = existing.first.toColumnMap();
          if (m['order_id'] == info.orderId &&
              m['slot_id'] == newSlot &&
              m['id'] != id) {
            return jsonResponse(
                await _loadOrderDetail(s, user, info.orderId));
          }
        }
      }
      final rescheduled = await s.execute(
        sql('''SELECT atelier.fn_reschedule_appointment(
                  @id:uuid, @slot:uuid, NULLIF(@key:text, ''))'''),
        parameters: {'id': id, 'slot': newSlot, 'key': key},
      );
      final newId = rescheduled.first[0] as String;
      final when = await _appointmentWhen(s, newId);
      await _notifyClient(
        s,
        info.orderId,
        'appointment_rescheduled',
        vars: {
          'kind': _appointmentKindLabels[info.kind] ?? info.kind,
          'when': when,
        },
        actionType: 'reschedule',
      );
      return jsonResponse(await _loadOrderDetail(s, user, info.orderId));
    });
  }

  /// Обработчик REST API v2: schedules.
  Future<Response> schedules(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final r = await s.execute(
        sql('''
          SELECT s.id::text AS id, s.employee_id::text AS employee_id,
                 e.last_name, e.first_name, e.patronymic,
                 s.weekday, s.start_time, s.end_time, s.slot_minutes,
                 s.valid_from, s.valid_to, s.active, s.created_at
            FROM atelier.work_schedule s
            JOIN atelier.employee e ON e.id = s.employee_id
           ORDER BY e.last_name, e.first_name, s.weekday, s.start_time
        '''),
      );
      return jsonResponse({
        'items': r.map((e) {
          final m = e.toColumnMap();
          return {
            'id': m['id'],
            'employee_id': m['employee_id'],
            'employee_name': _fio(m, ''),
            'weekday': m['weekday'],
            'start_time': _timeText(m['start_time']),
            'end_time': _timeText(m['end_time']),
            'slot_minutes': m['slot_minutes'],
            'valid_from': _dateText(m['valid_from']),
            'valid_to': m['valid_to'] == null ? null : _dateText(m['valid_to']),
            'active': m['active'],
            'created_at': _iso(m['created_at']),
          };
        }).toList()
      });
    });
  }

  /// Обработчик REST API v2: createSchedule.
  Future<Response> createSchedule(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final employeeId = _trim(body['employee_id']);
      final weekday = _int(body['weekday']);
      final start = _trim(body['start_time']);
      final end = _trim(body['end_time']);
      final minutes = _int(body['slot_minutes']) ?? 60;
      final from = _trim(body['valid_from']);
      final to = _trim(body['valid_to']);
      final generateSlotFlag = body['generate_slots'] == true;
      if (employeeId.isEmpty || weekday == null ||
          start.isEmpty || end.isEmpty || from.isEmpty) {
        throw V2Exception(422, 'Выберите сотрудника, день недели, время начала/окончания и дату начала графика.');
      }
      if (generateSlotFlag && to.isEmpty) {
        throw V2Exception(422, 'Укажите дату окончания графика');
      }
      final r = await s.execute(
        sql('''SELECT atelier.fn_employee_has_role(@emp:uuid, 'cutter')'''),
        parameters: {'emp': employeeId},
      );
      if (!(r.first[0] as bool)) {
        throw V2Exception(422, 'График назначается только закройщику');
      }
      final ins = await s.execute(
        sql('''
          INSERT INTO atelier.work_schedule
              (employee_id, weekday, start_time, end_time, slot_minutes,
               valid_from, valid_to, created_by)
          VALUES
              (@emp:uuid, @weekday:int2, @start:text::time,
               @end:text::time, @minutes:int4, @from:text::date,
               NULLIF(@to:text, '')::date, @created_by:uuid)
          RETURNING id::text AS id
        '''),
        parameters: {
          'emp': employeeId,
          'weekday': weekday,
          'start': start,
          'end': end,
          'minutes': minutes,
          'from': from,
          'to': to,
          'created_by': user.employeeId,
        },
      );
      final scheduleId = ins.first[0] as String;
      var slotsCreated = 0;
      if (generateSlotFlag) {
        final gen = await s.execute(
          sql('''SELECT atelier.fn_generate_slots(@id:uuid,
                                                 @from:text::date,
                                                 @to:text::date)'''),
          parameters: {'id': scheduleId, 'from': from, 'to': to},
        );
        slotsCreated = _int(gen.first[0]) ?? 0;
      }
      return jsonResponse({
        'id': scheduleId,
        'slots_created': slotsCreated,
      }, status: 201);
    });
  }

  /// Обработчик REST API v2: generateSlots.
  Future<Response> generateSlots(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final from = _trim(body['from']);
      final to = _trim(body['to']);
      if (from.isEmpty || to.isEmpty) {
        throw V2Exception(422, 'Укажите период');
      }
      final r = await s.execute(
        sql('''SELECT atelier.fn_generate_slots(@id:uuid,
                                               @from:text::date,
                                               @to:text::date)'''),
        parameters: {'id': id, 'from': from, 'to': to},
      );
      return jsonResponse({'created': r.first[0]});
    });
  }

  // ------------------------------------------------------------- materials
  Map<String, dynamic> _materialJson(Map<String, dynamic> m) => {
        'id': m['id'],
        'sku': m['sku'],
        'name': m['name'],
        'unit': m['unit'],
        'price': _num(m['price']),
        'stock_qty': _num(m['stock_qty']),
        'reserved_qty': _num(m['reserved_qty']),
        'available_qty': _num(m['available_qty']),
        'active': m['active'],
      };

  /// Обработчик REST API v2: materials.
  Future<Response> materials(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [
        _roleReceiver,
        _roleCutter,
        _roleSeamstress,
        _roleStorekeeper,
        _roleAdmin,
      ]);
      final r = await s.execute(sql('''
        SELECT id::text AS id, sku, name, unit, price, stock_qty,
               reserved_qty, (stock_qty - reserved_qty) AS available_qty,
               active
          FROM atelier.material
         WHERE active
         ORDER BY name
      '''));
      return jsonResponse({
        'items': r.map((e) => _materialJson(e.toColumnMap())).toList()
      });
    });
  }

  Future<Map<String, dynamic>> _adminMaterialById(
      Session s, String id) async {
    final r = await s.execute(
      sql('''SELECT id::text AS id, sku, name, unit, price, stock_qty,
                    reserved_qty, (stock_qty - reserved_qty) AS available_qty,
                    active
               FROM atelier.material WHERE id = @id:uuid'''),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw V2Exception(404, 'Материал не найден');
    return _materialJson(r.first.toColumnMap());
  }

  /// Обработчик REST API v2: adminMaterials.
  Future<Response> adminMaterials(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final r = await s.execute(sql('''
        SELECT id::text AS id, sku, name, unit, price, stock_qty,
               reserved_qty, (stock_qty - reserved_qty) AS available_qty,
               active
          FROM atelier.material
         ORDER BY active DESC, name
      '''));
      return jsonResponse({
        'items': r.map((e) => _materialJson(e.toColumnMap())).toList()
      });
    });
  }

  /// Обработчик REST API v2: createMaterial.
  Future<Response> createMaterial(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final name = _trim(body['name']);
      final unit = _trim(body['unit']);
      final skuInput = _trim(body['sku']);
      if (name.isEmpty || unit.isEmpty) {
        throw V2Exception(422, 'Укажите наименование и единицу измерения');
      }
      double? price;
      if (body.containsKey('price')) {
        final raw = _trim(body['price']);
        if (raw.isNotEmpty) {
          price = _num(body['price']);
          if (price == null || price < 0) {
            throw V2Exception(422, 'Некорректная цена материала');
          }
        }
      }
      final active = body.containsKey('active')
          ? _boolValue(body['active'])
          : true;
      final r = await s.execute(
        sql('''
          INSERT INTO atelier.material (sku, name, unit, price, active)
          VALUES (COALESCE(NULLIF(@sku:text, ''),
                           'MAT-' || upper(substr(replace(
                               gen_random_uuid()::text, '-', ''), 1, 8))),
                  @name:text, @unit:text, @price:numeric, @active:boolean)
          RETURNING id::text AS id
        '''),
        parameters: {
          'sku': skuInput,
          'name': name,
          'unit': unit,
          'price': price,
          'active': active,
        },
      );
      return jsonResponse(
        await _adminMaterialById(s, r.first[0] as String),
        status: 201,
      );
    });
  }

  /// Обработчик REST API v2: updateMaterial.
  Future<Response> updateMaterial(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final currentRes = await s.execute(
        sql('''SELECT sku, name, unit, price, active
                 FROM atelier.material WHERE id = @id:uuid'''),
        parameters: {'id': id},
      );
      if (currentRes.isEmpty) throw V2Exception(404, 'Материал не найден');
      final cur = currentRes.first.toColumnMap();
      var sku = (cur['sku'] as String?) ?? '';
      var name = (cur['name'] as String?) ?? '';
      var unit = (cur['unit'] as String?) ?? '';
      double? price = _num(cur['price']);
      var active = cur['active'] as bool;
      if (body.containsKey('sku')) {
        sku = _trim(body['sku']);
        if (sku.isEmpty) throw V2Exception(422, 'Не указан артикул');
      }
      if (body.containsKey('name')) {
        name = _trim(body['name']);
        if (name.isEmpty) throw V2Exception(422, 'Укажите наименование');
      }
      if (body.containsKey('unit')) {
        unit = _trim(body['unit']);
        if (unit.isEmpty) throw V2Exception(422, 'Укажите единицу измерения');
      }
      if (body.containsKey('price')) {
        final raw = _trim(body['price']);
        if (raw.isEmpty) {
          price = null;
        } else {
          price = _num(body['price']);
          if (price == null || price < 0) {
            throw V2Exception(422, 'Некорректная цена материала');
          }
        }
      }
      if (body.containsKey('active')) {
        active = _boolValue(body['active']);
      }
      await s.execute(
        sql('''
          UPDATE atelier.material
             SET sku = @sku:text,
                 name = @name:text,
                 unit = @unit:text,
                 price = @price:numeric,
                 active = @active:boolean,
                 updated_at = now()
           WHERE id = @id:uuid
        '''),
        parameters: {
          'sku': sku,
          'name': name,
          'unit': unit,
          'price': price,
          'active': active,
          'id': id,
        },
      );
      return jsonResponse(await _adminMaterialById(s, id));
    });
  }

  /// Обработчик REST API v2: materialJournal.
  Future<Response> materialJournal(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleStorekeeper, _roleAdmin]);
      final materialId = _trim(req.url.queryParameters['material_id']);
      final page = _pageParams(req, defaultLimit: 200);
      final r = await s.execute(
        sql('''
          SELECT sm.id::text AS id, sm.kind::text AS kind,
                 sm.stock_delta, sm.reserved_delta, sm.basis,
                 sm.created_at, m.name AS material, m.unit,
                 e.last_name, e.first_name, e.patronymic
            FROM atelier.stock_movement sm
            JOIN atelier.material m ON m.id = sm.material_id
            LEFT JOIN atelier.employee e ON e.id = sm.employee_id
           WHERE NULLIF(@material:text, '') IS NULL
              OR sm.material_id = @material:text::uuid
           ORDER BY sm.created_at DESC
           LIMIT @limit:int OFFSET @offset:int
        '''),
        parameters: {
          'material': materialId,
          'limit': page.limit + 1,
          'offset': page.offset,
        },
      );
      final pageRows = _trimPageRows(r, page);
      return jsonResponse({
        'items': pageRows.rows.map((e) {
          final m = e.toColumnMap();
          return {
            'id': m['id'],
            'kind': m['kind'],
            'material': m['material'],
            'unit': m['unit'],
            'stock_delta': _num(m['stock_delta']),
            'reserved_delta': _num(m['reserved_delta']),
            'basis': m['basis'],
            'employee_name': _fio(m, ''),
            'created_at': _iso(m['created_at']),
          };
        }).toList(),
        'limit': page.limit,
        'offset': page.offset,
        'has_more': pageRows.hasMore,
      });
    });
  }

  /// Обработчик REST API v2: stockAdd.
  Future<Response> stockAdd(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleStorekeeper, _roleAdmin]);
      final body = await _json(req);
      final qty = _num(body['quantity']);
      if (qty == null || qty <= 0) {
        throw V2Exception(422, 'Количество должно быть больше нуля');
      }
      await s.execute(
        sql('SELECT atelier.fn_stock_add(@id:uuid, @qty:numeric, @basis:text)'),
        parameters: {
          'id': id,
          'qty': qty,
          'basis': _trim(body['basis']),
        },
      );
      final r = await s.execute(
        sql('''SELECT id::text AS id, sku, name, unit, price, stock_qty,
                      reserved_qty, (stock_qty - reserved_qty) AS available_qty,
                      active
                 FROM atelier.material WHERE id = @id:uuid'''),
        parameters: {'id': id},
      );
      return jsonResponse(_materialJson(r.first.toColumnMap()));
    });
  }

  /// Обработчик REST API v2: stockAdjust.
  Future<Response> stockAdjust(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleStorekeeper, _roleAdmin]);
      final body = await _json(req);
      final delta = _num(body['delta'] ?? body['quantity']);
      if (delta == null || delta == 0) {
        throw V2Exception(422, 'Изменение остатка не может быть нулевым');
      }
      if (body['force'] == true) {
        if (!user.isAdmin) {
          throw V2Exception(403, 'Принудительное изменение доступно администратору');
        }
        final reason = _trim(body['reason']);
        if (reason.isEmpty) {
          throw V2Exception(422, 'Укажите основание принудительного действия');
        }
        await s.execute(
          sql('SELECT atelier.fn_set_audit_context(@reason:text, true)'),
          parameters: {'reason': reason},
        );
      }
      await s.execute(
        sql('''SELECT atelier.fn_stock_adjust(@id:uuid, @delta:numeric,
                                             @basis:text)'''),
        parameters: {
          'id': id,
          'delta': delta,
          'basis': _trim(body['basis']),
        },
      );
      final r = await s.execute(
        sql('''SELECT id::text AS id, sku, name, unit, price, stock_qty,
                      reserved_qty, (stock_qty - reserved_qty) AS available_qty,
                      active
                 FROM atelier.material WHERE id = @id:uuid'''),
        parameters: {'id': id},
      );
      return jsonResponse(_materialJson(r.first.toColumnMap()));
    });
  }

  Future<Map<String, dynamic>> _purchaseRequestJson(
      Session s, String id) async {
    final r = await s.execute(
      sql('''
        SELECT pr.id::text AS id, pr.order_id::text AS order_id,
               o.number, pr.quantity, pr.status::text AS status,
               pr.unit_price, pr.supplier, pr.note, pr.created_at,
               m.name AS material, m.unit AS unit,
               e.last_name AS req_last_name, e.first_name AS req_first_name,
               e.patronymic AS req_patronymic,
               ep.last_name AS price_last_name,
               ep.first_name AS price_first_name,
               ep.patronymic AS price_patronymic
          FROM atelier.purchase_request pr
          JOIN atelier.customer_order o ON o.id = pr.order_id
          JOIN atelier.order_material om ON om.id = pr.order_material_id
          JOIN atelier.material m ON m.id = om.material_id
          LEFT JOIN atelier.employee e ON e.id = pr.requested_by
          LEFT JOIN atelier.employee ep ON ep.id = pr.priced_by
         WHERE pr.id = @id:uuid
      '''),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw V2Exception(404, 'Заявка не найдена');
    final m = r.first.toColumnMap();
    return {
      'id': m['id'],
      'order_id': m['order_id'],
      'order_number': m['number'],
      'material': m['material'],
      'unit': m['unit'],
      'quantity': _num(m['quantity']),
      'status': m['status'],
      'status_label': _purchaseStatusLabels[m['status']] ?? m['status'],
      'unit_price': _num(m['unit_price']),
      'supplier': m['supplier'],
      'note': m['note'],
      'requested_by_name': _fio(m, 'req'),
      'priced_by_name': _fio(m, 'price'),
      'created_at': _iso(m['created_at']),
    };
  }

  /// Обработчик REST API v2: purchaseRequests.
  Future<Response> purchaseRequests(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleReceiver, _roleStorekeeper, _roleAdmin]);
      final status = _trim(req.url.queryParameters['status']);
      final params = <String, Object?>{};
      var where = '';
      if (status.isNotEmpty) {
        if (!_purchaseStatusLabels.containsKey(status)) {
          throw V2Exception(422, 'Неизвестный статус закупки');
        }
        where = 'WHERE pr.status = @status:text::atelier.purchase_status';
        params['status'] = status;
      }
      final page = _pageParams(req, defaultLimit: 200);
      final r = await s.execute(
        sql('''
          SELECT pr.id::text AS id, pr.order_id::text AS order_id,
                 o.number, pr.quantity, pr.status::text AS status,
                 pr.unit_price, pr.supplier, pr.note, pr.created_at,
                 m.name AS material, m.unit AS unit,
                 e.last_name AS req_last_name, e.first_name AS req_first_name,
                 e.patronymic AS req_patronymic
            FROM atelier.purchase_request pr
            JOIN atelier.customer_order o ON o.id = pr.order_id
            JOIN atelier.order_material om ON om.id = pr.order_material_id
            JOIN atelier.material m ON m.id = om.material_id
            LEFT JOIN atelier.employee e ON e.id = pr.requested_by
            $where
           ORDER BY pr.created_at DESC
           LIMIT @limit:int OFFSET @offset:int
        '''),
        parameters: {
          ...params,
          'limit': page.limit + 1,
          'offset': page.offset,
        },
      );
      final pageRows = _trimPageRows(r, page);
      return jsonResponse({
        'items': pageRows.rows.map((e) {
          final m = e.toColumnMap();
          return {
            'id': m['id'],
            'order_id': m['order_id'],
            'order_number': m['number'],
            'material': m['material'],
            'unit': m['unit'],
            'quantity': _num(m['quantity']),
            'status': m['status'],
            'status_label': _purchaseStatusLabels[m['status']] ?? m['status'],
            'unit_price': _num(m['unit_price']),
            'supplier': m['supplier'],
            'note': m['note'],
            'requested_by_name': _fio(m, 'req'),
            'created_at': _iso(m['created_at']),
          };
        }).toList(),
        'limit': page.limit,
        'offset': page.offset,
        'has_more': pageRows.hasMore,
      });
    });
  }

  /// Обработчик REST API v2: createPurchaseRequest.
  Future<Response> createPurchaseRequest(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleReceiver, _roleStorekeeper, _roleAdmin]);
      final body = await _json(req);
      final orderMaterialId = _trim(body['order_material_id']);
      final qty = _num(body['quantity']);
      final key = _trim(
          req.headers['idempotency-key'] ?? body['idempotency_key']);
      if (orderMaterialId.isEmpty || qty == null) {
        throw V2Exception(422, 'Укажите материал и количество');
      }
      var existed = false;
      if (key.isNotEmpty) {
        final existing = await s.execute(
          sql('''SELECT 1 FROM atelier.purchase_request
                   WHERE idempotency_key = @key:text'''),
          parameters: {'key': key},
        );
        existed = existing.isNotEmpty;
      }
      final r = await s.execute(
        sql('''SELECT atelier.fn_create_purchase_request(
                  @om:uuid, @qty:numeric, NULLIF(@supplier:text, ''),
                  NULLIF(@note:text, ''), NULLIF(@key:text, ''))'''),
        parameters: {
          'om': orderMaterialId,
          'qty': qty,
          'supplier': _trim(body['supplier']),
          'note': _trim(body['note']),
          'key': key,
        },
      );
      final requestId = r.first[0] as String;
      if (!existed) await _notifyPurchaseRequest(s, requestId);
      return jsonResponse(await _purchaseRequestJson(s, requestId),
          status: 201);
    });
  }

  /// Обработчик REST API v2: createNewMaterialRequest.
  Future<Response> createNewMaterialRequest(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleReceiver, _roleStorekeeper, _roleAdmin]);
      final body = await _json(req);
      var orderId = _trim(body['order_id']);
      final orderNumber = _trim(body['order_number']);
      if (orderId.isEmpty && orderNumber.isNotEmpty) {
        final resolved = await s.execute(
          sql('''SELECT id::text AS id
                   FROM atelier.customer_order
                  WHERE number = @number:text'''),
          parameters: {'number': orderNumber},
        );
        if (resolved.isEmpty) throw V2Exception(404, 'Заказ не найден');
        orderId = resolved.first[0] as String;
      }
      final name = _trim(body['name']);
      final unit = _trim(body['unit']);
      final qty = _num(body['quantity']);
      final key = _trim(
          req.headers['idempotency-key'] ?? body['idempotency_key']);
      if (orderId.isEmpty || name.isEmpty || unit.isEmpty || qty == null) {
        throw V2Exception(422,
            'Укажите номер заказа, материал, единицу и количество');
      }
      var existed = false;
      if (key.isNotEmpty) {
        final existing = await s.execute(
          sql('''SELECT 1 FROM atelier.purchase_request
                   WHERE idempotency_key = @key:text'''),
          parameters: {'key': key},
        );
        existed = existing.isNotEmpty;
      }
      final r = await s.execute(
        sql('''SELECT atelier.fn_create_new_material_request(
                  @order:uuid, @name:text, @unit:text, @qty:numeric,
                  NULLIF(@supplier:text, ''), NULLIF(@note:text, ''),
                  NULLIF(@key:text, ''))'''),
        parameters: {
          'order': orderId,
          'name': name,
          'unit': unit,
          'qty': qty,
          'supplier': _trim(body['supplier']),
          'note': _trim(body['note']),
          'key': key,
        },
      );
      final requestId = r.first[0] as String;
      if (!existed) await _notifyPurchaseRequest(s, requestId);
      return jsonResponse(await _purchaseRequestJson(s, requestId),
          status: 201);
    });
  }

  /// Обработчик REST API v2: setPurchasePrice.
  Future<Response> setPurchasePrice(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleStorekeeper, _roleAdmin]);
      final body = await _json(req);
      final price = _num(body['price']);
      if (price == null) throw V2Exception(422, 'Укажите цену');
      await s.execute(
        sql('''SELECT atelier.fn_set_purchase_price(
                  @id:uuid, @price:numeric, NULLIF(@supplier:text, ''),
                  NULLIF(@note:text, ''))'''),
        parameters: {
          'id': id,
          'price': price,
          'supplier': _trim(body['supplier']),
          'note': _trim(body['note']),
        },
      );
      final request = await _purchaseRequestJson(s, id);
      await _notifyPriceSet(s, request['order_id'] as String);
      return jsonResponse(request);
    });
  }

  /// Обработчик REST API v2: receivePurchase.
  Future<Response> receivePurchase(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleStorekeeper, _roleAdmin]);
      final request = await _purchaseRequestJson(s, id);
      await s.execute(
        sql('SELECT atelier.fn_receive_purchase(@id:uuid)'),
        parameters: {'id': id},
      );
      final order = await s.execute(
        sql('''SELECT status::text AS status, requires_measurement
                 FROM atelier.customer_order WHERE id = @id:uuid'''),
        parameters: {'id': request['order_id']},
      );
      if (order.isNotEmpty) {
        final m = order.first.toColumnMap();
        if (m['status'] == 'awaiting_measurement' &&
            (m['requires_measurement'] as bool)) {
          await _notifyMaterialsReady(s, request['order_id'] as String);
        }
      }
      return jsonResponse(await _purchaseRequestJson(s, id));
    });
  }

  /// Обработчик REST API v2: cancelPurchaseRequest.
  Future<Response> cancelPurchaseRequest(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleReceiver, _roleStorekeeper, _roleAdmin]);
      await s.execute(
        sql('SELECT atelier.fn_cancel_purchase_request(@id:uuid)'),
        parameters: {'id': id},
      );
      return jsonResponse(await _purchaseRequestJson(s, id));
    });
  }

  Future<Map<String, dynamic>> _issueRequestJson(
      Session s, String id) async {
    final r = await s.execute(
      sql('''
        SELECT ir.id::text AS id, ir.order_id::text AS order_id,
               o.number, ir.quantity, ir.status::text AS status,
               ir.created_at, ir.issued_at, m.name AS material, om.unit,
               e.last_name AS emp_last_name, e.first_name AS emp_first_name,
               e.patronymic AS emp_patronymic,
               er.last_name AS req_last_name, er.first_name AS req_first_name
          FROM atelier.issue_request ir
          JOIN atelier.customer_order o ON o.id = ir.order_id
          JOIN atelier.order_material om ON om.id = ir.order_material_id
          JOIN atelier.material m ON m.id = om.material_id
          LEFT JOIN atelier.employee e ON e.id = ir.employee_id
          LEFT JOIN atelier.employee er ON er.id = ir.requested_by
         WHERE ir.id = @id:uuid
      '''),
      parameters: {'id': id},
    );
    if (r.isEmpty) throw V2Exception(404, 'Заявка на выдачу не найдена');
    final m = r.first.toColumnMap();
    return {
      'id': m['id'],
      'order_id': m['order_id'],
      'order_number': m['number'],
      'material': m['material'],
      'unit': m['unit'],
      'quantity': _num(m['quantity']),
      'status': m['status'],
      'recipient_name': _fio(m, 'emp'),
      'requested_by_name': _fio(m, 'req'),
      'created_at': _iso(m['created_at']),
      'issued_at': m['issued_at'] == null ? null : _iso(m['issued_at']),
    };
  }

  /// Обработчик REST API v2: issueRequests.
  Future<Response> issueRequests(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [
        _roleCutter,
        _roleSeamstress,
        _roleStorekeeper,
        _roleAdmin,
      ]);
      final status = _trim(req.url.queryParameters['status']);
      final where = <String>[];
      final params = <String, Object?>{};
      if (user.roles.contains(_roleCutter) ||
          user.roles.contains(_roleSeamstress)) {
        where.add('(ir.requested_by = @emp:uuid OR ir.employee_id = @emp:uuid)');
        params['emp'] = user.employeeId;
      }
      if (status.isNotEmpty) {
        if (!const ['created', 'issued', 'cancelled'].contains(status)) {
          throw V2Exception(422, 'Неизвестный статус выдачи');
        }
        where.add('ir.status = @status:text::atelier.issue_status');
        params['status'] = status;
      }
      final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
      final page = _pageParams(req, defaultLimit: 200);
      final r = await s.execute(
        sql('''
          SELECT ir.id::text AS id, ir.order_id::text AS order_id,
                 o.number, ir.quantity, ir.status::text AS status,
                 ir.created_at, ir.issued_at, m.name AS material, om.unit,
                 e.last_name AS emp_last_name, e.first_name AS emp_first_name,
                 e.patronymic AS emp_patronymic,
                 er.last_name AS req_last_name, er.first_name AS req_first_name
            FROM atelier.issue_request ir
            JOIN atelier.customer_order o ON o.id = ir.order_id
            JOIN atelier.order_material om ON om.id = ir.order_material_id
            JOIN atelier.material m ON m.id = om.material_id
            LEFT JOIN atelier.employee e ON e.id = ir.employee_id
            LEFT JOIN atelier.employee er ON er.id = ir.requested_by
            $whereSql
           ORDER BY ir.created_at DESC
           LIMIT @limit:int OFFSET @offset:int
        '''),
        parameters: {
          ...params,
          'limit': page.limit + 1,
          'offset': page.offset,
        },
      );
      final pageRows = _trimPageRows(r, page);
      return jsonResponse({
        'items': pageRows.rows.map((e) {
          final m = e.toColumnMap();
          return {
            'id': m['id'],
            'order_id': m['order_id'],
            'order_number': m['number'],
            'material': m['material'],
            'unit': m['unit'],
            'quantity': _num(m['quantity']),
            'status': m['status'],
            'recipient_name': _fio(m, 'emp'),
            'requested_by_name': _fio(m, 'req'),
            'created_at': _iso(m['created_at']),
            'issued_at': m['issued_at'] == null ? null : _iso(m['issued_at']),
          };
        }).toList(),
        'limit': page.limit,
        'offset': page.offset,
        'has_more': pageRows.hasMore,
      });
    });
  }

  Future<void> _notifyIssueRequest(Session s, String requestId) async {
    final request = await _issueRequestJson(s, requestId);
    await _notifyRole(
      s,
      _roleStorekeeper,
      'new_issue_request',
      vars: {
        'order_number': request['order_number'] as String,
        'material': request['material'] as String,
        'quantity': _intString(request['quantity']),
        'unit': request['unit'] as String,
        'employee': request['recipient_name'] as String,
      },
      includeOrderId: false,
    );
  }

  /// Обработчик REST API v2: createIssueRequest.
  Future<Response> createIssueRequest(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleCutter, _roleSeamstress, _roleAdmin]);
      final body = await _json(req);
      final orderId = _trim(body['order_id']);
      final orderMaterialId = _trim(body['order_material_id']);
      final qty = _num(body['quantity']);
      final employeeId = _trim(body['employee_id']);
      final key = _trim(
          req.headers['idempotency-key'] ?? body['idempotency_key']);
      if (orderId.isEmpty || orderMaterialId.isEmpty ||
          qty == null || employeeId.isEmpty) {
        throw V2Exception(422, 'Заполните заказ, материал и получателя');
      }
      var existed = false;
      if (key.isNotEmpty) {
        final existing = await s.execute(
          sql('''SELECT 1 FROM atelier.issue_request
                   WHERE idempotency_key = @key:text'''),
          parameters: {'key': key},
        );
        existed = existing.isNotEmpty;
      }
      final r = await s.execute(
        sql('''SELECT atelier.fn_create_issue_request(
                  @order:uuid, @om:uuid, @qty:numeric, @employee:uuid,
                  NULLIF(@key:text, ''))'''),
        parameters: {
          'order': orderId,
          'om': orderMaterialId,
          'qty': qty,
          'employee': employeeId,
          'key': key,
        },
      );
      final requestId = r.first[0] as String;
      if (!existed) await _notifyIssueRequest(s, requestId);
      return jsonResponse(await _issueRequestJson(s, requestId),
          status: 201);
    });
  }

  /// Обработчик REST API v2: processIssueRequest.
  Future<Response> processIssueRequest(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleStorekeeper, _roleAdmin]);
      final body = await _json(req);
      if (body['force'] == true) {
        if (!user.isAdmin) {
          throw V2Exception(403, 'Принудительная выдача доступна администратору');
        }
        final reason = _trim(body['reason']);
        if (reason.isEmpty) {
          throw V2Exception(422, 'Укажите основание принудительного действия');
        }
        await s.execute(
          sql('SELECT atelier.fn_set_audit_context(@reason:text, true)'),
          parameters: {'reason': reason},
        );
      }
      await s.execute(
        sql('SELECT atelier.fn_issue_request(@id:uuid)'),
        parameters: {'id': id},
      );
      return jsonResponse(await _issueRequestJson(s, id));
    });
  }

  // ------------------------------------------------------------- staff directory
  /// Обработчик REST API v2: staffDirectory.
  Future<Response> staffDirectory(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, _staffRoles);
      final r = await s.execute(sql('''
        SELECT e.id::text AS id, e.last_name, e.first_name, e.patronymic,
               e.active,
               COALESCE((
                   SELECT json_agg(rr.code ORDER BY rr.code)
                     FROM atelier.account a
                     JOIN atelier.account_role ar ON ar.account_id = a.id
                     JOIN atelier.role rr ON rr.id = ar.role_id
                    WHERE a.employee_id = e.id AND a.active
               ), '[]'::json)::text AS roles_json
          FROM atelier.employee e
          JOIN atelier.account a ON a.employee_id = e.id
         WHERE e.active
           AND atelier.fn_account_usable(a.id)
         ORDER BY e.last_name, e.first_name
      '''));
      return jsonResponse({
        'items': r.map((e) {
          final m = e.toColumnMap();
          final roles = (jsonDecode(m['roles_json'] as String) as List)
              .map((e) => e.toString())
              .toList();
          return {
            'id': m['id'],
            'name': _fio(m, ''),
            'roles': roles,
            'role_labels': roles.map((e) => _roleLabels[e] ?? e).toList(),
          };
        }).toList()
      });
    });
  }

  // ------------------------------------------------------------- admin: force
  /// Обработчик REST API v2: forceOrder.
  Future<Response> forceOrder(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final status = _trim(body['status']);
      final reason = _trim(body['reason']);
      if (status.isEmpty) throw V2Exception(422, 'Укажите новый статус заказа');
      if (reason.isEmpty) {
        throw V2Exception(422, 'Укажите основание принудительного действия');
      }
      final curRes = await s.execute(
        sql('''SELECT current_action::text AS current_action,
                      responsible_role_code,
                      responsible_employee_id,
                      cutter_id
                 FROM atelier.customer_order WHERE id = @id:uuid'''),
        parameters: {'id': id},
      );
      if (curRes.isEmpty) throw V2Exception(404, 'Заказ не найден');
      final cur = curRes.first.toColumnMap();
      final action = body.containsKey('current_action')
          ? _trim(body['current_action'])
          : _trim(cur['current_action']);
      final role = body.containsKey('responsible_role_code')
          ? _trim(body['responsible_role_code'])
          : (cur['responsible_role_code'] as String? ?? '');
      final employee = body.containsKey('responsible_employee_id')
          ? _trim(body['responsible_employee_id'])
          : (cur['responsible_employee_id'] as String? ?? '');
      final cutter = body.containsKey('cutter_id')
          ? _trim(body['cutter_id'])
          : (cur['cutter_id'] as String? ?? '');
      await s.execute(
        sql('''SELECT atelier.fn_admin_force_order(
                  @id:uuid, @status:text, @action:text, @role:text,
                  NULLIF(@employee:text, '')::uuid,
                  NULLIF(@cutter:text, '')::uuid, @reason:text)'''),
        parameters: {
          'id': id,
          'status': status,
          'action': action.isEmpty ? 'none' : action,
          'role': role,
          'employee': employee,
          'cutter': cutter,
          'reason': reason,
        },
      );
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  /// Обработчик REST API v2: forceFinal.
  Future<Response> forceFinal(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final amount = _num(body['amount']);
      final reason = _trim(body['reason']);
      if (amount == null) {
        throw V2Exception(422, 'Укажите окончательную стоимость работ');
      }
      if (reason.isEmpty) {
        throw V2Exception(422, 'Укажите основание принудительного действия');
      }
      await s.execute(
        sql('''SELECT atelier.fn_admin_force_final(
                  @id:uuid, @amount:numeric, @reason:text)'''),
        parameters: {'id': id, 'amount': amount, 'reason': reason},
      );
      return jsonResponse(await _loadOrderDetail(s, user, id));
    });
  }

  // ------------------------------------------------------------- admin: audit
  Map<String, dynamic> _auditJson(Map<String, dynamic> m) {
    Object? details = m['details_json'];
    if (details is String) {
      try {
        details = jsonDecode(details);
      } catch (_) {
        details = <String, dynamic>{};
      }
    }
    return {
      'id': m['id'],
      'created_at': _iso(m['created_at']),
      'action': m['action'],
      'entity': m['entity'],
      'entity_id': m['entity_id'],
      'order_id': m['order_id'],
      'order_number': m['order_number'],
      'actor_role_code': m['actor_role_code'],
      'actor_name': m['actor_name'],
      'reason': m['reason'],
      'forced': m['forced'] == true,
      'details': details ?? <String, dynamic>{},
    };
  }

  /// Обработчик REST API v2: adminAudit.
  Future<Response> adminAudit(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final qp = req.url.queryParameters;
      final where = <String>[];
      final params = <String, Object?>{};
      final entity = _trim(qp['entity']);
      final action = _trim(qp['action']);
      final actor = _trim(qp['account_id']);
      final order = _trim(qp['order_id']);
      final query = _trim(qp['q']);
      final from = _trim(qp['from']);
      final to = _trim(qp['to']);
      if (entity.isNotEmpty) {
        where.add('al.entity = @entity:text');
        params['entity'] = entity;
      }
      if (action.isNotEmpty) {
        where.add('al.action = @action:text');
        params['action'] = action;
      }
      if (actor.isNotEmpty) {
        where.add('al.account_id = @actor:text::uuid');
        params['actor'] = actor;
      }
      if (order.isNotEmpty) {
        where.add('al.order_id = @order:text::uuid');
        params['order'] = order;
      }
      if (from.isNotEmpty) {
        if (!_isIsoDate(from)) throw V2Exception(422, 'Некорректная дата начала');
        where.add(
            "al.created_at >= (@from:text::date::timestamp AT TIME ZONE 'Europe/Moscow')");
        params['from'] = from;
      }
      if (to.isNotEmpty) {
        if (!_isIsoDate(to)) throw V2Exception(422, 'Некорректная дата окончания');
        where.add(
            "al.created_at < ((@to:text::date + 1)::timestamp AT TIME ZONE 'Europe/Moscow')");
        params['to'] = to;
      }
      if (query.isNotEmpty) {
        where.add('''(
            al.entity ILIKE '%' || @q:text || '%'
            OR al.entity_id ILIKE '%' || @q:text || '%'
            OR al.action ILIKE '%' || @q:text || '%'
            OR COALESCE(o.number, '') ILIKE '%' || @q:text || '%'
            OR COALESCE(c.last_name || ' ' || c.first_name, '') ILIKE '%' || @q:text || '%'
            OR COALESCE(e.last_name || ' ' || e.first_name, '') ILIKE '%' || @q:text || '%'
            OR al.details::text ILIKE '%' || @q:text || '%'
        )''');
        params['q'] = query;
      }
      final limit = (_int(qp['limit']) ?? 100).clamp(1, 500);
      final offset = (_int(qp['offset']) ?? 0).clamp(0, 1000000);
      final whereSql = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';
      const fromSql = '''
        FROM atelier.audit_log al
        LEFT JOIN atelier.account ac ON ac.id = al.account_id
        LEFT JOIN atelier.client c ON c.id = ac.client_id
        LEFT JOIN atelier.employee e ON e.id = ac.employee_id
        LEFT JOIN atelier.customer_order o ON o.id = al.order_id
      ''';
      const selectSql = '''
        SELECT al.id::text AS id, al.created_at,
               al.action, al.entity, al.entity_id,
               al.order_id::text AS order_id,
               al.actor_role_code, al.reason, al.forced,
               al.details::text AS details_json,
               o.number AS order_number,
               COALESCE(
                   NULLIF(btrim(concat_ws(' ', c.last_name, c.first_name, c.patronymic)), ''),
                   NULLIF(btrim(concat_ws(' ', e.last_name, e.first_name, e.patronymic)), ''),
                   ac.login
               ) AS actor_name
      ''';
      final totalRes = await s.execute(
        sql('SELECT count(*) $fromSql $whereSql'),
        parameters: params,
      );
      final rows = await s.execute(
        sql('$selectSql $fromSql $whereSql '
            'ORDER BY al.id DESC LIMIT @limit:int OFFSET @offset:int'),
        parameters: {...params, 'limit': limit, 'offset': offset},
      );
      return jsonResponse({
        'items': rows
            .map((r) => _auditJson(r.toColumnMap()))
            .toList(),
        'total': totalRes.first[0] as int,
        'limit': limit,
        'offset': offset,
      });
    });
  }

  Future<List<Map<String, dynamic>>> _orderAuditEvents(
    Session s,
    V2User user,
    String orderId, {
    required bool canViewPayments,
    required bool canViewPurchase,
    required bool canViewIssue,
    required bool canViewAppointments,
    required bool canViewNotes,
  }) async {
    if (user.isClient) return const [];
    final rows = await s.execute(
      sql('''
        SELECT al.id::text AS id, al.created_at, al.action, al.entity,
               al.entity_id, al.order_id::text AS order_id,
               al.actor_role_code, al.reason, al.forced,
               al.details::text AS details_json,
               o.number AS order_number,
               COALESCE(
                   NULLIF(btrim(concat_ws(' ', c.last_name, c.first_name, c.patronymic)), ''),
                   NULLIF(btrim(concat_ws(' ', e.last_name, e.first_name, e.patronymic)), ''),
                   ac.login
               ) AS actor_name
          FROM atelier.audit_log al
          LEFT JOIN atelier.account ac ON ac.id = al.account_id
          LEFT JOIN atelier.client c ON c.id = ac.client_id
          LEFT JOIN atelier.employee e ON e.id = ac.employee_id
          LEFT JOIN atelier.customer_order o ON o.id = al.order_id
         WHERE al.order_id = @id:uuid
         ORDER BY al.id DESC
         LIMIT 500
      '''),
      parameters: {'id': orderId},
    );
    final hidden = <String>{
      if (!canViewPayments) 'payment',
      if (!canViewPurchase) 'purchase_request',
      if (!canViewIssue) ...['issue_request', 'stock_movement'],
      if (!canViewAppointments) 'appointment',
      if (!canViewNotes) 'order_note',
      'notification',
    };
    return rows
        .map((r) => r.toColumnMap())
        .where((m) => !hidden.contains(m['entity']))
        .map(_auditJson)
        .toList();
  }

  // ------------------------------------------------------------- admin: roles
  /// Обработчик REST API v2: roles.
  Future<Response> roles(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final r = await s.execute(sql('''
        SELECT r.code, r.name,
               (SELECT count(*)
                  FROM atelier.account_role ar
                  JOIN atelier.account a ON a.id = ar.account_id
                  JOIN atelier.employee e ON e.id = a.employee_id
                 WHERE ar.role_id = r.id AND e.active) AS employees
          FROM atelier.role r
         ORDER BY CASE WHEN r.code = 'admin' THEN 0 ELSE 1 END, r.code
      '''));
      return jsonResponse({
        'items': r.map((e) {
          final m = e.toColumnMap();
          return {
            'code': m['code'],
            'name': m['name'],
            'employees': m['employees'],
          };
        }).toList()
      });
    });
  }

  /// Обработчик REST API v2: updateRole.
  Future<Response> updateRole(Request req, String code) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final name = _trim(body['name']);
      if (name.isEmpty || name.length > 100) {
        throw V2Exception(422, 'Укажите название роли (до 100 символов)');
      }
      final r = await s.execute(
        sql('''UPDATE atelier.role SET name = @name:text
                WHERE code = @code:text
            RETURNING code, name'''),
        parameters: {'name': name, 'code': code},
      );
      if (r.isEmpty) throw V2Exception(404, 'Роль не найдена');
      final m = r.first.toColumnMap();
      return jsonResponse({'code': m['code'], 'name': m['name']});
    });
  }

  // ------------------------------------------------------------- admin: staff
  /// Обработчик REST API v2: employees.
  Future<Response> employees(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final r = await s.execute(sql('''
        SELECT e.id::text AS id, e.last_name, e.first_name, e.patronymic,
               e.phone, e.email, e.active, e.hired_at,
               a.id::text AS account_id, a.login, a.active AS account_active,
               a.activated_at, a.block_reason,
               to_char(a.blocked_until, 'YYYY-MM-DD') AS blocked_until,
               (a.blocked_until IS NOT NULL
                AND a.blocked_until >= (now() AT TIME ZONE 'Europe/Moscow')::date)
                   AS blocked,
               COALESCE((
                   SELECT json_agg(rr.code ORDER BY rr.code)
                     FROM atelier.account_role ar
                     JOIN atelier.role rr ON rr.id = ar.role_id
                    WHERE ar.account_id = a.id
               ), '[]'::json)::text AS roles_json
          FROM atelier.employee e
          JOIN atelier.account a ON a.employee_id = e.id
         ORDER BY e.last_name, e.first_name
      '''));
      return jsonResponse({
        'items': r.map((e) {
          final m = e.toColumnMap();
          return {
            'id': m['id'],
            'name': _fio(m, ''),
            'last_name': m['last_name'],
            'first_name': m['first_name'],
            'patronymic': m['patronymic'],
            'phone': m['phone'],
            'email': m['email'],
            'active': m['active'],
            'hired_at': m['hired_at'].toString(),
            'account_id': m['account_id'],
            'login': m['login'],
            'account_active': m['account_active'],
            'activated': m['activated_at'] != null,
            'blocked': m['blocked'] == true,
            'blocked_until': m['blocked_until'],
            'block_reason': m['block_reason'],
            'roles': (jsonDecode(m['roles_json'] as String) as List)
                .map((e) => e.toString())
                .toList(),
          };
        }).toList()
      });
    });
  }

  /// Обработчик REST API v2: createEmployee.
  Future<Response> createEmployee(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final lastName = _trim(body['last_name']);
      final firstName = _trim(body['first_name']);
      final patronymic = _trim(body['patronymic']);
      final phone = _phoneNormalize(_trim(body['phone']));
      final email = _trim(body['email']);
      final login = _trim(body['login']);
      final password = _trim(body['password']);
      final role = _trim(body['role']);
      if (lastName.isEmpty || firstName.isEmpty || phone.isEmpty ||
          login.isEmpty || password.length < 8) {
        throw V2Exception(422,
            'Заполните фамилию, имя, телефон (+7 999 000-00-01), логин и пароль (не короче 8 символов).');
      }
      if (!const [_roleReceiver, _roleCutter, _roleSeamstress,
              _roleStorekeeper, _roleAdmin].contains(role)) {
        throw V2Exception(422, 'Неизвестная роль сотрудника');
      }
      final emp = await s.execute(
        sql('''
          INSERT INTO atelier.employee
              (id, last_name, first_name, patronymic, phone, email)
          VALUES (gen_random_uuid(), @last:text, @first:text,
                  NULLIF(@patronymic:text, ''), @phone:text,
                  NULLIF(@email:text, ''))
          RETURNING id::text AS id
        '''),
        parameters: {
          'last': lastName,
          'first': firstName,
          'patronymic': patronymic,
          'phone': phone,
          'email': email,
        },
      );
      final employeeId = emp.first[0] as String;
      final hash = BCrypt.hashpw(password, BCrypt.gensalt(logRounds: 10));
      final account = await s.execute(
        sql('''
          INSERT INTO atelier.account
              (id, login, password_hash, employee_id, active, activated_at)
          VALUES (gen_random_uuid(), @login:text, @hash:text, @employee:uuid,
                  true, now())
          RETURNING id::text AS id
        '''),
        parameters: {
          'login': login,
          'hash': hash,
          'employee': employeeId,
        },
      );
      final accountId = account.first[0] as String;
      await s.execute(
        sql('''INSERT INTO atelier.account_role (account_id, role_id)
               SELECT @account:uuid, id FROM atelier.role
                WHERE code = @role:text
               ON CONFLICT DO NOTHING'''),
        parameters: {'account': accountId, 'role': role},
      );
      return jsonResponse({
        'id': employeeId,
        'account_id': accountId,
        'name': '$lastName $firstName ${patronymic.trim()}'.trim(),
        'login': login,
        'role': role,
      }, status: 201);
    });
  }

  /// Обработчик REST API v2: updateEmployee.
  Future<Response> updateEmployee(Request req, String id) {
    return _authorized(req, (s, actor) async {
      _requireRoles(actor, [_roleAdmin]);
      final body = await _json(req);
      final currentRes = await s.execute(
        sql('''
          SELECT e.last_name, e.first_name, e.patronymic, e.phone, e.email,
                 e.active, a.id::text AS account_id,
                 to_char(a.blocked_until, 'YYYY-MM-DD') AS blocked_until,
                 a.block_reason,
                 COALESCE((
                     SELECT json_agg(rr.code ORDER BY
                         CASE WHEN rr.code = 'admin' THEN 0 ELSE 1 END, rr.code)
                       FROM atelier.account_role ar
                       JOIN atelier.role rr ON rr.id = ar.role_id
                      WHERE ar.account_id = a.id
                 ), '[]'::json)::text AS roles_json
            FROM atelier.employee e
            JOIN atelier.account a ON a.employee_id = e.id
           WHERE e.id = @id:uuid
        '''),
        parameters: {'id': id},
      );
      if (currentRes.isEmpty) throw V2Exception(404, 'Сотрудник не найден');
      final cur = currentRes.first.toColumnMap();
      final currentRoles = (jsonDecode(cur['roles_json'] as String) as List)
          .map((e) => e.toString())
          .toList();

      String lastName = (cur['last_name'] as String?) ?? '';
      String firstName = (cur['first_name'] as String?) ?? '';
      String? patronymic = (cur['patronymic'] as String?)?.trim();
      String phone = (cur['phone'] as String?) ?? '';
      String? email = (cur['email'] as String?)?.trim();
      bool newActive = cur['active'] as bool;
      String? newBlockedUntil =
          (cur['blocked_until'] as String?)?.trim().isEmpty == true
              ? null
              : (cur['blocked_until'] as String?)?.trim();
      String? newBlockReason = (cur['block_reason'] as String?)?.trim();

      const allowedRoles = [
        _roleReceiver,
        _roleCutter,
        _roleSeamstress,
        _roleStorekeeper,
        _roleAdmin,
      ];

      String? providedRole;
      if (body.containsKey('role')) {
        providedRole = _trim(body['role']);
        if (!allowedRoles.contains(providedRole)) {
          throw V2Exception(422, 'Неизвестная роль сотрудника');
        }
      }
      if (body.containsKey('active')) {
        if (body['active'] is! bool) {
          throw V2Exception(422, 'Поле active должно быть логическим');
        }
        newActive = body['active'] as bool;
      }
      if (body.containsKey('last_name')) {
        lastName = _trim(body['last_name']);
        if (lastName.isEmpty) {
          throw V2Exception(422, 'Укажите фамилию');
        }
      }
      if (body.containsKey('first_name')) {
        firstName = _trim(body['first_name']);
        if (firstName.isEmpty) {
          throw V2Exception(422, 'Укажите имя');
        }
      }
      if (body.containsKey('patronymic')) {
        final v = _trim(body['patronymic']);
        patronymic = v.isEmpty ? null : v;
      }
      if (body.containsKey('phone')) {
        phone = _phoneNormalize(_trim(body['phone']));
        if (!RegExp(r'^\+?[0-9][0-9 ()-]{9,19}$').hasMatch(phone)) {
          throw V2Exception(422, 'Телефон должен быть в формате +7 999 000-00-01.');
        }
      }
      if (body.containsKey('email')) {
        final v = _trim(body['email']);
        if (v.isNotEmpty &&
            !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) {
          throw V2Exception(422, 'Некорректный email');
        }
        email = v.isEmpty ? null : v;
      }
      if (body.containsKey('blocked_until')) {
        final v = _trim(body['blocked_until']);
        if (v.isEmpty) {
          newBlockedUntil = null;
        } else {
          if (!_isIsoDate(v)) {
            throw V2Exception(422, 'Некорректная дата окончания блокировки');
          }
          if (v.compareTo(_mskToday()) < 0) {
            throw V2Exception(422, 'Дата окончания блокировки уже прошла');
          }
          newBlockedUntil = v;
        }
      }
      if (body.containsKey('block_reason')) {
        final v = _trim(body['block_reason']);
        newBlockReason = v.isEmpty ? null : v;
      }
      if (!newActive) {
        newBlockedUntil = null;
        newBlockReason = null;
      }
      if (newBlockedUntil == null) {
        newBlockReason = null;
      } else if (newBlockReason == null || newBlockReason.isEmpty) {
        throw V2Exception(422, 'Укажите причину временной блокировки');
      }

      final nowBlocked =
          newBlockedUntil != null && newBlockedUntil.compareTo(_mskToday()) >= 0;
      final oldIsAdmin = currentRoles.contains(_roleAdmin);
      final newIsAdmin = providedRole == null
          ? currentRoles.contains(_roleAdmin)
          : providedRole == _roleAdmin;
      final willRemainAdmin = newActive && newIsAdmin && !nowBlocked;
      if (oldIsAdmin && !willRemainAdmin) {
        final otherAdmins = await s.execute(
          sql('''
            SELECT count(*)
              FROM atelier.account aa
             WHERE aa.id <> @account:uuid
               AND atelier.fn_account_usable(aa.id)
               AND EXISTS (
                   SELECT 1
                     FROM atelier.account_role ar
                     JOIN atelier.role rr ON rr.id = ar.role_id
                    WHERE ar.account_id = aa.id AND rr.code = 'admin')
          '''),
          parameters: {'account': cur['account_id']},
        );
        if ((otherAdmins.first[0] as int) == 0) {
          throw V2Exception(409,
              'Нельзя заблокировать, деактивировать или снять роль '
              'с последнего активного администратора');
        }
      }

      final oldIsCutter = currentRoles.contains(_roleCutter);
      final newIsCutter = providedRole == null
          ? currentRoles.contains(_roleCutter)
          : providedRole == _roleCutter;
      final shouldCancelBookings = oldIsCutter &&
          (!newIsCutter || !newActive || nowBlocked);

      final auditReason = _trim(body['reason']);
      final contextReason =
          auditReason.isNotEmpty ? auditReason : (nowBlocked ? newBlockReason : null);
      await s.execute(
        sql('''SELECT atelier.fn_set_audit_context(@reason:text, false)'''),
        parameters: {'reason': (contextReason ?? '').trim()},
      );

      if (shouldCancelBookings) {
        final bookings = await s.execute(
          sql('''
            SELECT a.id::text AS id, a.order_id::text AS order_id,
                   o.number AS order_number, a.kind::text AS kind
              FROM atelier.appointment a
              JOIN atelier.customer_order o ON o.id = a.order_id
             WHERE a.cutter_id = @emp:uuid
               AND a.status = 'booked'
             ORDER BY a.created_at
          '''),
          parameters: {'emp': id},
        );
        for (final booking in bookings) {
          final b = booking.toColumnMap();
          await s.execute(
            sql('''SELECT atelier.fn_cancel_appointment(
                      @id:uuid, false, NULLIF(@reason:text, ''))'''),
            parameters: {
              'id': b['id'],
              'reason': contextReason ?? '',
            },
          );
          await _notifyClient(
            s,
            b['order_id'] as String,
            'appointment_cancelled',
            vars: {
              'kind': _appointmentKindLabels[b['kind']] ?? b['kind'],
            },
            actionType: 'book',
          );
        }
        await s.execute(
          sql('''
            UPDATE atelier.customer_order o
               SET cutter_id = NULL,
                   responsible_role_code = 'client',
                   responsible_employee_id = NULL,
                   updated_at = now()
             WHERE o.cutter_id = @emp:uuid
               AND o.status IN ('awaiting_measurement', 'awaiting_fitting')
               AND NOT EXISTS (
                   SELECT 1 FROM atelier.appointment a
                    WHERE a.order_id = o.id AND a.status = 'booked')
          '''),
          parameters: {'emp': id},
        );
      }

      await s.execute(
        sql('''
          UPDATE atelier.employee
             SET last_name = @last:text,
                 first_name = @first:text,
                 patronymic = NULLIF(@patronymic:text, ''),
                 phone = @phone:text,
                 email = NULLIF(@email:text, ''),
                 active = @active:boolean
           WHERE id = @id:uuid
        '''),
        parameters: {
          'last': lastName,
          'first': firstName,
          'patronymic': patronymic ?? '',
          'phone': phone,
          'email': email ?? '',
          'active': newActive,
          'id': id,
        },
      );
      await s.execute(
        sql('''
          UPDATE atelier.account
             SET active = @active:boolean,
                 blocked_until = NULLIF(@blocked_until:text, '')::date,
                 block_reason = NULLIF(@block_reason:text, '')
           WHERE id = @account:uuid
        '''),
        parameters: {
          'active': newActive,
          'blocked_until': newBlockedUntil ?? '',
          'block_reason': newBlockReason ?? '',
          'account': cur['account_id'],
        },
      );

      final roleChanged = providedRole != null &&
          !(currentRoles.length == 1 && currentRoles.first == providedRole);
      if (roleChanged) {
        await s.execute(
          sql('''DELETE FROM atelier.account_role
                  WHERE account_id = @account:uuid'''),
          parameters: {'account': cur['account_id']},
        );
        await s.execute(
          sql('''INSERT INTO atelier.account_role (account_id, role_id)
                 SELECT @account:uuid, id FROM atelier.role
                  WHERE code = @role:text
                 ON CONFLICT DO NOTHING'''),
          parameters: {'account': cur['account_id'], 'role': providedRole},
        );
      }

      if (roleChanged || !newActive || nowBlocked) {
        await s.execute(
          sql('''UPDATE atelier.session
                    SET revoked_at = now()
                  WHERE account_id = @account:uuid
                    AND revoked_at IS NULL'''),
          parameters: {'account': cur['account_id']},
        );
      }

      return jsonResponse({
        'ok': true,
        'id': id,
        'account_id': cur['account_id'],
        'active': newActive,
        'blocked_until': newBlockedUntil,
        'block_reason': newBlockReason,
        'role': providedRole ??
            (currentRoles.isNotEmpty ? currentRoles.first : null),
      });
    });
  }

  // ------------------------------------------------------------- admin: cards
  Future<Map<String, dynamic>> _adminCardJson(
      Session s, Map<String, dynamic> base) async {
    final card = _cardSummary(base);
    final id = card['id'] as String;
    final fields = await s.execute(
      sql('''SELECT id::text AS id, name, unit, hint, field_type::text AS field_type,
                    required, sort_order
               FROM atelier.card_measurement_field
              WHERE card_id = @id:uuid
              ORDER BY sort_order, name'''),
      parameters: {'id': id},
    );
    final norms = await s.execute(
      sql('''SELECT m.id::text AS material_id, m.name, m.unit, n.quantity
               FROM atelier.card_material_norm n
               JOIN atelier.material m ON m.id = n.material_id
              WHERE n.card_id = @id:uuid
              ORDER BY m.name'''),
      parameters: {'id': id},
    );
    card['fields'] = fields.map((e) {
      final m = e.toColumnMap();
      return {
        'id': m['id'],
        'name': m['name'],
        'unit': m['unit'],
        'hint': m['hint'],
        'field_type': m['field_type'],
        'required': m['required'],
        'sort_order': m['sort_order'],
      };
    }).toList();
    card['norms'] = norms.map((e) {
      final m = e.toColumnMap();
      return {
        'material_id': m['material_id'],
        'name': m['name'],
        'unit': m['unit'],
        'quantity': _num(m['quantity']),
      };
    }).toList();
    return card;
  }

  /// Обработчик REST API v2: adminCards.
  Future<Response> adminCards(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final r = await s.execute(sql('''
        SELECT id::text AS id, code, kind::text AS kind, name, category,
               description, approx_work_price, duration_days,
               requires_measurement, active
          FROM atelier.card
         ORDER BY kind, category NULLS LAST, name
      '''));
      final items = <Map<String, dynamic>>[];
      for (final row in r) {
        items.add(await _adminCardJson(s, row.toColumnMap()));
      }
      return jsonResponse({'items': items});
    });
  }

  Future<void> _replaceCardDetails(
      Session s, String cardId, Map<String, dynamic> body) async {
    final hasFields = body.containsKey('fields');
    final hasNorms = body.containsKey('norms');
    if (hasFields) {
      await s.execute(
        sql('DELETE FROM atelier.card_measurement_field WHERE card_id = @id:uuid'),
        parameters: {'id': cardId},
      );
    }
    if (hasNorms) {
      await s.execute(
        sql('DELETE FROM atelier.card_material_norm WHERE card_id = @id:uuid'),
        parameters: {'id': cardId},
      );
    }
    final fields = _list(body['fields']);
    if (hasFields) {
      for (var i = 0; i < fields.length; i++) {
        final f = _map(fields[i]);
      final name = _trim(f['name']);
      final type = _trim(f['field_type']) == 'text' ? 'text' : 'number';
      final unit = _trim(f['unit']);
      if (name.isEmpty) continue;
      if (type == 'number' && unit.isEmpty) {
        throw V2Exception(422, 'Для числового поля нужна единица измерения');
      }
      await s.execute(
        sql('''
          INSERT INTO atelier.card_measurement_field
              (card_id, name, unit, hint, field_type, required, sort_order)
          VALUES (@card:uuid, @name:text, NULLIF(@unit:text, ''),
                  NULLIF(@hint:text, ''), @type:text::atelier.field_type,
                  @required:boolean, @sort:int4)
        '''),
        parameters: {
          'card': cardId,
          'name': name,
          'unit': unit,
          'hint': _trim(f['hint']),
          'type': type,
          'required': _boolValue(f['required'], true),
          'sort': _int(f['sort_order']) ?? i + 1,
          },
        );
      }
    }
    final norms = _list(body['norms']);
    if (hasNorms) {
      for (final n in norms) {
        final norm = _map(n);
      final materialId = _trim(norm['material_id']);
      final qty = _num(norm['quantity']);
      if (materialId.isEmpty || qty == null || qty <= 0) continue;
      await s.execute(
        sql('''
          INSERT INTO atelier.card_material_norm (card_id, material_id, quantity)
          VALUES (@card:uuid, @material:uuid, @qty:numeric)
          ON CONFLICT (card_id, material_id)
          DO UPDATE SET quantity = EXCLUDED.quantity
        '''),
        parameters: {
          'card': cardId,
          'material': materialId,
          'qty': qty,
          },
        );
      }
    }
  }

  /// Обработчик REST API v2: createCard.
  Future<Response> createCard(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final code = _trim(body['code']);
      final kind = _trim(body['kind']);
      final name = _trim(body['name']);
      if (code.isEmpty || name.isEmpty ||
          (kind != 'garment' && kind != 'service')) {
        throw V2Exception(422, 'Заполните код, вид и название карточки');
      }
      final price = _num(body['approx_work_price']) ?? 0;
      final duration = _int(body['duration_days']) ?? 1;
      final res = await s.execute(
        sql('''
          INSERT INTO atelier.card
              (id, code, kind, name, category, description,
               approx_work_price, duration_days, requires_measurement, active)
          VALUES
              (gen_random_uuid(), @code:text, @kind:text::atelier.card_kind,
               @name:text, NULLIF(@category:text, ''), NULLIF(@description:text, ''),
               @price:numeric, @duration:int4, @requires:boolean,
               @active:boolean)
          RETURNING id::text AS id
        '''),
        parameters: {
          'code': code,
          'kind': kind,
          'name': name,
          'category': _trim(body['category']),
          'description': _trim(body['description']),
          'price': price,
          'duration': duration,
          'requires': _boolValue(body['requires_measurement'], false),
          'active': _boolValue(body['active'], true),
        },
      );
      final cardId = res.first[0] as String;
      await _replaceCardDetails(s, cardId, body);
      final base = await s.execute(
        sql('''SELECT id::text AS id, code, kind::text AS kind, name, category,
                      description, approx_work_price, duration_days,
                      requires_measurement, active
                 FROM atelier.card WHERE id = @id:uuid'''),
        parameters: {'id': cardId},
      );
      return jsonResponse(await _adminCardJson(s, base.first.toColumnMap()),
          status: 201);
    });
  }

  /// Обработчик REST API v2: updateCard.
  Future<Response> updateCard(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final updated = await s.execute(
        sql('''
          UPDATE atelier.card
             SET code = COALESCE(NULLIF(@code:text, ''), code),
                 kind = COALESCE(NULLIF(@kind:text, '')::atelier.card_kind, kind),
                 name = COALESCE(NULLIF(@name:text, ''), name),
                 category = CASE WHEN @has_category:boolean
                                 THEN NULLIF(@category:text, '') ELSE category END,
                 description = CASE WHEN @has_description:boolean
                                    THEN NULLIF(@description:text, '')
                                    ELSE description END,
                 approx_work_price = COALESCE(@price:numeric, approx_work_price),
                 duration_days = COALESCE(@duration:int4, duration_days),
                 requires_measurement = COALESCE(@requires:boolean,
                                                 requires_measurement),
                 active = COALESCE(@active:boolean, active)
           WHERE id = @id:uuid
           RETURNING id
        '''),
        parameters: {
          'id': id,
          'code': _trim(body['code']),
          'kind': _trim(body['kind']),
          'name': _trim(body['name']),
          'category': _trim(body['category']),
          'description': _trim(body['description']),
          'has_category': body.containsKey('category'),
          'has_description': body.containsKey('description'),
          'price': _num(body['approx_work_price']),
          'duration': _int(body['duration_days']),
          'requires': body['requires_measurement'] is bool
              ? body['requires_measurement']
              : null,
          'active': body['active'] is bool ? body['active'] : null,
        },
      );
      if (updated.isEmpty) throw V2Exception(404, 'Карточка не найдена');
      await _replaceCardDetails(s, id, body);
      final base = await s.execute(
        sql('''SELECT id::text AS id, code, kind::text AS kind, name, category,
                      description, approx_work_price, duration_days,
                      requires_measurement, active
                 FROM atelier.card WHERE id = @id:uuid'''),
        parameters: {'id': id},
      );
      return jsonResponse(await _adminCardJson(s, base.first.toColumnMap()));
    });
  }

  // ------------------------------------------------------------- admin: templates
  /// Обработчик REST API v2: templates.
  Future<Response> templates(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final r = await s.execute(sql('''
        SELECT id::text AS id, code, name, audience::text AS audience,
               title_template, body_template, is_manual, active, updated_at
          FROM atelier.notification_template
         ORDER BY code
      '''));
      return jsonResponse({
        'items': r.map((e) {
          final m = e.toColumnMap();
          return {
            'id': m['id'],
            'code': m['code'],
            'name': m['name'],
            'audience': m['audience'],
            'title_template': m['title_template'],
            'body_template': m['body_template'],
            'is_manual': m['is_manual'],
            'active': m['active'],
            'updated_at': _iso(m['updated_at']),
          };
        }).toList()
      });
    });
  }

  /// Обработчик REST API v2: updateTemplate.
  Future<Response> updateTemplate(Request req, String id) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final body = await _json(req);
      final r = await s.execute(
        sql('''
          UPDATE atelier.notification_template
             SET title_template = COALESCE(NULLIF(@title:text, ''),
                                           title_template),
                 body_template = COALESCE(NULLIF(@body:text, ''),
                                          body_template),
                 is_manual = COALESCE(@manual:boolean, is_manual),
                 active = COALESCE(@active:boolean, active)
           WHERE id = @id:uuid
           RETURNING id::text AS id, code, name, audience::text AS audience,
                     title_template, body_template, is_manual, active
        '''),
        parameters: {
          'id': id,
          'title': _trim(body['title_template'] ?? body['title']),
          'body': _trim(body['body_template'] ?? body['body']),
          'manual': body['is_manual'] is bool ? body['is_manual'] : null,
          'active': body['active'] is bool ? body['active'] : null,
        },
      );
      if (r.isEmpty) throw V2Exception(404, 'Шаблон не найден');
      final m = r.first.toColumnMap();
      return jsonResponse({
        'id': m['id'],
        'code': m['code'],
        'name': m['name'],
        'audience': m['audience'],
        'title_template': m['title_template'],
        'body_template': m['body_template'],
        'is_manual': m['is_manual'],
        'active': m['active'],
      });
    });
  }

  // ------------------------------------------------------------- dashboard
  /// Обработчик REST API v2: dashboard.
  Future<Response> dashboard(Request req) {
    return _authorized(req, (s, user) async {
      final role = user.roles.contains(_roleAdmin)
          ? _roleAdmin
          : user.roles.contains(_roleReceiver)
              ? _roleReceiver
              : user.roles.contains(_roleCutter)
                  ? _roleCutter
                  : user.roles.contains(_roleSeamstress)
                      ? _roleSeamstress
                      : user.roles.contains(_roleStorekeeper)
                          ? _roleStorekeeper
                          : _roleClient;

      final params = <String, Object?>{};
      String orderWhere = '';
      if (role == _roleCutter) {
        orderWhere = '''WHERE o.cutter_id = @emp:uuid
                        OR (o.cutter_id IS NULL AND o.status IN
                            ('awaiting_measurement', 'in_progress',
                             'awaiting_fitting', 'quality_check', 'ready'))''';
        params['emp'] = user.employeeId;
      } else if (role == _roleSeamstress) {
        orderWhere = "WHERE o.status IN ('in_progress', 'quality_check')";
      } else if (role == _roleClient) {
        orderWhere = 'WHERE o.client_id = @client:uuid';
        params['client'] = user.clientId;
      }

      final counts = <String, int>{};
      if (role != _roleStorekeeper) {
        final r = await s.execute(
          sql('''SELECT o.status::text AS status, count(*) AS n
                   FROM atelier.customer_order o
                   $orderWhere
                  GROUP BY o.status'''),
          parameters: params,
        );
        for (final row in r) {
          final m = row.toColumnMap();
          counts[m['status'] as String] = (m['n'] as int);
        }
      }

      final appointmentWhere = <String>[];
      final appParams = <String, Object?>{};
      if (role == _roleClient) {
        appointmentWhere.add('a.client_id = @client:uuid');
        appParams['client'] = user.clientId;
      } else if (role == _roleCutter) {
        appointmentWhere.add('a.cutter_id = @emp:uuid');
        appParams['emp'] = user.employeeId;
      }
      final appWhere = appointmentWhere.isEmpty
          ? ''
          : 'AND ${appointmentWhere.join(' AND ')}';
      var todayAppointments = 0;
      if (role != _roleStorekeeper) {
        final r = await s.execute(
          sql('''SELECT count(*) AS n
                   FROM atelier.appointment a
                   JOIN atelier.appointment_slot sl ON sl.id = a.slot_id
                  WHERE a.status = 'booked'
                    AND sl.starts_at::date = current_date
                    $appWhere'''),
          parameters: appParams,
        );
        todayAppointments = r.first[0] as int;
      }

      final purchase = <String, int>{};
      if (role == _roleStorekeeper || role == _roleReceiver || role == _roleAdmin) {
        final r = await s.execute(sql('''
          SELECT status::text AS status, count(*) AS n
            FROM atelier.purchase_request GROUP BY status
        '''));
        for (final row in r) {
          final m = row.toColumnMap();
          purchase[m['status'] as String] = m['n'] as int;
        }
      }

      final issues = <String, int>{};
      if (role == _roleStorekeeper || role == _roleCutter ||
          role == _roleSeamstress || role == _roleAdmin) {
        final r = await s.execute(sql('''
          SELECT status::text AS status, count(*) AS n
            FROM atelier.issue_request GROUP BY status
        '''));
        for (final row in r) {
          final m = row.toColumnMap();
          issues[m['status'] as String] = m['n'] as int;
        }
      }

      final unread = await s.execute(
        sql('''SELECT count(*) FROM atelier.notification
                WHERE account_id = @account:uuid AND read_at IS NULL'''),
        parameters: {'account': user.id},
      );

      return jsonResponse({
        'role': role,
        'role_label': _roleLabels[role],
        'orders_by_status': counts,
        'today_appointments': todayAppointments,
        'purchase_requests_by_status': purchase,
        'issue_requests_by_status': issues,
        'unread_notifications': unread.first[0],
      });
    });
  }

  // ------------------------------------------------------------- reports
  ({String from, String to}) _period(Request req) {
    final now = _mskNow();
    final first = DateTime(now.year, now.month, 1);
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final from = _trim(req.url.queryParameters['from']);
    final to = _trim(req.url.queryParameters['to']);
    return (from: from.isEmpty ? fmt(first) : from, to: to.isEmpty ? fmt(now) : to);
  }

  /// Обработчик REST API v2: reportSummary.
  Future<Response> reportSummary(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final period = _period(req);
      final orders = await s.execute(
        sql('''SELECT status::text AS status, count(*) AS n
                 FROM atelier.customer_order
                WHERE created_at::date BETWEEN @from:text::date AND @to:text::date
                GROUP BY status'''),
        parameters: {'from': period.from, 'to': period.to},
      );
      final payments = await s.execute(
        sql('''SELECT kind::text AS kind, method::text AS method,
                      COALESCE(SUM(amount), 0) AS total
                 FROM atelier.payment
                WHERE paid_at::date BETWEEN @from:text::date AND @to:text::date
                GROUP BY kind, method'''),
        parameters: {'from': period.from, 'to': period.to},
      );
      final debt = await s.execute(sql('''
        SELECT COALESCE(SUM(GREATEST(o.final_total - COALESCE(p.paid, 0), 0)), 0)
          FROM atelier.customer_order o
          LEFT JOIN (SELECT order_id, SUM(amount) AS paid
                       FROM atelier.payment GROUP BY order_id) p ON p.order_id = o.id
         WHERE o.final_total IS NOT NULL AND o.status NOT IN ('cancelled')
      '''));
      final stock = await s.execute(sql('''
        SELECT name, unit, stock_qty, reserved_qty,
               (stock_qty - reserved_qty) AS available_qty
          FROM atelier.material WHERE active ORDER BY name
      '''));
      final load = await s.execute(sql('''
        SELECT e.last_name, e.first_name, count(o.id) AS n
          FROM atelier.employee e
          LEFT JOIN atelier.customer_order o
            ON o.cutter_id = e.id
           AND o.status NOT IN ('issued', 'cancelled')
         WHERE atelier.fn_employee_has_role(e.id, 'cutter')
         GROUP BY e.id, e.last_name, e.first_name
         ORDER BY n DESC, e.last_name
      '''));
      return jsonResponse({
        'from': period.from,
        'to': period.to,
        'orders_by_status': orders.map((e) {
          final m = e.toColumnMap();
          return {'status': m['status'], 'count': m['n']};
        }).toList(),
        'payments': payments.map((e) {
          final m = e.toColumnMap();
          return {
            'kind': m['kind'],
            'method': m['method'],
            'total': _num(m['total']),
          };
        }).toList(),
        'debt_total': _num(debt.first[0]),
        'stock': stock.map((e) {
          final m = e.toColumnMap();
          return {
            'name': m['name'],
            'unit': m['unit'],
            'stock_qty': _num(m['stock_qty']),
            'reserved_qty': _num(m['reserved_qty']),
            'available_qty': _num(m['available_qty']),
          };
        }).toList(),
        'load': load.map((e) {
          final m = e.toColumnMap();
          return {'employee_name': _fio(m, ''), 'orders': m['n']};
        }).toList(),
      });
    });
  }

  /// Обработчик REST API v2: reportOrdersCsv.
  Future<Response> reportOrdersCsv(Request req) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleAdmin]);
      final period = _period(req);
      final rows = await s.execute(
        sql('''
          SELECT o.number, c.last_name, c.first_name, o.status::text AS status,
                 o.final_total, o.created_at,
                 COALESCE((SELECT SUM(amount) FROM atelier.payment p
                            WHERE p.order_id = o.id), 0) AS paid
            FROM atelier.customer_order o
            JOIN atelier.client c ON c.id = o.client_id
           WHERE o.created_at::date BETWEEN @from:text::date AND @to:text::date
           ORDER BY o.created_at
        '''),
        parameters: {'from': period.from, 'to': period.to},
      );
      final b = StringBuffer('number;client;status;total;paid;created_at\n');
      String esc(String s) {
        var v = s;
        if (v.isNotEmpty && '=+-@\t\r'.contains(v[0])) v = "'$v";
        return '"${v.replaceAll('"', '""')}"';
      }
      for (final r in rows) {
        final m = r.toColumnMap();
        b.writeln([
          esc(m['number'].toString()),
          esc(_fio(m, '')),
          esc(m['status'].toString()),
          _num(m['final_total'])?.toStringAsFixed(2) ?? '',
          _num(m['paid'])?.toStringAsFixed(2) ?? '',
          esc(_iso(m['created_at'])),
        ].join(';'));
      }
      return Response.ok('\uFEFF$b', headers: {
        'content-type': 'text/csv; charset=utf-8',
        'content-disposition':
            'attachment; filename="orders-${period.from}-${period.to}.csv"',
      });
    });
  }

  // ------------------------------------------------------------- notifications
  String _renderTemplate(String template, Map<String, String> vars) {
    var result = template;
    for (final entry in vars.entries) {
      result = result.replaceAll('{{${entry.key}}}', entry.value);
    }
    return result;
  }

  String _moneyText(Object? value) {
    final n = _num(value);
    if (n == null) return '—';
    return '${n.toStringAsFixed(2).replaceAll('.', ',')} ₽';
  }

  Future<({String title, String body})?> _template(
      Session s, String code) async {
    final r = await s.execute(
      sql('''SELECT title_template, body_template
               FROM atelier.notification_template
              WHERE code = @code:text AND active'''),
      parameters: {'code': code},
    );
    if (r.isEmpty) return null;
    final row = r.first.toColumnMap();
    return (
      title: row['title_template'] as String,
      body: row['body_template'] as String,
    );
  }

  Future<void> _notifyClient(
    Session s,
    String orderId,
    String templateCode, {
    Map<String, String> vars = const {},
    String? comment,
    String actionType = 'none',
  }) async {
    final template = await _template(s, templateCode);
    if (template == null) return;
    final r = await s.execute(
      sql('''SELECT o.number, o.client_id::text AS client_id
               FROM atelier.customer_order o
              WHERE o.id = @id:uuid'''),
      parameters: {'id': orderId},
    );
    if (r.isEmpty) return;
    final row = r.first.toColumnMap();
    final acc = await s.execute(
      sql('''SELECT id::text AS id FROM atelier.account
              WHERE client_id = @id:uuid AND active LIMIT 1'''),
      parameters: {'id': row['client_id']},
    );
    if (acc.isEmpty) return;
    final accountId = acc.first[0] as String;
    final allVars = <String, String>{
      ...vars,
      'order_number': row['number'] as String,
    };
    await s.execute(
      sql('''INSERT INTO atelier.notification
                 (id, account_id, order_id, template_id, title, body,
                  comment, action_type)
             SELECT gen_random_uuid(), @account:uuid, @order:uuid, nt.id,
                    @title:text, @body:text, NULLIF(@comment:text, ''),
                    @action:text
               FROM atelier.notification_template nt
              WHERE nt.code = @code:text
             LIMIT 1'''),
      parameters: {
        'account': accountId,
        'order': orderId,
        'code': templateCode,
        'title': _renderTemplate(template.title, allVars),
        'body': _renderTemplate(template.body, allVars),
        'comment': comment,
        'action': actionType,
      },
    );
  }

  Future<void> _notifyRole(
    Session s,
    String roleCode,
    String templateCode, {
    Map<String, String> vars = const {},
    String? orderId,
    String? comment,
    bool includeOrderId = false,
  }) async {
    final template = await _template(s, templateCode);
    if (template == null) return;
    final accounts = await s.execute(
      sql('''
        SELECT a.id::text AS id
          FROM atelier.account a
          JOIN atelier.account_role ar ON ar.account_id = a.id
          JOIN atelier.role r ON r.id = ar.role_id
         WHERE r.code = @role:text
           AND atelier.fn_account_usable(a.id)
      '''),
      parameters: {'role': roleCode},
    );
    for (final account in accounts) {
      await s.execute(
        sql('''INSERT INTO atelier.notification
                   (id, account_id, order_id, template_id, title, body,
                    comment, action_type)
               SELECT gen_random_uuid(), @account:uuid, @order:uuid, nt.id,
                      @title:text, @body:text, NULLIF(@comment:text, ''), 'none'
                 FROM atelier.notification_template nt
                WHERE nt.code = @code:text
               LIMIT 1'''),
        parameters: {
          'account': account[0],
          'order': includeOrderId ? orderId : null,
          'code': templateCode,
          'title': _renderTemplate(template.title, vars),
          'body': _renderTemplate(template.body, vars),
          'comment': comment,
        },
      );
    }
  }

  Future<void> _notifyPurchaseRequest(Session s, String requestId) async {
    final r = await s.execute(
      sql('''
        SELECT pr.order_id::text AS order_id, o.number, pr.quantity,
               m.name AS material, om.unit,
               e.last_name, e.first_name, e.patronymic
          FROM atelier.purchase_request pr
          JOIN atelier.customer_order o ON o.id = pr.order_id
          JOIN atelier.order_material om ON om.id = pr.order_material_id
          JOIN atelier.material m ON m.id = om.material_id
          LEFT JOIN atelier.employee e ON e.id = pr.requested_by
         WHERE pr.id = @id:uuid
      '''),
      parameters: {'id': requestId},
    );
    if (r.isEmpty) return;
    final m = r.first.toColumnMap();
    await _notifyRole(
      s,
      _roleStorekeeper,
      'new_purchase_request',
      vars: {
        'order_number': m['number'] as String,
        'material': m['material'] as String,
        'quantity': _intString(m['quantity']),
        'unit': m['unit'] as String,
        'employee': _fio(m, ''),
      },
      includeOrderId: false,
    );
  }

  Future<void> _notifyPurchaseRequests(Session s, String orderId) async {
    final r = await s.execute(
      sql('''SELECT id::text AS id
               FROM atelier.purchase_request
              WHERE order_id = @id:uuid AND status = 'created' '''),
      parameters: {'id': orderId},
    );
    for (final row in r) {
      await _notifyPurchaseRequest(s, row[0] as String);
    }
  }

  Future<void> _notifyPriceSet(Session s, String orderId) async {
    final r = await s.execute(
      sql('''SELECT advance_required, requires_measurement
               FROM atelier.customer_order WHERE id = @id:uuid'''),
      parameters: {'id': orderId},
    );
    if (r.isEmpty) return;
    final row = r.first.toColumnMap();
    if (row['advance_required'] == null) return;
    await _notifyClient(
      s,
      orderId,
      'materials_priced',
      vars: {'advance': _moneyText(row['advance_required'])},
    );
  }

  Future<void> _notifyMaterialsReady(Session s, String orderId) async {
    final r = await s.execute(
      sql('''SELECT requires_measurement FROM atelier.customer_order
              WHERE id = @id:uuid'''),
      parameters: {'id': orderId},
    );
    if (r.isEmpty) return;
    if (r.first[0] as bool) {
      await _notifyClient(s, orderId, 'materials_arrived',
          actionType: 'book');
    }
  }

  /// Обработчик REST API v2: notifications.
  Future<Response> notifications(Request req) {
    return _authorized(req, (s, user) async {
      final page = _pageParams(req, defaultLimit: 100);
      final r = await s.execute(
        sql('''
          SELECT id::text AS id, order_id::text AS order_id, title, body,
                 comment, action_type, read_at, created_at
            FROM atelier.notification
           WHERE account_id = @account:uuid
           ORDER BY created_at DESC
           LIMIT @limit:int OFFSET @offset:int
        '''),
        parameters: {
          'account': user.id,
          'limit': page.limit + 1,
          'offset': page.offset,
        },
      );
      final pageRows = _trimPageRows(r, page);
      final items = pageRows.rows.map((e) {
        final m = e.toColumnMap();
        return {
          'id': m['id'],
          'order_id': m['order_id'],
          'title': m['title'],
          'body': m['body'],
          'comment': m['comment'],
          'action_type': m['action_type'],
          'read_at': m['read_at'] == null ? null : _iso(m['read_at']),
          'created_at': _iso(m['created_at']),
        };
      }).toList();
      final unread = await s.execute(
        sql('''SELECT count(*) FROM atelier.notification
                WHERE account_id = @account:uuid AND read_at IS NULL'''),
        parameters: {'account': user.id},
      );
      return jsonResponse({
        'items': items,
        'unread': unread.first[0],
        'limit': page.limit,
        'offset': page.offset,
        'has_more': pageRows.hasMore,
      });
    });
  }

  /// Обработчик REST API v2: readNotification.
  Future<Response> readNotification(Request req, String id) {
    return _authorized(req, (s, user) async {
      final result = await s.execute(
        sql('''UPDATE atelier.notification
                  SET read_at = now()
                WHERE id = @id:uuid AND account_id = @account:uuid'''),
        parameters: {'id': id, 'account': user.id},
      );
      if (result.affectedRows == 0) {
        throw V2Exception(404, 'Уведомление не найдено');
      }
      return jsonResponse({'ok': true});
    });
  }

  /// Обработчик REST API v2: readAllNotifications.
  Future<Response> readAllNotifications(Request req) {
    return _authorized(req, (s, user) async {
      await s.execute(
        sql('''UPDATE atelier.notification
                  SET read_at = now()
                WHERE account_id = @account:uuid AND read_at IS NULL'''),
        parameters: {'account': user.id},
      );
      return jsonResponse({'ok': true});
    });
  }

  /// Обработчик REST API v2: manualNotify.
  Future<Response> manualNotify(Request req, String orderId) {
    return _authorized(req, (s, user) async {
      _requireRoles(user, [_roleReceiver, _roleCutter, _roleAdmin]);
      final body = await _json(req);
      final comment = _trim(body['comment']);
      if (comment.isEmpty) {
        throw V2Exception(422, 'Введите текст уведомления: от 3 до 500 символов.');
      }
      final order = await s.execute(
        sql('''SELECT cutter_id::text AS cutter_id
                 FROM atelier.customer_order WHERE id = @id:uuid'''),
        parameters: {'id': orderId},
      );
      if (order.isEmpty) throw V2Exception(404, 'Заказ не найден');
      final cutterId = order.first.toColumnMap()['cutter_id'] as String?;
      if (user.roles.contains(_roleCutter) &&
          !user.isAdmin &&
          cutterId != null &&
          cutterId != user.employeeId) {
        throw V2Exception(403, 'Заказ закреплён за другим закройщиком');
      }
      await _notifyClient(s, orderId, 'manual_delay',
          vars: {'comment': comment}, comment: comment);
      return jsonResponse(await _loadOrderDetail(s, user, orderId));
    });
  }

  // ------------------------------------------------------------- detail
  Future<Map<String, dynamic>> _loadOrderDetail(
      Session s, V2User user, String orderId) async {
    if (user.roles.contains(_roleStorekeeper) && !user.isAdmin) {
      throw V2Exception(403, 'Кладовщик не видит заказы');
    }

    final base = await s.execute(
      sql('''
        SELECT o.id::text AS id, o.number, o.status::text AS status,
               o.current_action::text AS current_action,
               o.requires_measurement, o.responsible_role_code,
               o.responsible_employee_id::text AS responsible_employee_id,
               o.cutter_id::text AS cutter_id,
               o.materials_total, o.work_estimated, o.advance_required,
               o.final_work_price, o.final_total, o.cancellation_reason,
               o.issued_at, o.created_at, o.updated_at,
               o.created_by::text AS created_by,
               o.client_id::text AS client_id,
               c.last_name AS client_last_name,
               c.first_name AS client_first_name,
               c.patronymic AS client_patronymic,
               c.phone AS client_phone, c.email AS client_email,
               ec.last_name AS cutter_last_name,
               ec.first_name AS cutter_first_name,
               ec.patronymic AS cutter_patronymic,
               er.last_name AS resp_last_name,
               er.first_name AS resp_first_name,
               er.patronymic AS resp_patronymic,
               ecreator.last_name AS creator_last_name,
               ecreator.first_name AS creator_first_name,
               ecreator.patronymic AS creator_patronymic
          FROM atelier.customer_order o
          JOIN atelier.client c ON c.id = o.client_id
          LEFT JOIN atelier.employee ec ON ec.id = o.cutter_id
          LEFT JOIN atelier.employee er ON er.id = o.responsible_employee_id
          LEFT JOIN atelier.employee ecreator ON ecreator.id = o.created_by
         WHERE o.id = @id:uuid
      '''),
      parameters: {'id': orderId},
    );
    if (base.isEmpty) throw V2Exception(404, 'Заказ не найден');
    final o = base.first.toColumnMap();
    if (user.isClient && o['client_id'] != user.clientId) {
      throw V2Exception(404, 'Заказ не найден');
    }

    final isCutter = user.roles.contains(_roleCutter);
    final isSeamstress = user.roles.contains(_roleSeamstress);
    if (!user.isClient &&
        !user.isAdmin &&
        !user.roles.contains(_roleReceiver)) {
      final scopeParts = <String>[];
      if (isCutter) {
        scopeParts.add('''
            (o.cutter_id = @emp:uuid
             OR (o.cutter_id IS NULL AND o.status NOT IN
                 ('created', 'awaiting_payment', 'awaiting_materials', 'cancelled'))
             OR EXISTS (SELECT 1 FROM atelier.order_status_history h
                         WHERE h.order_id = o.id AND h.employee_id = @emp:uuid)
             OR EXISTS (SELECT 1 FROM atelier.appointment a
                         WHERE a.order_id = o.id AND a.cutter_id = @emp:uuid))''');
      }
      if (isSeamstress) {
        scopeParts.add('''
            (o.status IN ('in_progress', 'quality_check')
             OR EXISTS (SELECT 1 FROM atelier.order_status_history h
                         WHERE h.order_id = o.id AND h.employee_id = @emp:uuid))''');
      }
      if (scopeParts.isEmpty) {
        throw V2Exception(403, 'Недостаточно прав для просмотра заказа');
      }
      final scoped = await s.execute(
        sql('''SELECT EXISTS (
                      SELECT 1 FROM atelier.customer_order o
                       WHERE o.id = @id:uuid
                         AND (${scopeParts.join(' OR ')})
                  )'''),
        parameters: {'id': orderId, 'emp': user.employeeId},
      );
      if (scoped.first[0] != true) {
        throw V2Exception(403, 'Нет доступа к заказу');
      }
    }

    final paidRows = await s.execute(
      sql('''SELECT
                 COALESCE(SUM(amount) FILTER (WHERE kind = 'advance'), 0) AS advance_paid,
                 COALESCE(SUM(amount) FILTER (WHERE kind = 'final'), 0) AS final_paid,
                 COALESCE(SUM(amount), 0) AS paid_total
             FROM atelier.payment WHERE order_id = @id:uuid'''),
      parameters: {'id': orderId},
    );
    final paid = paidRows.first.toColumnMap();
    final advancePaid = _num(paid['advance_paid']) ?? 0;
    final finalPaid = _num(paid['final_paid']) ?? 0;
    final paidTotal = _num(paid['paid_total']) ?? 0;
    final finalTotal = _num(o['final_total']);
    final balance = finalTotal == null ? null : finalTotal - paidTotal;

    final clientRes = await s.execute(
      sql('''SELECT id::text AS id, last_name, first_name, patronymic, phone,
                    email, consent_pd, created_at
               FROM atelier.client WHERE id = @id:uuid'''),
      parameters: {'id': o['client_id']},
    );
    final clientRow = clientRes.first.toColumnMap();

    final garment = await s.execute(
      sql('''SELECT id::text AS id, kind::text AS kind, card_id::text AS card_id,
                    name, description
               FROM atelier.order_garment WHERE order_id = @id:uuid'''),
      parameters: {'id': orderId},
    );

    final services = await s.execute(
      sql('''SELECT id::text AS id, card_id::text AS card_id, name,
                    description, quantity, estimated_price, sort_order
               FROM atelier.order_service
              WHERE order_id = @id:uuid
              ORDER BY sort_order, id'''),
      parameters: {'id': orderId},
    );

    final materials = await s.execute(
      sql('''SELECT id::text AS id, material_id::text AS material_id, name,
                    unit, required_qty, unit_price, source::text AS source,
                    reserved_qty, issued_qty
               FROM atelier.order_material
              WHERE order_id = @id:uuid
              ORDER BY name'''),
      parameters: {'id': orderId},
    );

    final measureFields = await s.execute(
      sql('''SELECT id::text AS id, card_id::text AS card_id, card_name,
                    name, unit, hint, field_type::text AS field_type,
                    required, sort_order, value_num, value_text, note,
                    updated_at
               FROM atelier.order_measurement_field
              WHERE order_id = @id:uuid
              ORDER BY card_name, sort_order, name'''),
      parameters: {'id': orderId},
    );
    final measureMeta = await s.execute(
      sql('''SELECT taken_at, note FROM atelier.order_measurement
              WHERE order_id = @id:uuid'''),
      parameters: {'id': orderId},
    );

    final history = await s.execute(
      sql('''
        SELECT h.from_status::text AS from_status, h.to_status::text AS to_status,
               h.action::text AS action, h.role_code, h.comment, h.created_at,
               e.last_name AS emp_last_name, e.first_name AS emp_first_name,
               e.patronymic AS emp_patronymic
          FROM atelier.order_status_history h
          LEFT JOIN atelier.employee e ON e.id = h.employee_id
         WHERE h.order_id = @id:uuid
         ORDER BY h.created_at DESC
      '''),
      parameters: {'id': orderId},
    );

    final appointments = await s.execute(
      sql('''
        SELECT a.id::text AS id, a.kind::text AS kind, a.status::text AS status,
               a.slot_id::text AS slot_id, s.starts_at, s.ends_at,
               a.cutter_id::text AS cutter_id,
               e.last_name AS cut_last_name, e.first_name AS cut_first_name,
               e.patronymic AS cut_patronymic
          FROM atelier.appointment a
          JOIN atelier.appointment_slot s ON s.id = a.slot_id
          LEFT JOIN atelier.employee e ON e.id = a.cutter_id
         WHERE a.order_id = @id:uuid
         ORDER BY s.starts_at DESC
      '''),
      parameters: {'id': orderId},
    );

    final canViewPayments = user.isClient ||
        user.isAdmin ||
        user.roles.contains(_roleReceiver);
    final canViewAppointments = user.isClient ||
        user.isAdmin ||
        user.roles.contains(_roleReceiver) ||
        user.roles.contains(_roleCutter);
    final canViewNotes = user.isAdmin ||
        user.roles.contains(_roleReceiver) ||
        user.roles.contains(_roleCutter) ||
        user.roles.contains(_roleSeamstress);
    final canViewPurchase = user.isClient ||
        user.isAdmin ||
        user.roles.contains(_roleReceiver);
    final canViewIssue = user.isAdmin ||
        user.roles.contains(_roleCutter) ||
        user.roles.contains(_roleSeamstress);

    List<Map<String, dynamic>> payments = [];
    if (canViewPayments) {
      final pr = await s.execute(
        sql('''
          SELECT p.id::text AS id, p.kind::text AS kind, p.amount,
                 p.method::text AS method, p.purpose, p.paid_at,
                 e.last_name AS acc_last_name, e.first_name AS acc_first_name,
                 e.patronymic AS acc_patronymic
            FROM atelier.payment p
            LEFT JOIN atelier.employee e ON e.id = p.accepted_by
           WHERE p.order_id = @id:uuid
           ORDER BY p.paid_at
        '''),
        parameters: {'id': orderId},
      );
      payments = pr.map((e) {
        final m = e.toColumnMap();
        return {
          'id': m['id'],
          'kind': m['kind'],
          'kind_label': _paymentKindLabels[m['kind']] ?? m['kind'],
          'amount': _num(m['amount']),
          'method': m['method'],
          'method_label': _paymentMethodLabels[m['method']] ?? m['method'],
          'purpose': m['purpose'],
          'paid_at': _iso(m['paid_at']),
          if (user.isStaff) 'accepted_by_name': _fio(m, 'acc'),
        };
      }).toList();
    }

    List<Map<String, dynamic>> notes = [];
    if (canViewNotes) {
      final nr = await s.execute(
        sql('''
          SELECT n.id::text AS id, n.type::text AS type, n.text, n.created_at,
                 n.author_role_code, e.last_name AS aut_last_name,
                 e.first_name AS aut_first_name, e.patronymic AS aut_patronymic
            FROM atelier.order_note n
            LEFT JOIN atelier.employee e ON e.id = n.author_id
           WHERE n.order_id = @id:uuid
           ORDER BY n.created_at DESC
        '''),
        parameters: {'id': orderId},
      );
      notes = nr.map((e) {
        final m = e.toColumnMap();
        return {
          'id': m['id'],
          'type': m['type'],
          'type_label': _noteTypeLabels[m['type']] ?? m['type'],
          'text': m['text'],
          'created_at': _iso(m['created_at']),
          'author_role_code': m['author_role_code'],
          'author_role_label':
              _roleLabels[m['author_role_code']] ?? m['author_role_code'],
          'author_name': user.isClient ? null : _fio(m, 'aut'),
        };
      }).toList();
    }

    List<Map<String, dynamic>> purchaseRequests = [];
    if (canViewPurchase) {
      final pr = await s.execute(
        sql('''
          SELECT pr.id::text AS id, pr.quantity, pr.status::text AS status,
                 pr.unit_price, pr.supplier, pr.note, m.name AS material,
                 m.unit AS unit
            FROM atelier.purchase_request pr
            JOIN atelier.order_material om ON om.id = pr.order_material_id
            JOIN atelier.material m ON m.id = om.material_id
           WHERE pr.order_id = @id:uuid
           ORDER BY pr.created_at
        '''),
        parameters: {'id': orderId},
      );
      purchaseRequests = pr.map((e) {
        final m = e.toColumnMap();
        return {
          'id': m['id'],
          'material': m['material'],
          'unit': m['unit'],
          'quantity': _num(m['quantity']),
          'status': m['status'],
          'status_label': _purchaseStatusLabels[m['status']] ?? m['status'],
          'unit_price': _num(m['unit_price']),
          if (!user.isClient) 'supplier': m['supplier'],
          if (!user.isClient) 'note': m['note'],
        };
      }).toList();
    }

    List<Map<String, dynamic>> issueRequests = [];
    if (canViewIssue) {
      final ir = await s.execute(
        sql('''
          SELECT ir.id::text AS id, ir.quantity, ir.status::text AS status,
                 m.name AS material, om.unit AS unit, ir.created_at,
                 ir.issued_at, e.last_name AS emp_last_name,
                 e.first_name AS emp_first_name,
                 e.patronymic AS emp_patronymic
            FROM atelier.issue_request ir
            JOIN atelier.order_material om ON om.id = ir.order_material_id
            JOIN atelier.material m ON m.id = om.material_id
            LEFT JOIN atelier.employee e ON e.id = ir.employee_id
           WHERE ir.order_id = @id:uuid
           ORDER BY ir.created_at DESC
        '''),
        parameters: {'id': orderId},
      );
      issueRequests = ir.map((e) {
        final m = e.toColumnMap();
        return {
          'id': m['id'],
          'material': m['material'],
          'unit': m['unit'],
          'quantity': _num(m['quantity']),
          'status': m['status'],
          'recipient_name': _fio(m, 'emp'),
          'created_at': _iso(m['created_at']),
          'issued_at': m['issued_at'] == null ? null : _iso(m['issued_at']),
        };
      }).toList();
    }

    final historyJson = history.map((e) {
      final m = e.toColumnMap();
      return {
        'from_status': m['from_status'],
        'from_status_label': m['from_status'] == null
            ? null
            : _statusLabels[m['from_status']] ?? m['from_status'],
        'to_status': m['to_status'],
        'to_status_label':
            _statusLabels[m['to_status']] ?? m['to_status'],
        'action': m['action'],
        'action_label': m['action'] == null
            ? null
            : _actionLabels[m['action']] ?? m['action'],
        'role_code': m['role_code'],
        'role_label': _roleLabels[m['role_code']] ?? m['role_code'],
        'employee_name': user.isClient ? null : _fio(m, 'emp'),
        'comment': m['comment'],
        'created_at': _iso(m['created_at']),
      };
    }).toList();

    final appointmentJson = appointments.map((e) {
      final m = e.toColumnMap();
      return {
        'id': m['id'],
        'kind': m['kind'],
        'kind_label': _appointmentKindLabels[m['kind']] ?? m['kind'],
        'status': m['status'],
        'status_label':
            _appointmentStatusLabels[m['status']] ?? m['status'],
        'slot_id': m['slot_id'],
        'starts_at': _iso(m['starts_at']),
        'ends_at': _iso(m['ends_at']),
        'cutter_id': user.isClient ? null : m['cutter_id'],
        'cutter_name': user.isClient ? null : _fio(m, 'cut'),
      };
    }).toList();

    final serviceJson = services.map((e) {
      final m = e.toColumnMap();
      final qty = _num(m['quantity']) ?? 0;
      final price = _num(m['estimated_price']) ?? 0;
      return {
        'id': m['id'],
        'card_id': m['card_id'],
        'name': m['name'],
        'description': m['description'],
        'quantity': qty,
        'estimated_price': price,
        'estimated_total': qty * price,
      };
    }).toList();

    final materialJson = materials.map((e) {
      final m = e.toColumnMap();
      final qty = _num(m['required_qty']) ?? 0;
      final price = _num(m['unit_price']);
      return {
        'id': m['id'],
        'material_id': m['material_id'],
        'name': m['name'],
        'unit': m['unit'],
        'required_qty': qty,
        'unit_price': price,
        'amount': price == null ? null : qty * price,
        'source': m['source'],
        'reserved_qty': _num(m['reserved_qty']),
        'issued_qty': _num(m['issued_qty']),
      };
    }).toList();

    final fieldJson = measureFields.map((e) {
      final m = e.toColumnMap();
      return {
        'id': m['id'],
        'card_id': m['card_id'],
        'card_name': m['card_name'],
        'name': m['name'],
        'unit': m['unit'],
        'hint': m['hint'],
        'field_type': m['field_type'],
        'required': m['required'],
        'sort_order': m['sort_order'],
        'value_num': _num(m['value_num']),
        'value_text': m['value_text'],
        'note': m['note'],
        'updated_at': _iso(m['updated_at']),
      };
    }).toList();

    final status = o['status'] as String;
    final requiresMeasurement = o['requires_measurement'] as bool;
    final isTerminal = status == 'issued' || status == 'cancelled';
    final hasBooked = appointmentJson.any((a) => a['status'] == 'booked');
    final hasBookedMeasurement = appointmentJson.any(
        (a) => a['status'] == 'booked' && a['kind'] == 'measurement');
    final hasBookedFitting = appointmentJson
        .any((a) => a['status'] == 'booked' && a['kind'] == 'fitting');
    final hasCompletedFitting = appointmentJson
        .any((a) => a['status'] == 'completed' && a['kind'] == 'fitting');
    final hasMyBooked = appointmentJson.any(
        (a) => a['status'] == 'booked' && a['cutter_id'] == user.employeeId);
    final hasMyBookedFitting = appointmentJson.any((a) =>
        a['status'] == 'booked' &&
        a['kind'] == 'fitting' &&
        a['cutter_id'] == user.employeeId);
    final cutterCanAct = !isCutter ||
        o['cutter_id'] == null ||
        o['cutter_id'] == user.employeeId;

    final canCancel = !isTerminal &&
        ((user.isClient && o['client_id'] == user.clientId) ||
            user.isAdmin ||
            user.roles.contains(_roleReceiver));
    final canPayAdvance = (user.isAdmin || user.roles.contains(_roleReceiver)) &&
        status == 'awaiting_payment';
    final canPayFinal = (user.isAdmin || user.roles.contains(_roleReceiver)) &&
        status == 'ready' &&
        finalTotal != null &&
        paidTotal < finalTotal;
    final canSetFinalWork = (user.isAdmin ||
            user.roles.contains(_roleReceiver)) &&
        status == 'ready' &&
        finalPaid == 0;
    final canIssue = (user.isAdmin || user.roles.contains(_roleReceiver)) &&
        status == 'ready' &&
        finalTotal != null &&
        paidTotal >= finalTotal;
    final canMeasure = requiresMeasurement &&
        status == 'awaiting_measurement' &&
        (user.isAdmin || (isCutter && cutterCanAct)) &&
        hasBookedMeasurement;
    final canSaveParameters = !requiresMeasurement &&
        !isTerminal &&
        (user.isAdmin ||
            user.roles.contains(_roleReceiver) ||
            user.roles.contains(_roleCutter) ||
            user.roles.contains(_roleSeamstress));
    final canAction = !isTerminal &&
        (user.isAdmin || isCutter || isSeamstress) &&
        cutterCanAct &&
        ['in_progress', 'quality_check', 'awaiting_fitting'].contains(status) &&
        (status != 'awaiting_fitting' || hasCompletedFitting);
    final canCompleteFitting = !isTerminal &&
        status == 'awaiting_fitting' &&
        hasBookedFitting &&
        (user.isAdmin || (isCutter && hasMyBookedFitting));
    final canNoShow = (user.isAdmin || user.roles.contains(_roleReceiver))
        ? hasBooked
        : (isCutter && hasMyBooked);
    final canCancelAppointment = (user.isClient ||
            user.isAdmin ||
            user.roles.contains(_roleReceiver))
        ? hasBooked
        : (isCutter && hasMyBooked);
    final canBookMeasurement = (user.isClient ||
            user.isAdmin ||
            user.roles.contains(_roleReceiver)) &&
        requiresMeasurement &&
        status == 'awaiting_measurement' &&
        !hasBookedMeasurement;
    final canBookFitting = (user.isClient ||
            user.isAdmin ||
            user.roles.contains(_roleReceiver)) &&
        status == 'awaiting_fitting' &&
        !hasBookedFitting;
    final canReschedule = (user.isClient || user.isAdmin) && hasBooked;
    final canAddNote = user.isAdmin ||
        ((user.roles.contains(_roleReceiver) ||
                user.roles.contains(_roleCutter) ||
                user.roles.contains(_roleSeamstress)) &&
            !isTerminal &&
            o['responsible_role_code'] ==
                (user.roles.contains(_roleCutter)
                    ? _roleCutter
                    : user.roles.contains(_roleSeamstress)
                        ? _roleSeamstress
                        : _roleReceiver));
    final canManualNotify = !isTerminal &&
        (user.isAdmin ||
            user.roles.contains(_roleReceiver) ||
            (isCutter && cutterCanAct));

    final auditEvents = await _orderAuditEvents(
      s,
      user,
      orderId,
      canViewPayments: canViewPayments,
      canViewPurchase: canViewPurchase,
      canViewIssue: canViewIssue,
      canViewAppointments: canViewAppointments,
      canViewNotes: canViewNotes,
    );

    return {
      'id': o['id'],
      'number': o['number'],
      'status': status,
      'status_label': _statusLabels[status] ?? status,
      'current_action': o['current_action'],
      'current_action_label':
          _actionLabels[o['current_action']] ?? o['current_action'],
      'requires_measurement': requiresMeasurement,
      'responsible_role_code': o['responsible_role_code'],
      'responsible_role_label':
          _roleLabels[o['responsible_role_code']] ??
              o['responsible_role_code'],
      'responsible_employee_id':
          user.isClient ? null : o['responsible_employee_id'],
      'responsible_employee_name':
          user.isClient ? null : _fio(o, 'resp'),
      'created_by_name': user.isClient ? null : _fio(o, 'creator'),
      'cutter_id': user.isClient ? null : o['cutter_id'],
      'cutter_name': user.isClient ? null : _fio(o, 'cutter'),
      'created_at': _iso(o['created_at']),
      'updated_at': _iso(o['updated_at']),
      'issued_at': o['issued_at'] == null ? null : _iso(o['issued_at']),
      'cancellation_reason': o['cancellation_reason'],
      'client': _clientJson(clientRow, user),
      'garment': garment.isEmpty
          ? null
          : {
              'id': garment.first.toColumnMap()['id'],
              'kind': garment.first.toColumnMap()['kind'],
              'card_id': garment.first.toColumnMap()['card_id'],
              'name': garment.first.toColumnMap()['name'],
              'description': garment.first.toColumnMap()['description'],
            },
      'services': serviceJson,
      'materials': materialJson,
      'measurements': {
        'taken_at': measureMeta.isEmpty
            ? null
            : _iso(measureMeta.first.toColumnMap()['taken_at']),
        'note': measureMeta.isEmpty
            ? null
            : measureMeta.first.toColumnMap()['note'],
        'fields': fieldJson,
      },
      'notes': notes,
      'history': historyJson,
      'audit_events': auditEvents,
      'payments': payments,
      'appointments': canViewAppointments ? appointmentJson : [],
      'purchase_requests': purchaseRequests,
      'issue_requests': issueRequests.isEmpty ? [] : issueRequests,
      'totals': {
        'materials_total': _num(o['materials_total']),
        'work_estimated': _num(o['work_estimated']),
        'advance_required': _num(o['advance_required']),
        'advance_paid': advancePaid,
        'final_work_price': _num(o['final_work_price']),
        'final_total': finalTotal,
        'final_paid': finalPaid,
        'paid_total': paidTotal,
        'balance': balance,
      },
      'permissions': {
        'can_cancel': canCancel,
        'can_pay_advance': canPayAdvance,
        'can_pay_final': canPayFinal,
        'can_set_final_work': canSetFinalWork,
        'can_issue': canIssue,
        'can_measure': canMeasure,
        'can_save_parameters': canSaveParameters,
        'can_action': canAction,
        'can_complete_fitting': canCompleteFitting,
        'can_no_show': canNoShow,
        'can_cancel_appointment': canCancelAppointment,
        'can_book_measurement': canBookMeasurement,
        'can_book_fitting': canBookFitting,
        'can_reschedule': canReschedule,
        'can_add_note': canAddNote,
        'can_manual_notify': canManualNotify,
      },
    };
  }

  Map<String, dynamic>? _clientJson(
      Map<String, dynamic> c, V2User user) {
    final isSelf = user.isClient;
    final isReceiverAdmin =
        user.isAdmin || user.roles.contains(_roleReceiver);
    final isCutter = user.roles.contains(_roleCutter);
    if (!isSelf && !isReceiverAdmin && !isCutter) {
      return null;
    }
    return {
      'id': c['id'],
      'name': _fio(c, ''),
      'last_name': c['last_name'],
      'first_name': c['first_name'],
      'patronymic': c['patronymic'],
      'phone': c['phone'],
      if (isSelf || isReceiverAdmin) 'email': c['email'],
      if (isSelf || isReceiverAdmin) 'consent_pd': c['consent_pd'],
      'created_at': _iso(c['created_at']),
    };
  }
}

Handler buildV2Handler(ApiV2 api) {
  final router = Router()
    ..get('/health', api.health)
    ..get('/api/v2/health', api.health)
    ..get('/api/v2', (Request req) => jsonResponse({'api': 'atelier', 'version': 2}))
    ..post('/api/v2/auth/login', api.login)
    ..get('/api/v2/auth/me', api.me)
    ..post('/api/v2/auth/logout', api.logout)
    ..post('/api/v2/auth/activation/request', api.requestActivation)
    ..post('/api/v2/auth/activation/confirm', api.confirmActivation)
    ..post('/api/v2/auth/password-reset/request', api.requestPasswordReset)
    ..post('/api/v2/auth/password-reset/confirm', api.confirmPasswordReset)
    ..get('/api/v2/catalog', api.catalog)
    ..get('/api/v2/catalog/<id>', api.catalogCard)
    ..get('/api/v2/clients', api.clients)
    ..post('/api/v2/clients', api.createClient)
    ..get('/api/v2/orders', api.listOrders)
    ..post('/api/v2/orders', api.createOrder)
    ..get('/api/v2/orders/<id>', api.orderDetail)
    ..post('/api/v2/orders/<id>/cancel', api.cancelOrder)
    ..post('/api/v2/orders/<id>/actions', api.orderAction)
    ..post('/api/v2/orders/<id>/measurements', api.saveMeasurements)
    ..post('/api/v2/orders/<id>/notes', api.addNote)
    ..post('/api/v2/orders/<id>/payments', api.registerPayment)
    ..patch('/api/v2/orders/<id>/final-work', api.setFinalWork)
    ..post('/api/v2/orders/<id>/issue', api.issueOrder)
    ..post('/api/v2/orders/<id>/notify', api.manualNotify)
    ..get('/api/v2/orders/<id>/work-order', api.workOrder)
    ..get('/api/v2/slots', api.slots)
    ..get('/api/v2/appointments', api.appointments)
    ..post('/api/v2/appointments', api.bookAppointment)
    ..post('/api/v2/appointments/<id>/cancel', api.cancelAppointment)
    ..post('/api/v2/appointments/<id>/no-show', api.noShowAppointment)
    ..post('/api/v2/appointments/<id>/complete', api.completeAppointment)
    ..post('/api/v2/appointments/<id>/reschedule', api.rescheduleAppointment)
    ..post('/api/v2/admin/orders/<id>/force', api.forceOrder)
    ..post('/api/v2/admin/orders/<id>/force-final', api.forceFinal)
    ..get('/api/v2/admin/audit', api.adminAudit)
    ..get('/api/v2/admin/roles', api.roles)
    ..patch('/api/v2/admin/roles/<code>', api.updateRole)
    ..get('/api/v2/admin/employees', api.employees)
    ..post('/api/v2/admin/employees', api.createEmployee)
    ..patch('/api/v2/admin/employees/<id>', api.updateEmployee)
    ..get('/api/v2/admin/cards', api.adminCards)
    ..post('/api/v2/admin/cards', api.createCard)
    ..put('/api/v2/admin/cards/<id>', api.updateCard)
    ..get('/api/v2/admin/notification-templates', api.templates)
    ..patch('/api/v2/admin/notification-templates/<id>', api.updateTemplate)
    ..get('/api/v2/staff', api.staffDirectory)
    ..get('/api/v2/dashboard', api.dashboard)
    ..get('/api/v2/reports/summary', api.reportSummary)
    ..get('/api/v2/reports/orders.csv', api.reportOrdersCsv)
    ..get('/api/v2/admin/schedules', api.schedules)
    ..post('/api/v2/admin/schedules', api.createSchedule)
    ..post('/api/v2/admin/schedules/<id>/generate', api.generateSlots)
    ..get('/api/v2/materials', api.materials)
    ..get('/api/v2/admin/materials', api.adminMaterials)
    ..post('/api/v2/admin/materials', api.createMaterial)
    ..patch('/api/v2/admin/materials/<id>', api.updateMaterial)
    ..get('/api/v2/materials/journal', api.materialJournal)
    ..post('/api/v2/materials/<id>/add', api.stockAdd)
    ..post('/api/v2/materials/<id>/adjust', api.stockAdjust)
    ..get('/api/v2/purchase-requests', api.purchaseRequests)
    ..post('/api/v2/purchase-requests', api.createPurchaseRequest)
    ..post('/api/v2/purchase-requests/new', api.createNewMaterialRequest)
    ..post('/api/v2/purchase-requests/<id>/price', api.setPurchasePrice)
    ..post('/api/v2/purchase-requests/<id>/receive', api.receivePurchase)
    ..post('/api/v2/purchase-requests/<id>/cancel', api.cancelPurchaseRequest)
    ..get('/api/v2/issue-requests', api.issueRequests)
    ..post('/api/v2/issue-requests', api.createIssueRequest)
    ..post('/api/v2/issue-requests/<id>/issue', api.processIssueRequest)
    ..get('/api/v2/notifications', api.notifications)
    ..post('/api/v2/notifications/read-all', api.readAllNotifications)
    ..post('/api/v2/notifications/<id>/read', api.readNotification);

  Middleware errors() => (inner) => (req) async {
        try {
          return await inner(req);
        } catch (e) {
          return api._errorResponse(e);
        }
      };

  Middleware cors() => (inner) => (req) async {
        final origin = req.headers['origin'];
        final allowed =
            origin != null && api.allowedOrigins.contains(origin);
        if (req.method == 'OPTIONS') {
          return Response(204, headers: {
            if (allowed) 'access-control-allow-origin': origin,
            'access-control-allow-methods':
                'GET, POST, PUT, PATCH, DELETE, OPTIONS',
            'access-control-allow-headers':
                'Authorization, Content-Type, Idempotency-Key',
            'access-control-max-age': '600',
            'vary': 'Origin',
            'cache-control': 'no-store',
          });
        }
        final response = await inner(req);
        if (!allowed) {
          return response.change(headers: {
            ...response.headers,
            'cache-control': 'no-store',
          });
        }
        return response.change(headers: {
          ...response.headers,
          'access-control-allow-origin': origin,
          'vary': 'Origin',
          'cache-control': 'no-store',
        });
      };

  return Pipeline()
      .addMiddleware(cors())
      .addMiddleware(errors())
      .addHandler(router.call);
}
