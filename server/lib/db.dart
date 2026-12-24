/// Подключение к PostgreSQL и выполнение SQL.
library;
import 'dart:async';
import 'dart:io';

import 'package:postgres/postgres.dart';

/// Обёртка над одним соединением PostgreSQL.
///
/// Все операции сериализуются: прототипу не нужна высокая конкурентность,
/// зато транзакции не перемешиваются на общем соединении.
class Db {
  final Connection _connection;
  Future<void> _tail = Future<void>.value();

  Db(this._connection);

  /// Операция базы данных: open.
  static Future<Db> open({
    required String host,
    required int port,
    required String database,
    required String username,
    required String password,
  }) async {
    final conn = await Connection.open(
      Endpoint(
        host: host,
        port: port,
        database: database,
        username: username,
        password: password,
      ),
      settings: const ConnectionSettings(sslMode: SslMode.disable, timeZone: 'Europe/Moscow'),
    );
    return Db(conn);
  }

  /// Выполняет [action] в транзакции от имени учётной записи [accountId].
  ///
  /// Соединение работает под сервисной ролью atelier_admin; права
  /// пользователя проверяет API. Идентификатор учётной записи передаётся
  /// функциям базы через app.account_id.
  Future<T> tx<T>(String accountId, Future<T> Function(Session s) action) {
    final completer = Completer<T>();
    _tail = _tail.then((_) async {
      try {
        final result = await _connection.runTx((session) async {
          await session.execute('SET LOCAL ROLE atelier_admin');
          await session.execute("SET LOCAL TIME ZONE 'Europe/Moscow'");
          await session.execute("SET LOCAL statement_timeout = '15000ms'");
          await session.execute(
            Sql.named("SELECT set_config('app.account_id', @id:text, true)"),
            parameters: {'id': accountId},
          );
          return action(session);
        });
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Операция базы данных: close.
  Future<void> close() => _connection.close();
}

/// SQL-запрос с именованными параметрами.
Sql sql(String text) => Sql.named(text);

/// Проверка, что объект [value] является списком строк.
String? env(String name, String? fallback) {
  final v = Platform.environment[name];
  return (v == null || v.isEmpty) ? fallback : v;
}
