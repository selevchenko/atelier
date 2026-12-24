/// Модуль screens/catalog_screen.dart.
library;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../providers.dart';
import '../theme.dart';
import '../ui.dart';
import 'auth_screen.dart';

/// Публичный каталог изделий и услуг без входа; точка входа клиента.
class PublicCatalogScreen extends StatelessWidget {
  const PublicCatalogScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Wordmark(compact: true),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const LoginScreen()),
            ),
            child: const Text('Войти'),
          ),
          const SizedBox(width: 6),
        ],
      ),
      body: const CatalogScreen(publicMode: true),
    );
  }
}

/// Рабочий каталог: поиск, фильтры и переход к карточкам.
class CatalogScreen extends ConsumerStatefulWidget {
  final bool publicMode;
  const CatalogScreen({super.key, this.publicMode = false});

  @override
  ConsumerState<CatalogScreen> createState() => _CatalogScreenState();
}

/// Состояние каталога: поиск, список и обработка ошибок.
class _CatalogScreenState extends ConsumerState<CatalogScreen> {
  ApiResult<List<Map<String, dynamic>>>? _result;
  String? _error;
  bool _loading = true;
  String _query = '';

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
      final r = await ref.read(apiProvider).getCatalog();
      if (!mounted) return;
      setState(() {
        _result = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить каталог';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const LoadingView(label: 'Загрузка каталога…');
    if (_error != null) return ErrorState(_error!, onRetry: _load);
    final raw = _result?.data ?? const <Map<String, dynamic>>[];
    final q = _query.trim().toLowerCase();
    final items = raw.where((e) {
      if (q.isEmpty) return true;
      final hay = '${e['name']} ${e['category']} ${e['description']}'
          .toLowerCase();
      return hay.contains(q);
    }).toList();
    final garments = items.where((e) => e['kind'] == 'garment').toList();
    final services = items.where((e) => e['kind'] == 'service').toList();
    final p = AppPalette.of(context);

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 26),
        children: [
          if (_result?.fromCache == true)
            OfflineBanner(updatedAt: _result?.updatedAt, onRetry: _load),
          if (widget.publicMode) ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: p.blueWash,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.blue.withValues(alpha: 0.2)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.storefront_outlined, color: p.blue, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Заказ оформляет приёмщик в ателье. Здесь можно '
                      'посмотреть изделия, услуги, цены и нормы материалов. '
                      'Клиент входит по телефону после активации.',
                      style: TextStyle(
                          fontFamily: 'GolosText',
                          fontSize: 12.5,
                          color: p.ink,
                          height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
          ],
          TextField(
            onChanged: (v) => setState(() => _query = v),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search_rounded),
              hintText: 'Поиск по изделиям и услугам',
            ),
          ),
          if (garments.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionTitle('Изделия'),
            ...garments.map((e) => _card(context, e)),
          ],
          if (services.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionTitle('Услуги'),
            ...services.map((e) => _card(context, e)),
          ],
          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Ничего не найдено',
                subtitle: 'Измените запрос или сбросьте поиск',
              ),
            ),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, Map<String, dynamic> e) {
    final p = AppPalette.of(context);
    final requires = e['requires_measurement'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AppCard(
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(
              builder: (_) => CatalogCardScreen(cardId: e['id'].toString())),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(e['name']?.toString() ?? '',
                      style: TextStyle(
                          fontFamily: 'Bitter',
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.ink)),
                ),
                Icon(Icons.chevron_right_rounded, color: p.muted),
              ],
            ),
            if ((e['category'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(e['category'].toString(),
                  style: TextStyle(
                      fontFamily: 'GolosText', fontSize: 12, color: p.muted)),
            ],
            if ((e['description'] ?? '').toString().isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(e['description'].toString(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'GolosText',
                      fontSize: 12.5,
                      color: p.muted,
                      height: 1.35)),
            ],
            const SizedBox(height: 10),
            Row(
              children: [
                Text('от ${money(e['approx_work_price'])}',
                    style: TextStyle(
                        fontFamily: 'GolosText',
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: p.ink)),
                const Spacer(),
                StatusChip(
                  status: requires ? 'awaiting_measurement' : 'ready',
                  label: requires ? 'Нужен замер' : 'Без замера',
                  small: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Карточка изделия или услуги: описание, цена, срок, поля замера и нормы.
class CatalogCardScreen extends ConsumerStatefulWidget {
  final String cardId;
  const CatalogCardScreen({super.key, required this.cardId});

  @override
  ConsumerState<CatalogCardScreen> createState() => _CatalogCardScreenState();
}

/// Состояние карточки каталога: загрузка и отображение.
class _CatalogCardScreenState extends ConsumerState<CatalogCardScreen> {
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
      final r = await ref.read(apiProvider).getCatalogCard(widget.cardId);
      if (!mounted) return;
      setState(() {
        _result = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e is ApiError ? e.message : 'Не удалось загрузить карточку';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: LoadingView());
    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Карточка')),
        body: ErrorState(_error!, onRetry: _load),
      );
    }
    final m = _result!.data;
    final fields = (m['fields'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final norms = (m['norms'] as List? ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    final p = AppPalette.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(m['name']?.toString() ?? 'Карточка')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
        children: [
          if (_result!.fromCache == true)
            OfflineBanner(updatedAt: _result!.updatedAt, onRetry: _load),
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(m['name']?.toString() ?? '',
                    style: Theme.of(context).textTheme.headlineSmall),
                const SizedBox(height: 4),
                Text(
                  [
                    if ((m['category'] ?? '').toString().isNotEmpty)
                      m['category'].toString(),
                    m['kind'] == 'garment' ? 'изделие' : 'услуга',
                  ].join(' · '),
                  style: TextStyle(
                      fontFamily: 'GolosText', fontSize: 12, color: p.muted),
                ),
                if ((m['description'] ?? '').toString().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(m['description'].toString(),
                      style: Theme.of(context).textTheme.bodyMedium),
                ],
                const SizedBox(height: 12),
                InfoRow('Примерная работа',
                    money(m['approx_work_price'])),
                InfoRow('Срок', '${m['duration_days']} дн.'),
                InfoRow(
                    'Замер',
                    m['requires_measurement'] == true
                        ? 'требуется'
                        : 'не требуется'),
              ],
            ),
          ),
          if (fields.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionTitle('Поля замера'),
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
              child: Column(
                children: fields
                    .map((f) => InfoRow(
                          '${f['name']}${f['required'] == true ? ' *' : ''}',
                          '${f['unit'] ?? '—'}'
                          '${(f['hint'] ?? '').toString().isNotEmpty ? ' · ${f['hint']}' : ''}',
                        ))
                    .toList(),
              ),
            ),
          ],
          if (norms.isNotEmpty) ...[
            const SizedBox(height: 16),
            const SectionTitle('Нормы материалов'),
            AppCard(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
              child: Column(
                children: norms
                    .map((n) => InfoRow(
                          n['name'].toString(),
                          '${quantityText(n['quantity'])} ${n['unit']}',
                        ))
                    .toList(),
              ),
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'Заказ оформляет приёмщик в ателье после активации клиента.',
            textAlign: TextAlign.center,
            style: Theme.of(context)
                .textTheme
                .bodySmall
                ?.copyWith(color: p.muted),
          ),
        ],
      ),
    );
  }
}
