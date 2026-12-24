/// Riverpod-провайдеры состояния, API, темы, кэша и сессии.
library;
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_client.dart';
import 'db.dart';
import 'models.dart';

const _secureStorage = FlutterSecureStorage();

final databaseProvider = Provider<AppDatabase>((ref) {
  throw UnimplementedError('override in main');
});

final apiProvider = Provider<ApiClient>((ref) {
  return ApiClient(ref.watch(databaseProvider));
});

final authInitProvider = Provider<AuthState>((ref) => const AuthState());
final authProvider = StateProvider<AuthState>((ref) => ref.watch(authInitProvider));

final themeModeNotifier = ValueNotifier<ThemeMode>(ThemeMode.system);
final notificationsEnabledNotifier = ValueNotifier<bool>(true);

Future<void> loadAppSettings() async {
  final prefs = await SharedPreferences.getInstance();
  final mode = prefs.getString('theme_mode') ?? 'system';
  themeModeNotifier.value = switch (mode) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };
  notificationsEnabledNotifier.value =
      prefs.getBool('notifications_enabled') ?? true;
}

Future<void> setThemeMode(ThemeMode mode) async {
  themeModeNotifier.value = mode;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(
    'theme_mode',
    switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => 'system',
    },
  );
}

Future<void> setNotificationsEnabled(bool value) async {
  notificationsEnabledNotifier.value = value;
  final prefs = await SharedPreferences.getInstance();
  await prefs.setBool('notifications_enabled', value);
}

Future<void> persistSession(AuthState state) async {
  final prefs = await SharedPreferences.getInstance();
  if (state.token == null || state.user == null) {
    await _secureStorage.delete(key: 'token');
    await prefs.remove('token');
    await prefs.remove('account');
    return;
  }
  await _secureStorage.write(key: 'token', value: state.token);
  // Токен больше не хранится в открытых SharedPreferences.
  await prefs.remove('token');
  await prefs.setString('account', jsonEncode(state.user!.toJson()));
}

Future<String?> signIn(WidgetRef ref, String login, String password) async {
  final api = ref.read(apiProvider);
  ref.read(authProvider.notifier).state =
      ref.read(authProvider).copyWith(loading: true, clearError: true);
  try {
    final result = await api.login(login, password);
    final state = AuthState(token: result.token, user: result.user);
    await persistSession(state);
    ref.read(authProvider.notifier).state = state;
    return null;
  } on OfflineException {
    const message = 'Нет соединения с сервером';
    ref.read(authProvider.notifier).state = const AuthState(error: message);
    return message;
  } on ApiError catch (e) {
    ref.read(authProvider.notifier).state = AuthState(error: e.message);
    return e.message;
  } catch (_) {
    const message = 'Ошибка входа';
    ref.read(authProvider.notifier).state = const AuthState(error: message);
    return message;
  }
}

Future<String?> activateAndSignIn(
    WidgetRef ref, String phone, String code, String password) async {
  final api = ref.read(apiProvider);
  try {
    final result = await api.confirmActivation(phone, code, password);
    final state = AuthState(token: result.token, user: result.user);
    await persistSession(state);
    ref.read(authProvider.notifier).state = state;
    return null;
  } on OfflineException {
    return 'Нет соединения с сервером';
  } on ApiError catch (e) {
    return e.message;
  } catch (_) {
    return 'Не удалось активировать аккаунт';
  }
}

Future<void> signOut(WidgetRef ref) async {
  final api = ref.read(apiProvider);
  await api.logout();
  await persistSession(const AuthState());
  await ref.read(databaseProvider).clearCache();
  await ref.read(databaseProvider).clearOutbox();
  ref.read(authProvider.notifier).state = const AuthState();
}

Future<AuthState> bootstrapSession(AppDatabase db, ApiClient api) async {
  final prefs = await SharedPreferences.getInstance();
  var token = await _secureStorage.read(key: 'token');
  // Одноразовая миграция со старой версии прототипа, где токен лежал
  // в открытых SharedPreferences.
  final legacyToken = prefs.getString('token');
  if (token == null && legacyToken != null) {
    token = legacyToken;
    await _secureStorage.write(key: 'token', value: legacyToken);
    await prefs.remove('token');
  }
  final accountJson = prefs.getString('account');
  if (token == null || accountJson == null) return const AuthState();
  api.token = token;
  final cachedUser =
      AuthUser.fromJson(Map<String, dynamic>.from(jsonDecode(accountJson) as Map));
  api.accountId = cachedUser.id;
  try {
    final user = await api.me();
    final state = AuthState(token: token, user: user);
    await persistSession(state);
    return state;
  } on OfflineException {
    return AuthState(token: token, user: cachedUser);
  } on ApiError catch (e) {
    api.token = null;
    api.accountId = null;
    if (e.status == 401) {
      await _secureStorage.delete(key: 'token');
      await prefs.remove('token');
      await prefs.remove('account');
    }
    return const AuthState();
  }
}
