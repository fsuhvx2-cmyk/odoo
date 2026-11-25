import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../models/app_profile.dart';
import '../utils/formatters.dart';
import '../widgets/common/action_speed_dial.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/fade_slide_in.dart';
import '../widgets/common/pressable_card.dart';
import '../widgets/common/status_chip.dart';
import 'event_create_screen.dart';
import 'event_screen.dart';

enum EventWorkbenchTab { employee, warehouse }

enum EventStatusFilter { all, active, confirmed, closed }

class EventListScreen extends StatefulWidget {
  const EventListScreen({
    super.key,
    required this.api,
    required this.profile,
    this.embedded = false,
    this.mine = false,
  });

  final VallheimApi api;
  final AppProfile profile;
  final bool embedded;
  final bool mine;

  @override
  State<EventListScreen> createState() => _EventListScreenState();
}

class _EventListScreenState extends State<EventListScreen> {
  List<Map<String, dynamic>> events = [];
  bool loading = true;
  bool busy = false;
  String? error;
  EventWorkbenchTab tab = EventWorkbenchTab.employee;
  EventStatusFilter statusFilter = EventStatusFilter.all;
  bool filtersOpen = false;
  int? selectedEventId;

  bool get _canSwitchViews => !widget.profile.isStaff;
  bool get _mine => widget.mine || (!_canSwitchViews || tab == EventWorkbenchTab.employee);
  bool get _isWarehouseView => _canSwitchViews && tab == EventWorkbenchTab.warehouse;

  List<String>? get _statuses => switch (statusFilter) {
        EventStatusFilter.all => null,
        EventStatusFilter.active => ['confirmed', 'active'],
        EventStatusFilter.confirmed => ['confirmed'],
        EventStatusFilter.closed => ['closed'],
      };

  @override
  void initState() {
    super.initState();
    if (widget.profile.isWhPersona && !widget.profile.isStaff) {
      tab = EventWorkbenchTab.warehouse;
    }
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final list = await widget.api.eventList(mine: _mine, statuses: _statuses);
      if (mounted) setState(() => events = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _runBusy(Future<void> Function() fn) async {
    setState(() => busy = true);
    try {
      await fn();
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _openEventDetail(Map<String, dynamic> event) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => EventScreen(
          api: widget.api,
          eventId: event['id'] as int,
          profile: widget.profile,
        ),
      ),
    );
    _load();
  }

  Future<void> _createEvent() async {
    await _runBusy(() async {
      final created = await EventCreateScreen.open(context, widget.api);
      if (created != null) _load();
    });
  }

  Future<void> _openSelected() async {
    if (selectedEventId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Выберите мероприятие в списке')),
      );
      return;
    }
    final event = events.cast<Map<String, dynamic>?>().firstWhere(
          (e) => e!['id'] == selectedEventId,
          orElse: () => null,
        );
    if (event == null) return;
    await _openEventDetail(event);
  }

  List<ActionSpeedDialItem> _fabActions() {
    final actions = <ActionSpeedDialItem>[
      ActionSpeedDialItem(
        intervalStart: 0,
        icon: Icons.filter_alt_outlined,
        label: filtersOpen ? 'Скрыть фильтр' : 'Фильтр',
        onPressed: () => setState(() => filtersOpen = !filtersOpen),
      ),
    ];

    if (widget.profile.canManageEventPipeline) {
      actions.add(
        ActionSpeedDialItem(
          intervalStart: 0.08,
          icon: Icons.add_circle_outline,
          label: 'Создать мероприятие',
          emphasized: true,
          onPressed: busy ? null : _createEvent,
        ),
      );
    }

    if (selectedEventId != null) {
      actions.add(
        ActionSpeedDialItem(
          intervalStart: 0.16,
          icon: Icons.open_in_new_rounded,
          label: 'Открыть карточку',
          onPressed: busy ? null : _openSelected,
        ),
      );
    }

    actions.add(
      ActionSpeedDialItem(
        intervalStart: 0.24,
        icon: Icons.refresh_rounded,
        label: 'Обновить',
        onPressed: busy ? null : _load,
      ),
    );

    return actions;
  }

