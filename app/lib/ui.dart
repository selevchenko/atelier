/// Общие виджеты, баннеры, состояния и форматирование.
library;
import 'dart:convert';

import 'package:flutter/material.dart';

import 'models.dart';
import 'theme.dart';

/// Текстовый логотип «Ателье».
class Wordmark extends StatelessWidget {
  final bool compact;
  const Wordmark({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('АТЕЛЬЕ',
            style: TextStyle(
              fontFamily: 'Bitter',
              fontSize: compact ? 17 : 21,
              fontWeight: FontWeight.w800,
              color: p.ink,
              letterSpacing: 1.6,
              height: 1,
            )),
        if (!compact)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('пошив и ремонт одежды',
                style: TextStyle(
                    fontFamily: 'GolosText', fontSize: 10.5, color: p.muted)),
          ),
      ],
    );
  }
}

/// Базовая карточка с отступами, фоном и тенью.
class AppCard extends StatelessWidget {
  final Widget child;
  final EdgeInsets padding;
  final VoidCallback? onTap;
  final Color? color;
  final Color? borderColor;

  const AppCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.onTap,
    this.color,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final content = Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color ?? p.surface,
        border: Border.all(color: borderColor ?? p.line),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// Основная кнопка действия с состоянием загрузки и блокировкой.
class PrimaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;

  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.loading = false,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final child = loading
        ? const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          )
        : Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(label,
                    overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
              ),
            ],
          );
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: FilledButton(
        onPressed: onPressed == null || loading ? null : onPressed,
        child: child,
      ),
    );
  }
}

/// Второстепенная кнопка действия.
class SecondaryButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool loading;

  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 46,
      child: OutlinedButton(
        onPressed: onPressed == null || loading ? null : onPressed,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (loading)
              const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2))
            else if (icon != null) ...[
              Icon(icon, size: 18),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(label,
                  overflow: TextOverflow.ellipsis, textAlign: TextAlign.center),
            ),
          ],
        ),
      ),
    );
  }
}

/// Заголовок раздела формы или экрана.
class SectionTitle extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const SectionTitle(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Text(text,
                style: TextStyle(
                  fontFamily: 'Bitter',
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                )),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

Color statusColor(BuildContext context, String? status) {
  final p = AppPalette.of(context);
  return switch (status) {
    'issued' => p.muted,
    'cancelled' => p.red,
    'ready' => p.green,
    'created' => p.muted,
    'awaiting_payment' => p.amber,
    'awaiting_materials' => p.amber,
    'awaiting_measurement' => p.blue,
    'awaiting_fitting' => p.blue,
    'quality_check' => p.amber,
    'in_progress' => p.blue,
    'completed' => p.green,
    'booked' => p.blue,
    'no_show' => p.red,
    'purchasing' => p.blue,
    'price_set' => p.amber,
    'received' => p.green,
    _ => p.muted,
  };
}

/// Цветной чип статуса заказа, записи или закупки.
class StatusChip extends StatelessWidget {
  final String? status;
  final String? label;
  final bool small;
  const StatusChip({super.key, this.status, this.label, this.small = false});

  @override
  Widget build(BuildContext context) {
    final c = statusColor(context, status);
    final text = label ??
        statusLabels[status] ??
        purchaseStatusLabels[status] ??
        issueStatusLabels[status] ??
        appointmentStatusLabels[status] ??
        status ??
        '';
    return Container(
      padding: EdgeInsets.symmetric(
          horizontal: small ? 6 : 8, vertical: small ? 3 : 5),
      decoration: BoxDecoration(
        border: Border.all(color: c.withValues(alpha: 0.55)),
        borderRadius: BorderRadius.circular(4),
        color: c.withValues(alpha: 0.07),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(right: 5),
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          Text(text,
              style: TextStyle(
                fontFamily: 'GolosText',
                fontSize: small ? 10.5 : 11.5,
                fontWeight: FontWeight.w600,
                color: c,
                height: 1,
              )),
        ],
      ),
    );
  }
}

/// Строка «подпись — значение» для карточек и деталей.
class InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final bool bold;
  const InfoRow(this.label, this.value, {super.key, this.bold = false});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Text(label,
                style: TextStyle(
                    fontFamily: 'GolosText',
                    fontSize: 13,
                    color: bold ? p.ink : p.muted,
                    fontWeight: bold ? FontWeight.w600 : FontWeight.w400)),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(value,
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontFamily: 'GolosText',
                    fontSize: 13,
                    fontWeight: bold ? FontWeight.w600 : FontWeight.w500,
                    color: p.ink)),
          ),
        ],
      ),
    );
  }
}

/// Заглушка пустого списка с пояснением.
class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  const EmptyState({
    super.key,
    this.icon = Icons.inbox_outlined,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 44, color: p.muted),
            const SizedBox(height: 12),
            Text(title,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontFamily: 'Bitter',
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: p.ink)),
            if (subtitle != null) ...[
              const SizedBox(height: 6),
              Text(subtitle!,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                      fontFamily: 'GolosText', fontSize: 14, color: p.muted)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Индикатор загрузки экрана или блока.
class LoadingView extends StatelessWidget {
  final String? label;
  const LoadingView({super.key, this.label});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
                width: 26,
                height: 26,
                child: CircularProgressIndicator(strokeWidth: 2)),
            if (label != null) ...[
              const SizedBox(height: 12),
              Text(label!,
                  style: TextStyle(
                      fontFamily: 'GolosText',
                      fontSize: 13,
                      color: AppPalette.of(context).muted)),
            ],
          ],
        ),
      ),
    );
  }
}

