/// Локальный кэш drift и служебные таблицы.
library;
import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

part 'db.g.dart';

/// Таблица drift для локального кэша ответов API (ключ, JSON, время обновления).
class CacheEntries extends Table {
  TextColumn get cacheKey => text()();
  TextColumn get body => text()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column> get primaryKey => {cacheKey};
}

/// Таблица drift для очереди исходящих операций; в версии 2.0 используется как зарезервированная.
class OutboxEntries extends Table {
  TextColumn get id => text()();
  TextColumn get accountId => text()();
  TextColumn get operation => text()();
  TextColumn get payload => text()();
  TextColumn get idempotencyKey => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

/// Локальная база drift: кэш чтения и служебные таблицы; запись изменений в API не ставит.
@DriftDatabase(tables: [CacheEntries, OutboxEntries])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  factory AppDatabase.defaults() => AppDatabase(
        driftDatabase(
          name: 'atelier_cache',
          web: DriftWebOptions(
            sqlite3Wasm: Uri.parse('sqlite3.wasm'),
            driftWorker: Uri.parse('drift_worker.js'),
          ),
        ),
      );

  @override
  int get schemaVersion => 1;

  Future<void> putCache(String key, String body) async {
    await into(cacheEntries).insertOnConflictUpdate(
      CacheEntriesCompanion.insert(
        cacheKey: key,
        body: body,
        updatedAt: DateTime.now(),
      ),
    );
  }

  Future<CacheEntry?> getCache(String key) {
    return (select(cacheEntries)..where((t) => t.cacheKey.equals(key))).getSingleOrNull();
  }

  Future<void> removeCache(String key) async {
    await (delete(cacheEntries)..where((t) => t.cacheKey.equals(key))).go();
  }

  Future<void> clearCache() async {
    await delete(cacheEntries).go();
  }

  Future<void> enqueue({
    required String id,
    required String accountId,
    required String operation,
    required String payload,
    String? idempotencyKey,
  }) async {
    await into(outboxEntries).insertOnConflictUpdate(
      OutboxEntriesCompanion.insert(
        id: id,
        accountId: accountId,
        operation: operation,
        payload: payload,
        idempotencyKey: Value(idempotencyKey),
        createdAt: DateTime.now(),
      ),
    );
  }

  Future<List<OutboxEntry>> pendingOutbox(String accountId) {
    return (select(outboxEntries)
          ..where((t) => t.accountId.equals(accountId))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
  }

  Future<void> removeOutbox(String id) async {
    await (delete(outboxEntries)..where((t) => t.id.equals(id))).go();
  }

  Future<void> clearOutbox() async {
    await delete(outboxEntries).go();
  }
}
