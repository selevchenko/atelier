/// Модуль screens/appointments_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';
import 'order_detail_screen.dart';

/// Экран записей: предстоящие, завершённые, отменённые и неявки с ролевыми действиями.
class AppointmentsScreen extends ConsumerStatefulWidget {
  const AppointmentsScreen({super.key});

  @override
  ConsumerState<AppointmentsScreen> createState() =>
      _AppointmentsScreenState();
}

/// Состояние списка записей: фильтр, обновление и действия.
class _AppointmentsScreenState extends ConsumerState<AppointmentsScreen> {
  List<Map<String, dynamic>>? _items;
  String? _error;
  bool _loading = true;
  String _filter = 'upcoming';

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
      final items = await ref.read(apiProvider).getAppointments();
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить записи';
      });
    }
  }

  Future<void> _open(String orderId) async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => OrderDetailScreen(orderId: orderId)));
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: 'Загрузка записей…');
    if (_error != null) return ErrorState(_error!, onRetry: _load);
    final all = _items ?? const <Map<String, dynamic>>[];
    final now = mskNow();
    final items = all.where((a) {
      final starts = asDate(a['starts_at']);
      if (_filter == 'upcoming') {
        return starts != null && starts.isAfter(now.subtract(const Duration(minutes: 1)));
      }
      return true;
    }).toList();
    final user = ref.watch(authProvider).user;
    final p = AppPalette.of(context);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Будущие'),
                selected: _filter == 'upcoming',
                onSelected: (_) => setState(() => _filter = 'upcoming'),
              ),
              ChoiceChip(
                label: const Text('Все'),
                selected: _filter == 'all',
                onSelected: (_) => setState(() => _filter = 'all'),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 50),
              child: EmptyState(
                icon: Icons.event_busy_outlined,
                title: 'Записей нет',
                subtitle: 'Запись на замер и примерку создаётся из карточки заказа',
              ),
            ),
          ...items.map((a) {
            final starts = asDate(a['starts_at']);
            final isClient = user?.isClient == true;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: AppCard(
                onTap: () => _open(a['order_id'].toString()),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${appointmentKindLabels[a['kind']] ?? a['kind']} · ${fmtDateTime(starts)}',
                            style: TextStyle(
                                fontFamily: 'Bitter',
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: p.ink),
                          ),
                        ),
                        StatusChip(
                            status: a['status']?.toString(),
                            label: appointmentStatusLabels[
                                    a['status']?.toString()] ??
                                a['status']?.toString(),
                            small: true),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 10,
                      runSpacing: 2,
                      children: [
                        Text('Заказ ${a['order_number']}',
                            style: TextStyle(
                                fontFamily: 'GolosText',
                                fontSize: 12,
                                color: p.ink)),
                        if (!isClient &&
                            a['client_name'] != null &&
                            a['client_name'].toString().isNotEmpty)
                          Text(a['client_name'].toString(),
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 12,
                                  color: p.muted)),
                        if (a['cutter_name'] != null &&
                            a['cutter_name'].toString().isNotEmpty)
                          Text('Закройщик: ${a['cutter_name']}',
                              style: TextStyle(
                                  fontFamily: 'GolosText',
                                  fontSize: 12,
                                  color: p.muted)),
                      ],
                    ),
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
