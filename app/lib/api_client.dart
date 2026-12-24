/// HTTP-клиент REST API v2, кэширование и обработка ошибок.
library;
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:uuid/uuid.dart';

import 'db.dart';
import 'models.dart';

const apiBase = String.fromEnvironment(
  'API_BASE',
  defaultValue: 'http://127.0.0.1:8084',
);

/// HTTP-клиент REST API v2: авторизация, заказы, склад, записи, отчёты, администрирование; кэширование и обработка ошибок.
class ApiClient {
  final AppDatabase db;
  final Dio _dio;
  String? token;
  String? accountId;
  final Map<String, String> _pendingIdempotencyKeys = {};
  /// Клиентский вызов REST API: Function.
  void Function()? onUnauthorized;

  ApiClient(this.db)
      : _dio = Dio(BaseOptions(
          baseUrl: apiBase,
          connectTimeout: const Duration(seconds: 8),
          receiveTimeout: const Duration(seconds: 30),
          sendTimeout: const Duration(seconds: 15),
          headers: {'Accept': 'application/json'},
        )) {
    _dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      if (token != null && options.extra['skipAuth'] != true) {
        options.headers['Authorization'] = 'Bearer $token';
      }
      handler.next(options);
    }));
  }

  // ------------------------------------------------------------- low level
  Future<dynamic> _send(
    Future<Response<dynamic>> Function() call, {
    bool skipAuth = false,
  }) async {
    try {
      final r = await call();
      return r.data;
    } on DioException catch (e) {
      if (e.response == null) throw const OfflineException();
      final status = e.response?.statusCode ?? 500;
      var message = 'Ошибка сервера';
      final data = e.response?.data;
      if (data is Map && data['error'] != null) {
        message = data['error'].toString();
      } else if (data is String && data.isNotEmpty) {
        try {
          final decoded = jsonDecode(data);
          if (decoded is Map && decoded['error'] != null) {
            message = decoded['error'].toString();
          } else {
            message = data;
          }
        } catch (_) {
          message = data;
        }
      }
      if (status == 401 && !skipAuth && token != null) {
        token = null;
        onUnauthorized?.call();
      }
      throw ApiError(status, message);
    }
  }

  Map<String, dynamic> _asMap(dynamic value) {
    if (value is Map<String, dynamic>) return value;
    if (value is Map) return Map<String, dynamic>.from(value);
    if (value is String && value.isNotEmpty) {
      final decoded = jsonDecode(value);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    }
    throw const ApiError(500, 'Некорректный ответ сервера');
  }

  List<Map<String, dynamic>> _items(dynamic value) {
    final map = _asMap(value);
    return (map['items'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
  }

  Options _options({Map<String, dynamic>? extra, String? idempotencyKey}) =>
      Options(
        extra: extra,
        headers: {
          if (idempotencyKey != null) 'Idempotency-Key': idempotencyKey,
        },
      );

  /// Клиентский вызов REST API: getMap.
  Future<Map<String, dynamic>> getMap(
    String path, {
    Map<String, dynamic>? query,
    bool skipAuth = false,
  }) async {
    final data = await _send(
      () => _dio.get(path, queryParameters: query, options: _options(extra: {'skipAuth': skipAuth})),
      skipAuth: skipAuth,
    );
    return _asMap(data);
  }

  Future<Map<String, dynamic>> _getAllMap(
    String path, {
    Map<String, dynamic>? query,
    int pageSize = 200,
  }) async {
    final first = await getMap(path, query: {
      ...?query,
      'limit': pageSize,
      'offset': 0,
    });
    final items = <dynamic>[...(first['items'] as List? ?? const [])];
    var last = first;
    var hasMore = first['has_more'] == true;
    var offset = items.length;
    while (hasMore && items.isNotEmpty) {
      final next = await getMap(path, query: {
        ...?query,
        'limit': pageSize,
        'offset': offset,
      });
      final page = next['items'] as List? ?? const [];
      if (page.isEmpty) break;
      items.addAll(page);
      last = next;
      offset += page.length;
      hasMore = next['has_more'] == true;
    }
    return {
      ...last,
      'items': items,
      'limit': pageSize,
      'offset': 0,
      'has_more': false,
    };
  }

  /// Клиентский вызов REST API: getItems.
  Future<List<Map<String, dynamic>>> getItems(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    return _items(await _getAllMap(path, query: query));
  }

  /// Клиентский вызов REST API: postMap.
  Future<Map<String, dynamic>> postMap(
    String path, {
    Map<String, dynamic>? body,
    String? idempotencyKey,
    bool skipAuth = false,
  }) async {
    final bodyMap = body ?? const <String, dynamic>{};
    final requestKey = '${accountId ?? 'public'}|$path|${jsonEncode(bodyMap)}';
    final effectiveKey = idempotencyKey ??
        _pendingIdempotencyKeys.putIfAbsent(
            requestKey, () => const Uuid().v4());
    final data = await _send(
      () => _dio.post(
        path,
        data: bodyMap,
        options: _options(
          extra: {'skipAuth': skipAuth},
          idempotencyKey: effectiveKey,
        ),
      ),
      skipAuth: skipAuth,
    );
    if (idempotencyKey == null) _pendingIdempotencyKeys.remove(requestKey);
    await db.clearCache();
    return _asMap(data);
  }

  /// Клиентский вызов REST API: patchMap.
  Future<Map<String, dynamic>> patchMap(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final data = await _send(() => _dio.patch(path, data: body ?? {}));
    await db.clearCache();
    return _asMap(data);
  }

  /// Клиентский вызов REST API: putMap.
  Future<Map<String, dynamic>> putMap(
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final data = await _send(() => _dio.put(path, data: body ?? {}));
    await db.clearCache();
    return _asMap(data);
  }

  Future<Uint8List> _bytes(String path) async {
    try {
      final r = await _dio.get<List<int>>(
        path,
        options: Options(responseType: ResponseType.bytes),
      );
      return Uint8List.fromList(r.data ?? <int>[]);
    } on DioException catch (e) {
      if (e.response == null) throw const OfflineException();
      final status = e.response?.statusCode ?? 500;
      if (status == 401 && token != null) {
        token = null;
        onUnauthorized?.call();
      }
      throw ApiError(status, 'Не удалось получить файл');
    }
  }

  // ------------------------------------------------------------- cache
  String get _scope => accountId ?? 'public';

  Future<ApiResult<T>> _cached<T>(
    String key,
    Future<dynamic> Function() fetch,
    T Function(dynamic) parse,
  ) async {
    final cacheKey = '$_scope:$key';
    try {
      final data = await fetch();
      await db.putCache(cacheKey, jsonEncode(data));
      return ApiResult(parse(data), updatedAt: DateTime.now());
    } on OfflineException {
      final cached = await db.getCache(cacheKey);
      if (cached == null) rethrow;
      return ApiResult(parse(jsonDecode(cached.body)),
          fromCache: true, updatedAt: cached.updatedAt);
    }
  }

  // ------------------------------------------------------------- auth
  /// Клиентский вызов REST API: login.
  Future<({String token, AuthUser user})> login(String login, String password) async {
    final data = await postMap(
      '/api/v2/auth/login',
      body: {'login': login, 'password': password},
      skipAuth: true,
    );
    final t = data['token'].toString();
    token = t;
    final user = AuthUser.fromJson(Map<String, dynamic>.from(data['account'] as Map));
    accountId = user.id;
    return (token: t, user: user);
  }

  /// Клиентский вызов REST API: me.
  Future<AuthUser> me() async {
    final data = await getMap('/api/v2/auth/me');
    return AuthUser.fromJson(Map<String, dynamic>.from(data['account'] as Map));
  }

  /// Клиентский вызов REST API: logout.
  Future<void> logout() async {
    try {
      await postMap('/api/v2/auth/logout');
    } catch (_) {}
    token = null;
    accountId = null;
    _pendingIdempotencyKeys.clear();
  }

  /// Клиентский вызов REST API: requestActivation.
  Future<Map<String, dynamic>> requestActivation(String phone) {
    return postMap('/api/v2/auth/activation/request',
        body: {'phone': phone}, skipAuth: true);
  }

  /// Клиентский вызов REST API: confirmActivation.
  Future<({String token, AuthUser user})> confirmActivation(
      String phone, String code, String password) async {
    final data = await postMap('/api/v2/auth/activation/confirm',
        body: {'phone': phone, 'code': code, 'password': password},
        skipAuth: true);
    final t = data['token'].toString();
    token = t;
    final user = AuthUser.fromJson(Map<String, dynamic>.from(data['account'] as Map));
    accountId = user.id;
    return (token: t, user: user);
  }

  /// Клиентский вызов REST API: requestPasswordReset.
  Future<Map<String, dynamic>> requestPasswordReset(String phone) {
    return postMap('/api/v2/auth/password-reset/request',
        body: {'phone': phone}, skipAuth: true);
  }

  /// Клиентский вызов REST API: confirmPasswordReset.
  Future<Map<String, dynamic>> confirmPasswordReset(
      String phone, String code, String password) {
    return postMap('/api/v2/auth/password-reset/confirm',
        body: {'phone': phone, 'code': code, 'password': password},
        skipAuth: true);
  }

  // ------------------------------------------------------------- catalog
  /// Клиентский вызов REST API: getCatalog.
  Future<ApiResult<List<Map<String, dynamic>>>> getCatalog() {
    return _cached('catalog', () => getMap('/api/v2/catalog'), _items);
  }

  /// Клиентский вызов REST API: getCatalogCard.
  Future<ApiResult<Map<String, dynamic>>> getCatalogCard(String id) {
    return _cached(
      'catalog-card:$id',
      () => getMap('/api/v2/catalog/$id'),
      _asMap,
    );
  }

  // ------------------------------------------------------------- clients
  /// Клиентский вызов REST API: getClients.
  Future<List<Map<String, dynamic>>> getClients({String query = ''}) {
    return getItems('/api/v2/clients', query: {'query': query});
  }

  /// Клиентский вызов REST API: createClient.
  Future<Map<String, dynamic>> createClient(Map<String, dynamic> body) {
    return postMap('/api/v2/clients', body: body);
  }

  // ------------------------------------------------------------- staff
  /// Клиентский вызов REST API: getStaff.
  Future<List<Map<String, dynamic>>> getStaff() {
    return getItems('/api/v2/staff');
  }

  // ------------------------------------------------------------- orders
  /// Клиентский вызов REST API: getOrders.
  Future<ApiResult<List<Map<String, dynamic>>>> getOrders({
    String? scope,
    String? status,
  }) {
    final query = <String, dynamic>{
      if (scope != null) 'scope': scope,
      if (status != null) 'status': status,
    };
    final key = 'orders:${scope ?? ''}:${status ?? ''}';
    return _cached(key, () => _getAllMap('/api/v2/orders', query: query), _items);
  }

  /// Клиентский вызов REST API: getOrder.
  Future<ApiResult<Map<String, dynamic>>> getOrder(String id) {
    return _cached(
      'order:$id',
      () => getMap('/api/v2/orders/$id'),
      _asMap,
    );
  }

  /// Клиентский вызов REST API: createOrder.
  Future<Map<String, dynamic>> createOrder(
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) {
    return postMap('/api/v2/orders', body: body, idempotencyKey: idempotencyKey);
  }

  /// Клиентский вызов REST API: cancelOrder.
  Future<Map<String, dynamic>> cancelOrder(String id, String reason) =>
      postMap('/api/v2/orders/$id/cancel', body: {'reason': reason});

  /// Клиентский вызов REST API: orderAction.
  Future<Map<String, dynamic>> orderAction(
          String id, String action, {String? comment}) =>
      postMap('/api/v2/orders/$id/actions',
          body: {'action': action, if (comment != null) 'comment': comment});

  /// Клиентский вызов REST API: saveMeasurements.
  Future<Map<String, dynamic>> saveMeasurements(
    String id,
    Map<String, dynamic> values, {
    String? note,
  }) =>
      postMap('/api/v2/orders/$id/measurements',
          body: {'values': values, 'note': note});

  /// Клиентский вызов REST API: addNote.
  Future<Map<String, dynamic>> addNote(String id, String type, String text) =>
      postMap('/api/v2/orders/$id/notes', body: {'type': type, 'text': text});

  /// Клиентский вызов REST API: registerPayment.
  Future<Map<String, dynamic>> registerPayment(
    String id,
    String kind,
    double amount,
    String method,
    String purpose, {
    String? idempotencyKey,
  }) =>
      postMap('/api/v2/orders/$id/payments', body: {
        'kind': kind,
        'amount': amount,
        'method': method,
        'purpose': purpose,
      }, idempotencyKey: idempotencyKey);

  /// Клиентский вызов REST API: setFinalWork.
  Future<Map<String, dynamic>> setFinalWork(String id, double amount) =>
      patchMap('/api/v2/orders/$id/final-work', body: {'amount': amount});

  /// Клиентский вызов REST API: issueOrder.
  Future<Map<String, dynamic>> issueOrder(String id) =>
      postMap('/api/v2/orders/$id/issue');

  /// Клиентский вызов REST API: manualNotify.
  Future<Map<String, dynamic>> manualNotify(String id, String comment) =>
      postMap('/api/v2/orders/$id/notify', body: {'comment': comment});

  /// Клиентский вызов REST API: downloadWorkOrder.
  Future<Uint8List> downloadWorkOrder(String id) =>
      _bytes('/api/v2/orders/$id/work-order');

  // ------------------------------------------------------------- notifications
  /// Клиентский вызов REST API: getNotifications.
  Future<ApiResult<Map<String, dynamic>>> getNotifications() {
    return _cached(
      'notifications',
      () => _getAllMap('/api/v2/notifications'),
      _asMap,
    );
  }

  /// Клиентский вызов REST API: readNotification.
  Future<void> readNotification(String id) async {
    await postMap('/api/v2/notifications/$id/read');
  }

  /// Клиентский вызов REST API: readAllNotifications.
  Future<void> readAllNotifications() async {
    await postMap('/api/v2/notifications/read-all');
  }

  // ------------------------------------------------------------- appointments
  /// Клиентский вызов REST API: getSlots.
  Future<List<Map<String, dynamic>>> getSlots(String orderId, String kind) {
    return getItems('/api/v2/slots', query: {'order_id': orderId, 'kind': kind});
  }

  /// Клиентский вызов REST API: getAppointments.
  Future<List<Map<String, dynamic>>> getAppointments({
    String? from,
    String? to,
    String? status,
  }) {
    return getItems('/api/v2/appointments', query: {
      if (from != null) 'from': from,
      if (to != null) 'to': to,
      if (status != null) 'status': status,
    });
  }

  /// Клиентский вызов REST API: bookAppointment.
  Future<Map<String, dynamic>> bookAppointment(
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) =>
      postMap('/api/v2/appointments',
          body: body, idempotencyKey: idempotencyKey);

  /// Клиентский вызов REST API: cancelAppointment.
  Future<Map<String, dynamic>> cancelAppointment(
    String id, {
    bool slotUnavailable = false,
    String? reason,
  }) =>
      postMap('/api/v2/appointments/$id/cancel',
          body: {
            'slot_unavailable': slotUnavailable,
            if (reason != null) 'reason': reason,
          });

  /// Клиентский вызов REST API: rescheduleAppointment.
  Future<Map<String, dynamic>> rescheduleAppointment(
    String id,
    String slotId, {
    String? idempotencyKey,
  }) =>
      postMap('/api/v2/appointments/$id/reschedule',
          body: {'slot_id': slotId}, idempotencyKey: idempotencyKey);

  /// Клиентский вызов REST API: noShowAppointment.
  Future<Map<String, dynamic>> noShowAppointment(String id) =>
      postMap('/api/v2/appointments/$id/no-show');

  /// Клиентский вызов REST API: completeAppointment.
  Future<Map<String, dynamic>> completeAppointment(String id) =>
      postMap('/api/v2/appointments/$id/complete');

  // ------------------------------------------------------------- materials
  /// Клиентский вызов REST API: getMaterials.
  Future<List<Map<String, dynamic>>> getMaterials() {
    return getItems('/api/v2/materials');
  }

  /// Клиентский вызов REST API: getMaterialJournal.
  Future<List<Map<String, dynamic>>> getMaterialJournal({String? materialId}) {
    return getItems('/api/v2/materials/journal',
        query: {if (materialId != null) 'material_id': materialId});
  }

  /// Клиентский вызов REST API: stockAdd.
  Future<Map<String, dynamic>> stockAdd(
          String id, double quantity, String basis) =>
      postMap('/api/v2/materials/$id/add',
          body: {'quantity': quantity, 'basis': basis});

  /// Клиентский вызов REST API: stockAdjust.
  Future<Map<String, dynamic>> stockAdjust(
          String id, double delta, String basis,
          {bool force = false, String? reason}) =>
      postMap('/api/v2/materials/$id/adjust', body: {
        'delta': delta,
        'basis': basis,
        if (force) 'force': true,
        if (reason != null) 'reason': reason,
      });

  /// Клиентский вызов REST API: getPurchaseRequests.
  Future<List<Map<String, dynamic>>> getPurchaseRequests({String? status}) {
    return getItems('/api/v2/purchase-requests',
        query: {if (status != null) 'status': status});
  }

  /// Клиентский вызов REST API: createPurchaseRequest.
  Future<Map<String, dynamic>> createPurchaseRequest(
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) =>
      postMap('/api/v2/purchase-requests',
          body: body, idempotencyKey: idempotencyKey);

  /// Клиентский вызов REST API: createNewMaterialRequest.
  Future<Map<String, dynamic>> createNewMaterialRequest(
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) =>
      postMap('/api/v2/purchase-requests/new',
          body: body, idempotencyKey: idempotencyKey);

  /// Клиентский вызов REST API: setPurchasePrice.
  Future<Map<String, dynamic>> setPurchasePrice(
          String id, double price, {String? supplier, String? note}) =>
      postMap('/api/v2/purchase-requests/$id/price', body: {
        'price': price,
        if (supplier != null) 'supplier': supplier,
        if (note != null) 'note': note,
      });

  /// Клиентский вызов REST API: receivePurchase.
  Future<Map<String, dynamic>> receivePurchase(String id) =>
      postMap('/api/v2/purchase-requests/$id/receive');

  /// Клиентский вызов REST API: cancelPurchaseRequest.
  Future<Map<String, dynamic>> cancelPurchaseRequest(String id) =>
      postMap('/api/v2/purchase-requests/$id/cancel');

  /// Клиентский вызов REST API: getIssueRequests.
  Future<List<Map<String, dynamic>>> getIssueRequests({String? status}) {
    return getItems('/api/v2/issue-requests',
        query: {if (status != null) 'status': status});
  }

  /// Клиентский вызов REST API: createIssueRequest.
  Future<Map<String, dynamic>> createIssueRequest(
    Map<String, dynamic> body, {
    String? idempotencyKey,
  }) =>
      postMap('/api/v2/issue-requests',
          body: body, idempotencyKey: idempotencyKey);

  /// Клиентский вызов REST API: processIssueRequest.
  Future<Map<String, dynamic>> processIssueRequest(String id,
          {bool force = false, String? reason}) =>
      postMap('/api/v2/issue-requests/$id/issue', body: {
        if (force) 'force': true,
        if (reason != null) 'reason': reason,
      });

  // ------------------------------------------------------------- dashboard
  /// Клиентский вызов REST API: getMap.
  Future<Map<String, dynamic>> getDashboard() => getMap('/api/v2/dashboard');

  // ------------------------------------------------------------- admin
  /// Клиентский вызов REST API: getEmployees.
  Future<List<Map<String, dynamic>>> getEmployees() =>
      getItems('/api/v2/admin/employees');

  /// Клиентский вызов REST API: createEmployee.
  Future<Map<String, dynamic>> createEmployee(Map<String, dynamic> body) =>
      postMap('/api/v2/admin/employees', body: body);

  /// Клиентский вызов REST API: updateEmployee.
  Future<Map<String, dynamic>> updateEmployee(
          String id, Map<String, dynamic> body) =>
      patchMap('/api/v2/admin/employees/$id', body: body);

  /// Клиентский вызов REST API: getAdminAudit.
  Future<Map<String, dynamic>> getAdminAudit({Map<String, String>? query}) =>
      getMap('/api/v2/admin/audit', query: query);

  /// Клиентский вызов REST API: getRoles.
  Future<List<Map<String, dynamic>>> getRoles() =>
      getItems('/api/v2/admin/roles');

  /// Клиентский вызов REST API: updateRole.
  Future<Map<String, dynamic>> updateRole(String code, String name) =>
      patchMap('/api/v2/admin/roles/$code', body: {'name': name});

  /// Клиентский вызов REST API: getAdminMaterials.
  Future<List<Map<String, dynamic>>> getAdminMaterials() =>
      getItems('/api/v2/admin/materials');

  /// Клиентский вызов REST API: createMaterial.
  Future<Map<String, dynamic>> createMaterial(Map<String, dynamic> body) =>
      postMap('/api/v2/admin/materials', body: body);

  /// Клиентский вызов REST API: updateMaterial.
  Future<Map<String, dynamic>> updateMaterial(
          String id, Map<String, dynamic> body) =>
      patchMap('/api/v2/admin/materials/$id', body: body);

  /// Клиентский вызов REST API: forceOrder.
  Future<Map<String, dynamic>> forceOrder(
          String id, Map<String, dynamic> body) =>
      postMap('/api/v2/admin/orders/$id/force', body: body);

  /// Клиентский вызов REST API: forceFinal.
  Future<Map<String, dynamic>> forceFinal(
          String id, Map<String, dynamic> body) =>
      postMap('/api/v2/admin/orders/$id/force-final', body: body);

  /// Клиентский вызов REST API: getAdminCards.
  Future<List<Map<String, dynamic>>> getAdminCards() =>
      getItems('/api/v2/admin/cards');

  /// Клиентский вызов REST API: createCard.
  Future<Map<String, dynamic>> createCard(Map<String, dynamic> body) =>
      postMap('/api/v2/admin/cards', body: body);

  /// Клиентский вызов REST API: updateCard.
  Future<Map<String, dynamic>> updateCard(
          String id, Map<String, dynamic> body) =>
      putMap('/api/v2/admin/cards/$id', body: body);

  /// Клиентский вызов REST API: getSchedules.
  Future<List<Map<String, dynamic>>> getSchedules() =>
      getItems('/api/v2/admin/schedules');

  /// Клиентский вызов REST API: createSchedule.
  Future<Map<String, dynamic>> createSchedule(Map<String, dynamic> body) =>
      postMap('/api/v2/admin/schedules', body: body);

  /// Клиентский вызов REST API: generateSlots.
  Future<Map<String, dynamic>> generateSlots(
          String id, String from, String to) =>
      postMap('/api/v2/admin/schedules/$id/generate',
          body: {'from': from, 'to': to});

  /// Клиентский вызов REST API: getTemplates.
  Future<List<Map<String, dynamic>>> getTemplates() =>
      getItems('/api/v2/admin/notification-templates');

  /// Клиентский вызов REST API: updateTemplate.
  Future<Map<String, dynamic>> updateTemplate(
          String id, Map<String, dynamic> body) =>
      patchMap('/api/v2/admin/notification-templates/$id', body: body);

  /// Клиентский вызов REST API: getReportSummary.
  Future<Map<String, dynamic>> getReportSummary({String? from, String? to}) =>
      getMap('/api/v2/reports/summary', query: {
        if (from != null) 'from': from,
        if (to != null) 'to': to,
      });

  /// Клиентский вызов REST API: downloadOrdersCsv.
  Future<Uint8List> downloadOrdersCsv({String? from, String? to}) {
    final q = <String>[];
    if (from != null) q.add('from=$from');
    if (to != null) q.add('to=$to');
    return _bytes('/api/v2/reports/orders.csv${q.isEmpty ? '' : '?${q.join('&')}'}');
  }
}
