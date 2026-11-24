import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../models/app_profile.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/pressable_card.dart';
import 'event_screen.dart';
import 'goods/goods_document_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({
    super.key,
    required this.api,
    required this.profile,
  });

  final VallheimApi api;
  final AppProfile profile;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, dynamic>? stats;
  String? error;
  bool loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final d = await widget.api.dashboard();
      setState(() => stats = d);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  int _n(String key) => (stats?[key] as num?)?.toInt() ?? 0;

  @override
  Widget build(BuildContext context) {
    if (loading && stats == null) {
      return const ContentLoader(message: 'Загрузка…');
    }
    if (error != null && stats == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error!),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('Повторить')),
          ],
        ),
      );
    }

    final scheme = Theme.of(context).colorScheme;
    final isStaff = widget.profile.isStaff;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Text(
            'Здравствуйте, ${widget.profile.user['name']}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          Text(
            widget.profile.company['name']?.toString() ?? '',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
          ),
          const SizedBox(height: 16),
          if (isStaff) ...[
            _StatCard(
              title: 'Мои выезды',
              value: '${_n('my_events')}',
              subtitle: 'активных',
              icon: Icons.event_rounded,
            ),
            _StatCard(
              title: 'Мои документы',
              value: '${_n('my_open_issues')}',
              subtitle: 'открытых',
              icon: Icons.photo_camera_outlined,
            ),
          ] else ...[
            _StatCard(
              title: 'Мероприятия',
              value: '${_n('active_events')}',
              subtitle: 'в работе',
              icon: Icons.event_rounded,
            ),
            _StatCard(
              title: 'Документы',
              value: '${_n('open_issues')}',
              subtitle: 'открытых',
              icon: Icons.inventory_2_outlined,
            ),
            Row(
              children: [
                Expanded(
                  child: _StatCard(
                    title: 'Отпуск',
                    value: '${_n('issue_draft')}',
                    subtitle: 'черновик',
                    icon: Icons.local_shipping_outlined,
                    compact: true,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _StatCard(
                    title: 'Приёмка',
                    value: '${_n('issue_receive')}',
                    subtitle: 'в работе',
                    icon: Icons.assignment_return_outlined,
                    compact: true,
                  ),
                ),
              ],
            ),
            if (widget.profile.showSettlements)
              _StatCard(
                title: 'Расчёты',
                value: '${_n('settlements_draft')}',
                subtitle: 'черновик',
                icon: Icons.payments_outlined,
              ),
          ],
          const SizedBox(height: 8),
          Text('Быстрые действия', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (!isStaff)
            PressableCard(
              onTap: () async {
                final events = await widget.api.eventList();
                if (!context.mounted || events.isEmpty) return;
                final active = events.where((e) => e['status'] != 'closed').toList();
                final pick = active.isNotEmpty ? active.first : events.first;
                await Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => EventScreen(
                      api: widget.api,
                      eventId: pick['id'] as int,
                      profile: widget.profile,
                    ),
                  ),
                );
                _load();
              },
              child: const ListTile(
                leading: Icon(Icons.play_arrow_rounded),
                title: Text('Открыть текущий выезд'),
              ),
            ),
          if (isStaff)
            PressableCard(
              onTap: () async {
                final issues = await widget.api.issueList(mine: true, phase: 'issue');
                if (!context.mounted || issues.isEmpty) return;
                final doc = issues.first;
                await GoodsDocumentScreen.open(
                  context,
                  api: widget.api,
                  issueId: doc['id'] as int,
                  profile: widget.profile,
                );
                _load();
              },
              child: const ListTile(
                leading: Icon(Icons.add_a_photo),
                title: Text('Продолжить отпуск'),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    this.compact = false,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      margin: EdgeInsets.only(bottom: compact ? 10 : 12),
      child: Padding(
        padding: EdgeInsets.all(compact ? 14 : 16),
        child: Row(
          children: [
            Icon(icon, color: scheme.primary, size: compact ? 28 : 32),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.labelLarge),
                  Text(
                    value,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: scheme.primary,
                        ),
                  ),
                  Text(subtitle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
