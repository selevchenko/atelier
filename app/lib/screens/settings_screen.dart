/// Модуль screens/settings_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';

/// Экран профиля: данные пользователя, роли и выход.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    if (user == null) return const Scaffold(body: SizedBox.shrink());
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Профиль')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Wordmark(compact: true),
                const SizedBox(height: 16),
                Text(user.name,
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: user.roles
                      .map((r) => Chip(
                            label: Text(roleLabels[r] ?? r),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                          ))
                      .toList(),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          AppCard(
            child: Column(
              children: [
                InfoRow('Логин', user.login),
                if (user.phone != null)
                  InfoRow('Телефон', user.phone!),
                if (user.email != null) InfoRow('Email', user.email!),
                InfoRow('ID аккаунта', user.id),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Клиент видит только свои заказы, записи и уведомления. '
            'Данные других клиентов и имена сотрудников ему недоступны.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
          ),
        ],
      ),
    );
  }
}

/// Экран настроек: тема, уведомления, офлайн-кэш и служебная информация.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Настройки')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          const SectionTitle('Оформление'),
          ValueListenableBuilder<ThemeMode>(
            valueListenable: themeModeNotifier,
            builder: (context, mode, _) => AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                children: [
                  RadioListTile<ThemeMode>(
                    value: ThemeMode.system,
                    groupValue: mode,
                    title: const Text('Как в системе'),
                    onChanged: (v) => setThemeMode(v ?? ThemeMode.system),
                  ),
                  RadioListTile<ThemeMode>(
                    value: ThemeMode.light,
                    groupValue: mode,
                    title: const Text('Светлая тема'),
                    onChanged: (v) => setThemeMode(v ?? ThemeMode.light),
                  ),
                  RadioListTile<ThemeMode>(
                    value: ThemeMode.dark,
                    groupValue: mode,
                    title: const Text('Тёмная тема'),
                    onChanged: (v) => setThemeMode(v ?? ThemeMode.dark),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const SectionTitle('Уведомления'),
          ValueListenableBuilder<bool>(
            valueListenable: notificationsEnabledNotifier,
            builder: (context, enabled, _) => AppCard(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: SwitchListTile(
                title: const Text('Показывать уведомления в приложении'),
                subtitle: const Text(
                    'Выключает счётчик и всплывающие сообщения. История остаётся.'),
                value: enabled,
                onChanged: setNotificationsEnabled,
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Push-уведомления и SMS в прототипе не подключены. '
            'Уведомления доступны внутри приложения.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted),
          ),
          const SizedBox(height: 24),
          SecondaryButton(
            label: 'Помощь и контакты',
            icon: Icons.help_outline_rounded,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const InfoScreen(
                title: 'Помощь и контакты',
                body: 'Ателье «Ателье»\nТелефон: +7 (999) 000-00-00\n'
                    'Адрес: г. Таганрог, ул. Примерная, 1\n\n'
                    'Заказ оформляет приёмщик в ателье. '
                    'Клиент входит по телефону после активации.',
              ),
            )),
          ),
          const SizedBox(height: 8),
          SecondaryButton(
            label: 'О приложении',
            icon: Icons.info_outline_rounded,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const InfoScreen(
                title: 'О приложении',
                body: 'Приложение «Ателье».\nВерсия 2.0.\n\n'
                    'Учебный прототип автоматизации ателье по пошиву и '
                    'ремонту одежды. Клиент не создаёт заказы самостоятельно; '
                    'запись и заказ оформляются через приёмщика.',
              ),
            )),
          ),
          const SizedBox(height: 8),
          SecondaryButton(
            label: 'Политика конфиденциальности',
            icon: Icons.privacy_tip_outlined,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(
              builder: (_) => const InfoScreen(
                title: 'Политика конфиденциальности',
                body: 'Персональные данные обрабатываются в соответствии с '
                    'Федеральным законом № 152-ФЗ. Приложение собирает имя, '
                    'телефон и сведения о заказе. Полные контактные данные '
                    'клиента недоступны кладовщику. Клиент видит только свои '
                    'заказы и записи; имена сотрудников ему не показываются.',
              ),
            )),
          ),
          const SizedBox(height: 16),
          Text('Версия 2.0 (прототип)',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(color: p.muted)),
        ],
      ),
    );
  }
}

/// Справочный экран: версия, подсказки и сведения о приложении.
class InfoScreen extends StatelessWidget {
  final String title;
  final String body;
  const InfoScreen({super.key, required this.title, required this.body});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
        children: [
          const Wordmark(),
          const SizedBox(height: 22),
          Text(title, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 12),
          Text(body, style: Theme.of(context).textTheme.bodyLarge),
        ],
      ),
    );
  }
}
