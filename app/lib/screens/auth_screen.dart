/// Модуль screens/auth_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';

/// Экран входа по телефону или логину; запускает SMS-активацию и сброс пароля.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

/// Состояние входа: поля, ошибки, отправка и переход к активации.
class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _login = TextEditingController();
  final _password = TextEditingController();
  bool _loading = false;
  bool _obscure = true;
  String? _error;

  @override
  void dispose() {
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final login = _login.text.trim();
    final password = _password.text;
    if (login.isEmpty || password.isEmpty) {
      setState(() => _error = 'Укажите телефон или логин и пароль. Поля не могут быть пустыми.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final error = await signIn(ref, login, password);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Вход')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Wordmark(),
              const SizedBox(height: 28),
              Text('Вход в аккаунт',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                'Клиент входит по номеру телефона, сотрудник — по логину. '
                'Если клиент ещё не активирован, сначала запросите SMS-код.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.muted),
              ),
              const SizedBox(height: 22),
              TextField(
                controller: _login,
                keyboardType: TextInputType.text,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Телефон или логин',
                  hintText: '+7 999 000-00-01',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: _obscure,
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: 'Пароль',
                  suffixIcon: IconButton(
                    icon: Icon(
                        _obscure ? Icons.visibility_off : Icons.visibility),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    style: TextStyle(
                        fontFamily: 'GolosText', fontSize: 13, color: p.red)),
              ],
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'Войти',
                onPressed: _submit,
                loading: _loading,
                icon: Icons.login_rounded,
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  TextButton(
                    onPressed: _loading
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => const ActivationScreen()),
                            ),
                    child: const Text('Активировать аккаунт'),
                  ),
                  TextButton(
                    onPressed: _loading
                        ? null
                        : () => Navigator.of(context).push(
                              MaterialPageRoute(
                                  builder: (_) => const PasswordResetScreen()),
                            ),
                    child: const Text('Забыли пароль?'),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Нет аккаунта? Клиента создаёт приёмщик в ателье. '
                'Самостоятельная регистрация не предусмотрена.',
                textAlign: TextAlign.center,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: p.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Экран активации клиента: телефон, SMS-код, пароль и подтверждение.
class ActivationScreen extends ConsumerStatefulWidget {
  const ActivationScreen({super.key});

  @override
  ConsumerState<ActivationScreen> createState() => _ActivationScreenState();
}

/// Состояние активации: шаги, ошибки, запрос кода и вход.
class _ActivationScreenState extends ConsumerState<ActivationScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _sending = false;
  bool _loading = false;
  String? _error;
  String? _debugCode;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _requestCode() async {
    final phone = phoneNormalize(_phone.text);
    if (phone.isEmpty) {
      setState(() => _error = 'Укажите телефон в формате +7 999 000-00-01.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final data =
          await ref.read(apiProvider).requestActivation(phone);
      if (!mounted) return;
      final code = data['debug_code']?.toString();
      setState(() {
        _sending = false;
        _debugCode = code;
        if (code != null) _code.text = code;
      });
      if (code != null) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Код из SMS'),
            content: Text(
                'Для прототипа код подтверждения показан здесь: $code\n'
                'В рабочем варианте он придёт в SMS.'),
            actions: [
              FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Понятно')),
            ],
          ),
        );
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e.message;
      });
    } on OfflineException {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Нет соединения с сервером';
      });
    }
  }

  Future<void> _activate() async {
    final phone = phoneNormalize(_phone.text);
    final code = _code.text.trim();
    final password = _password.text;
    if (phone.isEmpty || code.isEmpty || password.isEmpty) {
      setState(() => _error = 'Укажите телефон, код из SMS и пароль (не короче 8 символов).');
      return;
    }
    if (password.length < 8) {
      setState(() => _error = 'Пароль слишком короткий: нужно не менее 8 символов.');
      return;
    }
    if (password != _confirm.text) {
      setState(() => _error = 'Пароли не совпадают. Введите одинаковый пароль в обоих полях.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final error = await activateAndSignIn(ref, phone, code, password);
    if (!mounted) return;
    if (error == null) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    } else {
      setState(() {
        _loading = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Активация аккаунта')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Активация клиента',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(
                'Аккаунт уже создан приёмщиком. Подтвердите телефон, '
                'задайте пароль — и заказ станет доступен.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.muted),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                    labelText: 'Телефон', hintText: '+7 999 000-00-03'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Код из SMS'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 150,
                    child: SecondaryButton(
                      label: _debugCode == null ? 'Запросить код' : 'Запросить снова',
                      onPressed: _requestCode,
                      loading: _sending,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Пароль'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _confirm,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Повторите пароль'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    style: TextStyle(
                        fontFamily: 'GolosText', fontSize: 13, color: p.red)),
              ],
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'Активировать и войти',
                onPressed: _activate,
                loading: _loading,
                icon: Icons.verified_user_outlined,
              ),
              const SizedBox(height: 10),
              Text(
                'В прототипе SMS-код показывается на экране. Это учебная '
                'заглушка, а не защищённая доставка.',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Экран сброса пароля клиента по SMS-коду.
class PasswordResetScreen extends ConsumerStatefulWidget {
  const PasswordResetScreen({super.key});

  @override
  ConsumerState<PasswordResetScreen> createState() =>
      _PasswordResetScreenState();
}

/// Состояние сброса пароля: телефон, код, пароль и подтверждение.
class _PasswordResetScreenState extends ConsumerState<PasswordResetScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _sending = false;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _requestCode() async {
    final phone = phoneNormalize(_phone.text);
    if (phone.isEmpty) {
      setState(() => _error = 'Укажите телефон в формате +7 999 000-00-01.');
      return;
    }
    setState(() {
      _sending = true;
      _error = null;
    });
    try {
      final data =
          await ref.read(apiProvider).requestPasswordReset(phone);
      if (!mounted) return;
      final code = data['debug_code']?.toString();
      setState(() {
        _sending = false;
        if (code != null) _code.text = code;
      });
      if (code != null) {
        await showDialog<void>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Код из SMS'),
            content: Text('Для прототипа код: $code'),
            actions: [
              FilledButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Понятно')),
            ],
          ),
        );
      }
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e.message;
      });
    } on OfflineException {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = 'Нет соединения с сервером';
      });
    }
  }

  Future<void> _reset() async {
    final phone = phoneNormalize(_phone.text);
    final code = _code.text.trim();
    final password = _password.text;
    if (phone.isEmpty || code.isEmpty || password.isEmpty) {
      setState(() => _error = 'Заполните телефон, новый пароль и подтверждение пароля.');
      return;
    }
    if (password.length < 8) {
      setState(() => _error = 'Пароль слишком короткий: нужно не менее 8 символов.');
      return;
    }
    if (password != _confirm.text) {
      setState(() => _error = 'Пароли не совпадают. Введите одинаковый пароль в обоих полях.');
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await ref.read(apiProvider).confirmPasswordReset(phone, code, password);
      if (!mounted) return;
      showMessage(context, 'Пароль изменён. Войдите с новым паролем.');
      Navigator.of(context).pop();
    } on ApiError catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } on OfflineException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Нет соединения с сервером';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Сброс пароля')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Восстановление пароля',
                  style: Theme.of(context).textTheme.headlineSmall),
              const SizedBox(height: 6),
              Text(
                'Пароль сбрасывается по телефону и SMS-коду. '
                'После смены пароля все прежние сессии завершаются.',
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: p.muted),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Телефон'),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Код из SMS'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 150,
                    child: SecondaryButton(
                      label: 'Запросить код',
                      onPressed: _requestCode,
                      loading: _sending,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _password,
                obscureText: true,
                decoration: const InputDecoration(labelText: 'Новый пароль'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _confirm,
                obscureText: true,
                decoration:
                    const InputDecoration(labelText: 'Повторите пароль'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(_error!,
                    style: TextStyle(
                        fontFamily: 'GolosText', fontSize: 13, color: p.red)),
              ],
              const SizedBox(height: 18),
              PrimaryButton(
                label: 'Изменить пароль',
                onPressed: _reset,
                loading: _loading,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