/// Блок ошибки с текстом и кнопкой повтора.
class ErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  const ErrorState(this.message, {super.key, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.error_outline_rounded, size: 38, color: p.muted),
            const SizedBox(height: 10),
            Text(message,
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontFamily: 'GolosText', fontSize: 14, color: p.muted)),
            if (onRetry != null) ...[
              const SizedBox(height: 14),
              SizedBox(
                width: 190,
                child: SecondaryButton(
                  label: 'Повторить',
                  onPressed: onRetry,
                  icon: Icons.refresh_rounded,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Баннер офлайн-режима с временем последнего кэша.
class OfflineBanner extends StatelessWidget {
  final DateTime? updatedAt;
  final VoidCallback? onRetry;
  const OfflineBanner({super.key, this.updatedAt, this.onRetry});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: p.amberWash,
        border: Border.all(color: p.amber.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_outlined, size: 17, color: p.amber),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              updatedAt == null
                  ? 'Нет соединения. Показаны сохранённые данные.'
                  : 'Нет соединения. Данные от ${fmtDateTime(updatedAt)}.',
              style: TextStyle(
                  fontFamily: 'GolosText',
                  fontSize: 11.5,
                  color: p.amber,
                  fontWeight: FontWeight.w500),
            ),
          ),
          if (onRetry != null)
            TextButton(
              onPressed: onRetry,
              style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap),
              child: const Text('Обновить'),
            ),
        ],
      ),
    );
  }
}

/// Карточка набора пар «ключ — значение».
class KeyValueCard extends StatelessWidget {
  final List<InfoRow> rows;
  final Widget? child;
  const KeyValueCard({super.key, this.rows = const [], this.child});

  @override
  Widget build(BuildContext context) {
    return AppCard(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [...rows, if (child != null) child!],
      ),
    );
  }
}

void showMessage(BuildContext context, String text, {bool error = false}) {
  final p = AppPalette.of(context);
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      backgroundColor: error ? p.red : null,
      content: Text(text),
    ));
}

Future<bool> showConfirm(
  BuildContext context, {
  required String title,
  required String message,
  String confirmLabel = 'Подтвердить',
  bool destructive = false,
}) async {
  final p = AppPalette.of(context);
  final result = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Отмена'),
        ),
        FilledButton(
          style: destructive
              ? FilledButton.styleFrom(backgroundColor: p.red)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirmLabel),
        ),
      ],
    ),
  );
  return result == true;
}

Future<String?> promptText(
  BuildContext context, {
  required String title,
  String? hint,
  String? initial,
  int maxLines = 1,
}) async {
  final controller = TextEditingController(text: initial ?? '');
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        autofocus: true,
        maxLines: maxLines,
        decoration: InputDecoration(hintText: hint),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text.trim()),
            child: const Text('Готово')),
      ],
    ),
  );
}

String? formatDateForApi(DateTime? d) {
  if (d == null) return null;
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}


/// Карточка события аудита с diff и раскрытием подробностей.
class AuditEventCard extends StatelessWidget {
  final Map<String, dynamic> event;
  const AuditEventCard({super.key, required this.event});

  @override
  Widget build(BuildContext context) {
    final p = AppPalette.of(context);
    final forced = event['forced'] == true;
    final detail = event['details'];
    final rows = auditDiffRows(detail);
    final actor = event['actor_name']?.toString();
    final role = event['actor_role_code']?.toString();
    final entity = event['entity']?.toString() ?? '';
    final action = event['action']?.toString() ?? '';
    final title =
        '${auditEntityLabels[entity] ?? entity} · ${auditActionLabels[action] ?? action}';
    return AppCard(
      padding: EdgeInsets.zero,
      borderColor: forced ? p.red.withValues(alpha: 0.45) : null,
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 2),
        childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
        title: Row(
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                    fontFamily: 'GolosText',
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: p.ink),
              ),
            ),
            if (forced)
              Text('ПРИНУДИТЕЛЬНО',
                  style: TextStyle(
                      fontFamily: 'GolosText',
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      color: p.red,
                      letterSpacing: 0.4)),
          ],
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text(
            '${fmtDateTimeIso(event['created_at'])} · ${actor ?? 'Система'}'
            '${role == null ? '' : ' (${roleLabels[role] ?? role})'}'
            '${event['order_number'] == null ? '' : ' · заказ ${event['order_number']}'}',
            style: TextStyle(
                fontFamily: 'GolosText',
                fontSize: 11.5,
                color: p.muted),
          ),
        ),
        children: [
          if (event['reason'] != null &&
              event['reason'].toString().isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text('Основание: ${event['reason']}',
                  style: TextStyle(
                      fontFamily: 'GolosText',
                      fontSize: 12,
                      color: p.ink)),
            ),
          if (event['entity_id'] != null) ...[
            Text('Объект: ${event['entity_id']}',
                style: TextStyle(
                    fontFamily: 'GolosText',
                    fontSize: 11,
                    color: p.muted)),
            if (rows.isNotEmpty || detail is Map) const SizedBox(height: 6),
          ],
          if (rows.isEmpty && detail is Map && detail.isNotEmpty)
            Text(jsonEncode(detail),
                style: TextStyle(
                    fontFamily: 'GolosText',
                    fontSize: 11.5,
                    color: p.muted)),
          for (final row in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 132,
                    child: Text(row['field'].toString(),
                        style: TextStyle(
                            fontFamily: 'GolosText',
                            fontSize: 11.5,
                            color: p.muted)),
                  ),
                  Expanded(
                    child: Text(
                      '${auditValueText(row['old'])} → ${auditValueText(row['new'])}',
                      style: TextStyle(
                          fontFamily: 'GolosText',
                          fontSize: 11.5,
                          color: p.ink),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
