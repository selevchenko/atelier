/// Модуль screens/notifications_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';
import 'order_detail_screen.dart';

/// Экран уведомлений клиента и сотрудника, отметка о прочтении.
class NotificationsScreen extends ConsumerStatefulWidget {
  const NotificationsScreen({super.key});

  @override
  ConsumerState<NotificationsScreen> createState() =>
      _NotificationsScreenState();
}

/// Состояние уведомлений: список, прочтение и обновление.
class _NotificationsScreenState extends ConsumerState<NotificationsScreen> {
  ApiResult<Map<String, dynamic>>? _result;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await ref.read(apiProvider).getNotifications();
      if (!mounted) return;
      setState(() {
        _result = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить уведомления';
      });
    }
  }

  Future<void> _open(Map<String, dynamic> n) async {
    final id = n['id']?.toString();
    final readAt = n['read_at'];
    if (id != null && readAt == null) {
      try {
        await ref.read(apiProvider).readNotification(id);
      } catch (_) {}
    }
    if (!mounted) return;
    final orderId = n['order_id']?.toString();
    if (orderId != null && orderId.isNotEmpty) {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => OrderDetailScreen(orderId: orderId),
      ));
      if (mounted) _load();
    } else {
      await _load();
    }
  }

  Future<void> _readAll() async {
    try {
      await ref.read(apiProvider).readAllNotifications();
    } catch (_) {}
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: 'Загрузка уведомлений…');
    if (_error != null) return ErrorState(_error!, onRetry: _load);
    final map = _result!.data;
    final items = (map['items'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final unread = asInt(map['unread']);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          if (_result!.fromCache == true)
            OfflineBanner(updatedAt: _result!.updatedAt, onRetry: _load),
          ValueListenableBuilder<bool>(
            valueListenable: notificationsEnabledNotifier,
            builder: (context, enabled, _) {
              if (enabled) return const SizedBox.shrink();
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  'Показ новых уведомлений отключён в настройках. История сохранена.',
                  style: Theme.of(context)
                      .textTheme
                      .bodySmall
                      ?.copyWith(color: AppPalette.of(context).muted),
                ),
              );
            },
          ),
          ValueListenableBuilder<bool>(
            valueListenable: notificationsEnabledNotifier,
            builder: (context, enabled, _) {
              if (!enabled || unread <= 0 || _result!.fromCache) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: _readAll,
                    child: const Text('Отметить все прочитанными'),
                  ),
                ),
              );
            },
          ),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 50),
              child: EmptyState(
                icon: Icons.notifications_none_rounded,
                title: 'Уведомлений пока нет',
                subtitle: 'Здесь появятся сообщения о заказе, записи и оплате',
              ),
            ),
          ...items.map((n) {
            final unreadItem = n['read_at'] == null;
            final p = AppPalette.of(context);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                onTap: () => _open(n),
                color: unreadItem ? p.blueWash : null,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Icon(
                        unreadItem
                            ? Icons.mark_email_unread_outlined
                            : Icons.mail_outline_rounded,
                        size: 20,
                        color: unreadItem ? p.blue : p.muted,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(n['title']?.toString() ?? '',
                              style: TextStyle(
                                  fontFamily: 'Bitter',
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink)),
                          const SizedBox(height: 4),
                          Text(n['body']?.toString() ?? '',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 13,
                                  color: p.ink,
                                  height: 1.35)),
                          if ((n['comment'] ?? '').toString().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text('Комментарий: ${n['comment']}',
                                style: TextStyle(
                                    fontFamily: 'GolosText',
                                    fontSize: 12,
                                    color: p.muted)),
                          ],
                          const SizedBox(height: 6),
                          Text(fmtDateTimeIso(n['created_at']),
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 11,
                                  color: p.muted)),
                        ],
                      ),
                    ),
                    if (n['order_id'] != null)
                      Icon(Icons.chevron_right_rounded, color: p.muted),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }
}
