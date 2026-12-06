import 'dart:async';

import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../utils/formatters.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/fade_slide_in.dart';
import '../widgets/common/pressable_card.dart';

class OrganizerListScreen extends StatefulWidget {
  const OrganizerListScreen({
    super.key,
    required this.api,
    this.embedded = false,
  });

  final VallheimApi api;
  final bool embedded;

  @override
  State<OrganizerListScreen> createState() => _OrganizerListScreenState();
}

class _OrganizerListScreenState extends State<OrganizerListScreen> {
  final _search = TextEditingController();
  Timer? _debounce;
  List<Map<String, dynamic>> items = [];
  bool loading = true;
  String? error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({String? search}) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final list = await widget.api.organizerList(search: search);
      setState(() => items = list);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () {
      final q = value.trim();
      _load(search: q.isEmpty ? null : q);
    });
  }

  Future<void> _create() async {
    final created = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _OrganizerCreateSheet(api: widget.api),
    );
    if (created == true) {
      await _load(search: _search.text.trim().isEmpty ? null : _search.text.trim());
    }
  }

  Future<void> _openDetail(int id) async {
    try {
      final detail = await widget.api.organizerGet(id);
      if (!mounted) return;
      final events = (detail['events'] as List?)?.cast<Map>() ?? const [];
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.92,
          builder: (_, scroll) => ListView(
            controller: scroll,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
            children: [
              Text('${detail['name']}', style: Theme.of(ctx).textTheme.titleLarge),
              Text('${detail['code']}', style: Theme.of(ctx).textTheme.bodySmall),
              const SizedBox(height: 12),
              if ('${detail['phone']}'.isNotEmpty) _infoRow('Телефон', '${detail['phone']}'),
              if ('${detail['telegram']}'.isNotEmpty) _infoRow('Telegram', '${detail['telegram']}'),
              if ('${detail['vk']}'.isNotEmpty) _infoRow('VK', '${detail['vk']}'),
              if ('${detail['instagram']}'.isNotEmpty) _infoRow('Instagram', '${detail['instagram']}'),
              if ('${detail['website']}'.isNotEmpty) _infoRow('Сайт', '${detail['website']}'),
              const SizedBox(height: 16),
              Text('Мероприятия (${detail['event_count']})', style: Theme.of(ctx).textTheme.titleMedium),
              const SizedBox(height: 8),
              if (events.isEmpty)
                const Text('Пока нет мероприятий')
              else
                ...events.map((raw) {
                  final e = Map<String, dynamic>.from(raw);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${e['name']}'),
                    subtitle: Text(
                      [
                        e['city_name'],
                        e['date_from'],
                        eventStatusRu('${e['status']}'),
                      ].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                    ),
                  );
                }),
            ],
          ),
        ),
      );
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    }
  }

  Widget _infoRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 100, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _searchBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: TextField(
        controller: _search,
        decoration: InputDecoration(
          hintText: 'Имя или телефон',
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  onPressed: () {
                    _search.clear();
                    _load();
                    setState(() {});
                  },
                  icon: const Icon(Icons.clear),
                ),
        ),
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.search,
        onChanged: (v) {
          setState(() {});
          _onSearchChanged(v);
        },
        onSubmitted: (v) => _load(search: v.trim().isEmpty ? null : v.trim()),
      ),
    );
  }

  Widget _body() {
    if (loading && items.isEmpty) {
      return Column(
        children: [
          _searchBar(),
          const Expanded(child: ContentLoader(message: 'Загрузка организаторов…')),
        ],
      );
    }
    if (error != null && items.isEmpty) {
      return Column(
        children: [
          _searchBar(),
          Expanded(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(error!),
                  const SizedBox(height: 12),
                  FilledButton(onPressed: () => _load(), child: const Text('Повторить')),
                ],
              ),
            ),
          ),
        ],
      );
    }

    return Stack(
      children: [
        Column(
          children: [
            _searchBar(),
            Expanded(
              child: RefreshIndicator(
                onRefresh: () =>
                    _load(search: _search.text.trim().isEmpty ? null : _search.text.trim()),
                child: items.isEmpty
                    ? ListView(
                        children: const [
                          SizedBox(height: 120),
                          Center(child: Text('Организаторов нет')),
                        ],
                      )
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                        itemCount: items.length,
                        itemBuilder: (ctx, i) {
                          final org = items[i];
                          final phone = '${org['phone']}';
                          return FadeSlideIn(
                            index: i,
                            child: PressableCard(
                              onTap: () => _openDetail(org['id'] as int),
                              child: ListTile(
                                leading: CircleAvatar(
                                  child: Text(
                                    '${org['name']}'.isNotEmpty
                                        ? '${org['name']}'.substring(0, 1)
                                        : '?',
                                  ),
                                ),
                                title: Text('${org['name']}'),
                                subtitle: Text(
                                  [
                                    org['code'],
                                    if (phone.isNotEmpty) phone,
                                    if ((org['event_count'] as num? ?? 0) > 0)
                                      '${org['event_count']} мероприятий',
                                  ].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                                ),
                                trailing: phone.isNotEmpty
                                    ? Icon(
                                        Icons.phone_outlined,
                                        color: Theme.of(context).colorScheme.primary,
                                      )
                                    : null,
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ),
          ],
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            heroTag: 'organizer-create',
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: const Text('Организатор'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.embedded) return _body();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Организаторы'),
        actions: [IconButton(onPressed: () => _load(), icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _body(),
    );
  }
}

class _OrganizerCreateSheet extends StatefulWidget {
  const _OrganizerCreateSheet({required this.api});

  final VallheimApi api;

  @override
  State<_OrganizerCreateSheet> createState() => _OrganizerCreateSheetState();
}

class _OrganizerCreateSheetState extends State<_OrganizerCreateSheet> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _telegram = TextEditingController();
  final _notes = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _telegram.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      _toast('Укажите имя');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.organizerCreate({
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'telegram': _telegram.text.trim(),
        'notes': _notes.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      _toast(e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void _toast(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Новый организатор', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Имя',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            textInputAction: TextInputAction.next,
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(
              labelText: 'Телефон',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _telegram,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Telegram',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Заметки',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: busy ? null : _save,
            child: busy
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Создать'),
          ),
        ],
      ),
    );
  }
}
