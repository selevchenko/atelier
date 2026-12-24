/// Точка входа Flutter-приложения, тема, провайдеры и выбор стартового экрана.
library;
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'api_client.dart';
import 'db.dart';
import 'models.dart';
import 'providers.dart';
import 'screens/catalog_screen.dart';
import 'shell.dart';
import 'theme.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final db = AppDatabase.defaults();
  final api = ApiClient(db);
  final initial = await bootstrapSession(db, api);
  await loadAppSettings();

  final container = ProviderContainer(overrides: [
    databaseProvider.overrideWithValue(db),
    apiProvider.overrideWithValue(api),
    authInitProvider.overrideWithValue(initial),
  ]);

  api.onUnauthorized = () {
    unawaited(() async {
      api.token = null;
      api.accountId = null;
      await persistSession(const AuthState());
      await db.clearCache();
      container.read(authProvider.notifier).state = const AuthState();
    }());
  };

  runApp(UncontrolledProviderScope(container: container, child: const AtelierApp()));
}

/// Корневой виджет приложения: тема, провайдеры, маршрутизация и выбор стартового экрана.
class AtelierApp extends ConsumerStatefulWidget {
  const AtelierApp({super.key});

  @override
  ConsumerState<AtelierApp> createState() => _AtelierAppState();
}

/// Состояние корневого виджета: восстановление сессии, темы и подписок на авторизацию.
class _AtelierAppState extends ConsumerState<AtelierApp> {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  late final GoRouter _router = GoRouter(
    navigatorKey: _navigatorKey,
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const AuthGate(),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (previous, next) {
      if (previous?.user != null && next.user == null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          _navigatorKey.currentState?.popUntil((route) => route.isFirst);
        });
      }
    });

    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, mode, _) {
        return MaterialApp.router(
          title: 'Ателье',
          debugShowCheckedModeBanner: false,
          routerConfig: _router,
          theme: buildLightTheme(),
          darkTheme: buildDarkTheme(),
          themeMode: mode,
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
        );
      },
    );
  }
}

/// Виджет выбора между публичным каталогом, входом и рабочим пространством роли.
class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final auth = ref.watch(authProvider);
    if (auth.loading) {
      return const Scaffold(body: LoadingView(label: 'Вход…'));
    }
    if (auth.user == null) {
      return const PublicCatalogScreen();
    }
    if (auth.user!.isClient) {
      return const ClientShell();
    }
    return const StaffShell();
  }
}
