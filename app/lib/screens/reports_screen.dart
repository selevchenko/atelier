/// Модуль screens/reports_screen.dart.
library;
import 'package:file_saver/file_saver.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';

/// Экран отчётов: период, сводка, диаграммы и CSV-выгрузка.
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

/// Состояние отчётов: период, загрузка, ошибки и выгрузка.
class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  DateTimeRange? _range;
  Map<String, dynamic>? _summary;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final now = mskNow();
    _range = DateTimeRange(
      start: DateTime(now.year, now.month, 1),
      end: now,
    );
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final summary = await ref.read(apiProvider).getReportSummary(
            from: formatDateForApi(_range?.start),
            to: formatDateForApi(_range?.end),
          );
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось сформировать отчёт';
      });
    }
  }

  Future<void> _pickRange() async {
    final now = mskNow();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 1, 12, 31),
      initialDateRange: _range,
    );
    if (picked == null || !mounted) return;
    setState(() => _range = picked);
    _load();
  }

  Future<void> _downloadCsv() async {
    try {
      final bytes = await ref.read(apiProvider).downloadOrdersCsv(
            from: formatDateForApi(_range?.start),
            to: formatDateForApi(_range?.end),
          );
      await FileSaver.instance.saveFile(
        name: 'orders-${formatDateForApi(_range?.start)}-${formatDateForApi(_range?.end)}',
        bytes: bytes,
        fileExtension: 'csv',
        mimeType: MimeType.csv,
      );
    } catch (e) {
      if (mounted) {
        showMessage(context, e is ApiError ? e.message : 'Не удалось скачать CSV',
            error: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: 'Формирование отчёта…');
    if (_error != null) return ErrorState(_error!, onRetry: _load);
    final s = _summary!;
    final p = AppPalette.of(context);
    final orders = (s['orders_by_status'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final payments = (s['payments'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final load = (s['load'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final stock = (s['stock'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 28),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _range == null
                      ? 'Период не выбран'
                      : '${fmtDate(_range!.start)} — ${fmtDate(_range!.end)}',
                  style: TextStyle(
                      fontFamily: 'Bitter',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.ink),
                ),
              ),
              TextButton(
                onPressed: _pickRange,
                child: const Text('Период'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              SecondaryButton(
                label: 'Скачать заказы CSV',
                icon: Icons.download_rounded,
                onPressed: _downloadCsv,
              ),
            ],
          ),
          const SizedBox(height: 14),
          AppCard(
            child: Column(
              children: [
                InfoRow('Долг по заказам', money(s['debt_total']), bold: true),
                for (final x in orders)
                  InfoRow(statusLabels[x['status']] ?? x['status'].toString(),
                      '${x['count']}'),
              ],
            ),
          ),
          if (payments.isNotEmpty) ...[
            const SizedBox(height: 14),
            const SectionTitle('Поступления'),
            ...payments.map((x) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: AppCard(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '${paymentKindLabels[x['kind']] ?? x['kind']} · '
                            '${paymentMethodLabels[x['method']] ?? x['method']}',
                            style: TextStyle(
                                fontFamily: 'GolosText',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.ink),
                          ),
                        ),
                        Text(money(x['total']),
                            style: TextStyle(
                                fontFamily: 'GolosText',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.ink)),
                      ],
                    ),
                  ),
                )),
          ],
          if (load.isNotEmpty) ...[
            const SizedBox(height: 14),
            const SectionTitle('Загрузка закройщиков'),
            AppCard(
              child: Column(
                children: load
                    .map((x) => InfoRow(
                        x['employee_name']?.toString() ?? '',
                        '${x['orders']}'))
                    .toList(),
              ),
            ),
          ],
          if (stock.isNotEmpty) ...[
            const SizedBox(height: 14),
            const SectionTitle('Остатки материалов'),
            AppCard(
              child: Column(
                children: stock
                    .map((x) => InfoRow(
                        x['name']?.toString() ?? '',
                        '${quantityText(x['available_qty'])} / ${quantityText(x['stock_qty'])} ${x['unit']}'))
                    .toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