  Widget _tabSwitcher() {
    if (!_canSwitchViews) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: SegmentedButton<EventWorkbenchTab>(
        segments: const [
          ButtonSegment(
            value: EventWorkbenchTab.employee,
            icon: Icon(Icons.person_outline),
            label: Text('Мои'),
          ),
          ButtonSegment(
            value: EventWorkbenchTab.warehouse,
            icon: Icon(Icons.warehouse_outlined),
            label: Text('Все'),
          ),
        ],
        selected: {tab},
        onSelectionChanged: (s) {
          setState(() {
            tab = s.first;
            selectedEventId = null;
          });
          _load();
        },
      ),
    );
  }

  Widget _headerHint() {
    if (!_isWarehouseView && widget.profile.isStaff) {
      return const SizedBox.shrink();
    }
    final text = _isWarehouseView
        ? 'Все мероприятия филиала — действия в карточке выезда'
        : 'Мои мероприятия — откройте карточку для работы';
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Text(
        text,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }

  Widget _filterBar() {
    if (!filtersOpen) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: SegmentedButton<EventStatusFilter>(
        segments: const [
          ButtonSegment(value: EventStatusFilter.all, label: Text('Все')),
          ButtonSegment(value: EventStatusFilter.active, label: Text('В работе')),
          ButtonSegment(value: EventStatusFilter.confirmed, label: Text('Подтверж.')),
          ButtonSegment(value: EventStatusFilter.closed, label: Text('Закрыты')),
        ],
        selected: {statusFilter},
        onSelectionChanged: (s) {
          setState(() => statusFilter = s.first);
          _load();
        },
      ),
    );
  }

  Widget _list() {
    if (loading) {
      return const Expanded(child: ContentLoader(message: 'Загрузка выездов…'));
    }
    if (error != null) {
      return Expanded(child: Center(child: Text(error!)));
    }

    return Expanded(
      child: RefreshIndicator(
        onRefresh: _load,
        child: events.isEmpty
            ? ListView(
                children: const [
                  SizedBox(height: 120),
                  Center(child: Text('Нет мероприятий')),
                ],
              )
            : ListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                itemCount: events.length,
                itemBuilder: (ctx, i) {
                  final e = events[i];
                  final id = e['id'] as int;
                  final status = '${e['status']}';
                  final selected = selectedEventId == id;
                  return FadeSlideIn(
                    index: i,
                    child: PressableCard(
                      onTap: () async {
                        setState(() => selectedEventId = id);
                        await _openEventDetail(e);
                      },
                      onLongPress: () => setState(() => selectedEventId = id),
                      child: Container(
                        decoration: selected
                            ? BoxDecoration(
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: Theme.of(context).colorScheme.primary,
                                  width: 2,
                                ),
                              )
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      eventLabel(e),
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium
                                          ?.copyWith(fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  StatusChip(
                                    label: eventStatusRu(status),
                                    tone: eventStatusTone(status),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                                Text(
                                  [
                                    e['city_name'],
                                    e['venue_name'],
                                    e['recipient_name'],
                                  ].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                                    ),
                              ),
                              const SizedBox(height: 10),
                              Text(
                                money.format((e['cash_total'] as num?)?.toDouble() ?? 0),
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                                      color: Theme.of(context).colorScheme.primary,
                                      fontWeight: FontWeight.w700,
                                    ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
      ),
    );
  }

  Widget _body() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tabSwitcher(),
        _headerHint(),
        _filterBar(),
        _list(),
      ],
    );
  }

  Widget _scaffoldBody() {
    return Stack(
      children: [
        Positioned.fill(child: _body()),
        Positioned(
          right: 16,
          bottom: 16,
          child: ActionSpeedDial(actions: _fabActions(), busy: busy),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) {
      return Scaffold(primary: false, body: _scaffoldBody());
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.profile.eventsMenuTitle),
        actions: [IconButton(onPressed: _load, icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _scaffoldBody(),
    );
  }
}
