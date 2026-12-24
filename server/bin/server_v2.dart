/// Точка входа сервера REST API v2: загрузка конфигурации, БД и HTTP-сервера.
library;
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart';

import 'package:server/api_v2.dart';
import 'package:server/db.dart';

Middleware _requestLog() => (inner) => (req) async {
      final sw = Stopwatch()..start();
      final response = await inner(req);
      // Не пишем query string: там могут быть поисковые запросы с ПДн.
      print('${DateTime.now().toUtc().toIso8601String()} '
          '${req.method} ${req.url.path} [${response.statusCode}] '
          '${sw.elapsedMilliseconds}ms');
      return response;
    };

Future<void> main(List<String> args) async {
  final secret = env('ATELIER_JWT_SECRET', null);
  if (secret == null || secret.trim().length < 32) {
    stderr.writeln('ATELIER_JWT_SECRET must be set (at least 32 characters)');
    exitCode = 1;
    return;
  }

  final host = env('ATELIER_HOST', '127.0.0.1')!;
  final port = int.parse(env('ATELIER_PORT', env('PORT', '8084'))!);
  final db = await Db.open(
    host: env('ATELIER_DB_HOST', '127.0.0.1')!,
    port: int.parse(env('ATELIER_DB_PORT', '55432')!),
    database: env('ATELIER_DB_NAME', 'atelier_v2')!,
    username: env('ATELIER_DB_USER', 'atelier_app')!,
    password: env('ATELIER_DB_PASSWORD', '')!,
  );

  final smsDebug = env('ATELIER_SMS_DEBUG', '0') != '0';
  final origins = (env('ATELIER_CORS_ORIGINS',
              'http://127.0.0.1:8082,http://localhost:8082')!)
      .split(',')
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();

  final api = ApiV2(
    db,
    secret: secret,
    pdfFont: File(env('ATELIER_PDF_FONT', 'assets/fonts/DejaVuSans.ttf')!),
    smsDebug: smsDebug,
    allowedOrigins: origins,
  );

  final handler = const Pipeline()
      .addMiddleware(_requestLog())
      .addHandler(buildV2Handler(api));
  final server = await serve(handler, host, port, poweredByHeader: null);
  print('Atelier API v2 listening on http://${server.address.host}:${server.port}');
}
