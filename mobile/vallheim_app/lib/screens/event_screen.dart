import 'dart:async';

import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../models/app_profile.dart';
import '../process/event_process.dart';
import '../process/process_screen_mixin.dart';
import '../utils/formatters.dart';
import '../widgets/common/action_speed_dial.dart';
import '../widgets/common/status_chip.dart';
import '../widgets/process_pipeline_bar.dart';
import '../widgets/section_card.dart';
import 'cash_screen.dart';
import 'goods/goods_document_screen.dart';
import 'settlement_screen.dart';

/// Карточка мероприятия — кнопки пайплайна как в шапке формы Odoo.
class EventScreen extends StatefulWidget {
  const EventScreen({
    super.key,
    required this.api,
    required this.eventId,
    this.profile,
    this.roles = const {},
  });

  final VallheimApi api;
  final int eventId;
  final AppProfile? profile;
  final Map<String, dynamic> roles;

  @override
  State<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends State<EventScreen>
    with ProcessScreenMixin, WidgetsBindingObserver {
  Map<String, dynamic>? data;
  bool loading = true;
  bool busy = false;
  String? error;
  Timer? _pollTimer;
  String _fingerprint = '';

  late final AppProfile _profile =
      widget.profile ?? AppProfile.fromRoles(widget.roles);

  Map<String, dynamic>? get issue =>
      data?['issue'] == null ? null : Map<String, dynamic>.from(data!['issue'] as Map);

  EventProcess get process => EventProcess.fromEvent(data!, issue);

  bool get _canCash => data?['can_edit_cash'] == true;

  String _fp(Map<String, dynamic> d) {
    final iss = d['issue'];
    final issueMap = iss is Map ? Map<String, dynamic>.from(iss) : null;
    return [
      d['status'],
      d['write_date'],
      d['shipment_posted_at'],
      d['start_blocked_reason'],
      issueMap?['id'],
      issueMap?['state'],
      issueMap?['write_date'],
      issueMap?['issue_match_ok'],
      issueMap?['qty_issue_admin'],
      issueMap?['qty_issue_emp'],
      d['cash_total'],
      d['return_expected'],
      d['settlement_status'],
    ].join('|');
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        loading = true;
        error = null;
      });
    }
    try {
      final d = await widget.api.eventGet(widget.eventId);
      if (!mounted) return;
      final next = _fp(d);
      if (quiet && next == _fingerprint && data != null) return;
      setState(() {
        data = d;
        _fingerprint = next;
        if (!quiet) loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (!quiet) {
        setState(() {
          error = e.message;
          loading = false;
        });
      }
    } catch (_) {
      if (!mounted) return;
      if (!quiet) setState(() => loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
      // Пока сверху открыт отпуск/касса — не дергаем event poll (меньше CPU/сети).
      if (busy || !mounted) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      unawaited(_load(quiet: true));
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      unawaited(_load(quiet: true));
    }
  }

  Future<void> _reloadFrom(Map<String, dynamic> d) async {
    setState(() {
      data = d;
      _fingerprint = _fp(d);
    });
  }

  AppProfile get _issueProfile => _profile.canManageIssueOps
      ? AppProfile.fromRoles({
          'admin': _profile.isDirector,
          'warehouse': true,
          'seller': false,
        })
      : _profile;

  Future<void> _runBusy(Future<void> Function() fn) async {
    setState(() => busy = true);
    try {
      await fn();
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openIssue({
    bool startIfMissing = false,
    String? preferPhase,
  }) async {
    Map<String, dynamic>? iss = issue;
    if (iss == null && startIfMissing && _profile.canManageIssueOps) {
      iss = await runProcessResult(() => widget.api.issueStart(widget.eventId));
      if (iss != null) await _reloadFrom(await widget.api.eventGet(widget.eventId));
    }
    iss = issue;
    if (iss == null || !mounted) {
      if (mounted) {
        final msg = _profile.isStaff
            ? (preferPhase == 'receive'
                ? 'Приёмка ещё не открыта. Сначала склад оформит отпуск и закроет мероприятие.'
                : 'Отпуск ещё не начат. Попросите склад или директора нажать «Начать отпуск».')
            : 'Документ выдачи ещё не создан';
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
      }
      return;
    }
    final issueId = iss['id'];
    final id = issueId is int ? issueId : int.tryParse('$issueId');
    if (id == null || !mounted) return;
    await GoodsDocumentScreen.open(
      context,
      api: widget.api,
      issueId: id,
      profile: _issueProfile,
      preferPhase: preferPhase,
    );
    _load();
  }

  Future<void> _startReturn() async {
    await runProcess(() async {
      final d = await widget.api.eventStartReturn(widget.eventId);
      await _reloadFrom(d);
      await _openIssue();
    });
  }

  Future<void> _openCash() async {
    if (data == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => CashScreen(api: widget.api, event: data!)),
    );
    _load();
  }

  Future<void> _openSettlement() async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettlementScreen(api: widget.api, eventId: widget.eventId),
      ),
    );
    _load();
  }

  bool _showReceiveMetrics(Map<String, dynamic> e, Map<String, dynamic>? iss) {
    final returned = (e['goods_returned_amount'] as num?)?.toDouble() ?? 0;
    if (returned > 0) return true;
    if ('${e['status']}' == 'closed') return true;
    final st = iss == null ? null : '${iss['state']}';
    return st != null &&
        const {
          'return_draft',
          'return_issued',
          'return_matched',
          'returned',
        }.contains(st);
  }

  List<ActionSpeedDialItem> _fabActions(EventProcess p) {
    final actions = <ActionSpeedDialItem>[];
    var step = 0.0;

    void add({
      required IconData icon,
      required String label,
      required bool enabled,
      required Future<void> Function() onRun,
      bool emphasized = false,
      bool done = false,
    }) {
      actions.add(
        ActionSpeedDialItem(
          intervalStart: step,
          icon: icon,
          label: label,
          emphasized: emphasized && !done,
          done: done,
          onPressed: !enabled || busy
              ? null
              : () => _runBusy(() async {
                    await onRun();
                  }),
        ),
      );
      step += 0.08;
    }

    if (_profile.canManageEventPipeline) {
      final confirmDone = p.stepDone('confirm');
      add(
        icon: Icons.check_circle_outline,
        label: confirmDone ? 'Подтверждено ✓' : 'Подтвердить',
        enabled: p.showConfirm,
        emphasized: p.showConfirm,
        done: confirmDone,
        onRun: () async {
          final d = await widget.api.eventConfirm(widget.eventId);
          await _reloadFrom(d);
        },
      );
    }

    if (_profile.canManageIssueOps) {
      final issueDone = p.stepDone('issue');
      add(
        icon: Icons.local_shipping_outlined,
        label: issueDone ? 'Отпуск ✓' : 'Начать отпуск',
        enabled: p.showIssue,
        emphasized: p.showIssue,
        done: issueDone,
        onRun: () => _openIssue(startIfMissing: true),
      );
    }

    if (_profile.canManageEventPipeline) {
      final startDone = p.stepDone('start');
      add(
        icon: Icons.play_arrow_rounded,
        label: startDone ? 'Идёт ✓' : 'Идёт',
        // Кнопка доступна и при блоке — покажем причину с сервера, а не «молча серая».
        enabled: p.showStart || (p.status == 'confirmed' && !busy),
        emphasized: p.showStart,
        done: startDone,
        onRun: () async {
          // Подтянуть свежий блокер (после сверки отпуска).
          final fresh = await widget.api.eventGet(widget.eventId);
          if (!mounted) return;
          await _reloadFrom(fresh);
          final blocked = '${fresh['start_blocked_reason'] ?? ''}'.trim();
          if (blocked.isNotEmpty) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(blocked)));
            return;
          }
          final d = await widget.api.eventStart(widget.eventId);
          await _reloadFrom(d);
        },
      );
      final closeDone = p.stepDone('close');
      add(
        icon: Icons.stop_circle_outlined,
        label: closeDone ? 'Закрыто ✓' : 'Закрыть',
        enabled: p.showClose,
        emphasized: p.showClose,
        done: closeDone,
        onRun: () async {
          final cashTotal = (data?['cash_total'] as num?)?.toDouble() ??
              (((data?['amount_cash'] as num?)?.toDouble() ?? 0) +
                  ((data?['amount_card'] as num?)?.toDouble() ?? 0) +
                  ((data?['amount_transfer'] as num?)?.toDouble() ?? 0));
          if (cashTotal <= 0) {
            final ok = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Касса нулевая'),
                content: const Text(
                  'Касса равна 0. Закрыть мероприятие с нулевой кассой?',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Отмена'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Закрыть'),
                  ),
                ],
              ),
            );
            if (ok != true || !mounted) return;
          }
          final d = await widget.api.eventClose(widget.eventId);
          await _reloadFrom(d);
        },
      );
    }

    if (_profile.canManageIssueOps) {
      final returnDone = p.stepDone('return');
      add(
        icon: Icons.assignment_return_outlined,
        label: returnDone ? 'Приёмка ✓' : 'Приёмка товара',
        enabled: p.showReturn,
        emphasized: p.showReturn,
        done: returnDone,
        onRun: _startReturn,
      );
    }

    if (_profile.canManageEventPipeline) {
      final settlementDone = p.stepDone('settlement');
      add(
        icon: Icons.payments_outlined,
        label: settlementDone ? 'Расчёт ✓' : 'Расчёт с получателем',
        // После фиксации — открыть просмотр; до — провести расчёт.
        enabled: p.showSettlement || settlementDone,
        emphasized: p.showSettlement,
        done: settlementDone,
        onRun: _openSettlement,
      );
    }

    return actions;
  }

  Widget _quickActions(EventProcess p) {
    if (_profile.isStaff) {
      final hasIssue = issue != null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FilledButton.icon(
            onPressed: busy ? null : () => _runBusy(() => _openIssue(preferPhase: 'issue')),
            icon: const Icon(Icons.photo_camera_outlined, size: 18),
            label: Text(hasIssue ? 'Отпуск товара' : 'Отпуск товара (ожидает склад)'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: busy ? null : () => _runBusy(() => _openIssue(preferPhase: 'receive')),
            icon: const Icon(Icons.assignment_return_outlined, size: 18),
            label: const Text('Приёмка'),
          ),
          if (!hasIssue) ...[
            const SizedBox(height: 8),
            Text(
              'Документ выдачи появится после «Начать отпуск» у склада/директора.',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            ),
          ],
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _canCash ? _openCash : null,
            icon: const Icon(Icons.payments_outlined, size: 18),
            label: const Text('Касса'),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton.icon(
          onPressed: _canCash ? _openCash : null,
          icon: const Icon(Icons.payments_outlined, size: 18),
          label: const Text('Касса'),
        ),
        OutlinedButton.icon(
          // Открыть уже созданный документ. Старт отпуска — только FAB «Начать отпуск».
          onPressed: issue != null ? () => _openIssue() : null,
          icon: const Icon(Icons.inventory_2_outlined, size: 18),
          label: const Text('Выдача и приёмка'),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (loading && data == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    if (error != null && data == null) {
      return Scaffold(appBar: AppBar(), body: Center(child: Text(error!)));
    }

    final e = data!;
    final p = process;
    final iss = issue;
    final scheme = Theme.of(context).colorScheme;

    final fabActions = _fabActions(p);

    return Scaffold(
      appBar: AppBar(title: Text(eventLabel(e))),
      body: Stack(
        children: [
          RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              children: [
                Row(
                  children: [
                    StatusChip(
                      label: eventStatusRu('${e['status']}'),
                      tone: eventStatusTone('${e['status']}'),
                    ),
                    if (iss != null) ...[
                      const SizedBox(width: 8),
                      StatusChip(
                        label: issueStateRu('${iss['state']}'),
                        tone: StatusChipTone.neutral,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  [e['venue_name'], e['recipient_name']].where((x) => x != null).join(' · '),
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
                if (e['return_expected'] == true) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Мероприятие закрыто. Ожидается приёмка товара на склад.',
                    style: TextStyle(color: scheme.tertiary),
                  ),
                ],
                const SizedBox(height: 16),
                ProcessPipelineBar(plan: p.plan),
                const SizedBox(height: 16),
                Text('Действия', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                _quickActions(p),
                const SizedBox(height: 16),
                SectionCard(
                  title: 'Отпуск и приёмка',
                  child: iss == null
                      ? Text(
                          _profile.canManageIssueOps
                              ? 'Документ ещё не создан. Старт — кнопкой «Начать отпуск» в меню действий.'
                              : 'Документ ещё не создан',
                          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        )
                      : InkWell(
                          onTap: busy ? null : () => _runBusy(_openIssue),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                '${iss['name']} · ${issueStateRu('${iss['state']}')}',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Отпуск ${gramsInt.format(toGramsInt((iss['qty_issue_admin'] as num?) ?? (iss['qty_issue_emp'] as num?) ?? 0))} г',
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Приёмка ${gramsInt.format(toGramsInt((iss['qty_receive_admin'] as num?) ?? (iss['qty_receive_emp'] as num?) ?? 0))} г',
                              ),
                            ],
                          ),
                        ),
                ),
                SectionCard(
                  title: 'Касса',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Нал ${money.format((e['amount_cash'] as num?)?.toDouble() ?? 0)}'),
                      const SizedBox(height: 6),
                      Text('Карта ${money.format((e['amount_card'] as num?)?.toDouble() ?? 0)}'),
                      const SizedBox(height: 6),
                      Text('Перевод ${money.format((e['amount_transfer'] as num?)?.toDouble() ?? 0)}'),
                      const SizedBox(height: 10),
                      Text(
                        'Итого ${money.format((e['cash_total'] as num?)?.toDouble() ?? 0)}',
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                SectionCard(
                  title: 'Расчёт (отпуск − приёмка − касса)',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Отпуск ${money.format((e['goods_issued_amount'] as num?)?.toDouble() ?? 0)}'),
                      if (_showReceiveMetrics(e, iss)) ...[
                        Text('Приёмка ${money.format((e['goods_returned_amount'] as num?)?.toDouble() ?? 0)}'),
                        Text('ТО ${money.format((e['turnover'] as num?)?.toDouble() ?? 0)}'),
                        Text('Плюс ${money.format((e['markup_plus'] as num?)?.toDouble() ?? 0)}'),
                        Text('Директору ${money.format((e['director_due'] as num?)?.toDouble() ?? 0)}'),
                        Text(
                          'Заработок ${money.format((e['employee_earn'] as num?)?.toDouble() ?? 0)}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ] else
                        Text(
                          'Приёмка и ТО появятся после возврата товара на склад',
                          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (fabActions.isNotEmpty)
            Positioned(
              right: 16,
              bottom: 16,
              child: ActionSpeedDial(
                actions: fabActions,
                busy: busy,
                complete: p.pipelineComplete,
              ),
            ),
        ],
      ),
    );
  }
}
