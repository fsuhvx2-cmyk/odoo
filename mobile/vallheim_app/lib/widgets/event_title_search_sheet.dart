import 'dart:async';

import 'package:flutter/material.dart';

import '../api/odoo_client.dart';

/// Поиск названия мероприятия (как реестр в platform): список + создать новое.
Future<Map<String, dynamic>?> showEventTitleSearch({
  required BuildContext context,
  required VallheimApi api,
  String? initialQuery,
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _EventTitleSearchSheet(api: api, initialQuery: initialQuery),
  );
}

class _EventTitleSearchSheet extends StatefulWidget {
  const _EventTitleSearchSheet({required this.api, this.initialQuery});

  final VallheimApi api;
  final String? initialQuery;

  @override
  State<_EventTitleSearchSheet> createState() => _EventTitleSearchSheetState();
}

class _EventTitleSearchSheetState extends State<_EventTitleSearchSheet> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    if (widget.initialQuery != null) {
      _ctrl.text = widget.initialQuery!;
    }
    _search(_ctrl.text);
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 280), () => _search(value));
  }

  bool _exactMatch(String q) {
    final needle = q.trim().toLowerCase();
    if (needle.isEmpty) return false;
    return _items.any((e) => '${e['name']}'.trim().toLowerCase() == needle);
  }

  Future<void> _search(String raw) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = raw.trim();
      final list = await widget.api.eventTitleSearch(search: q.isEmpty ? null : q);
      if (mounted) setState(() => _items = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _pickExisting(Map<String, dynamic> row) {
    Navigator.pop(context, row);
  }

  void _pickNew(String name) {
    Navigator.pop(context, {'id': 0, 'name': name.trim(), 'is_new': true});
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height * 0.85;
    final query = _ctrl.text.trim();
    final showCreate = query.isNotEmpty && !_exactMatch(query);

    return SizedBox(
      height: h,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text('Название мероприятия', style: Theme.of(context).textTheme.titleMedium),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _ctrl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Поиск или новое название…',
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) {
                setState(() {});
                _onChanged(v);
              },
              onSubmitted: (v) {
                if (v.trim().isNotEmpty && !_exactMatch(v)) {
                  _pickNew(v);
                }
              },
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          if (showCreate)
            ListTile(
              leading: CircleAvatar(
                backgroundColor: Theme.of(context).colorScheme.primaryContainer,
                child: Icon(Icons.add, color: Theme.of(context).colorScheme.primary),
              ),
              title: Text('Создать «$query»'),
              subtitle: const Text('Новое название для разных городов'),
              onTap: () => _pickNew(query),
            ),
          Expanded(
            child: _items.isEmpty && !_loading
                ? Center(
                    child: Text(
                      query.isEmpty ? 'Введите название' : 'Нет совпадений — создайте новое выше',
                    ),
                  )
                : ListView.separated(
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (ctx, i) {
                      final row = _items[i];
                      return ListTile(
                        title: Text('${row['name']}'),
                        subtitle: Text(
                          [
                            if ((row['event_count'] as num? ?? 0) > 0)
                              '${row['event_count']} выездов',
                            if (row['city_names'] != null && '${row['city_names']}'.isNotEmpty)
                              '${row['city_names']}',
                          ].join(' · '),
                        ),
                        onTap: () => _pickExisting(row),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Универсальный picker для организаторов и др.
Future<Map<String, dynamic>?> showCatalogSearch({
  required BuildContext context,
  required String title,
  required String hint,
  required Future<List<Map<String, dynamic>>> Function(String? query) search,
  String Function(Map<String, dynamic> row)? subtitle,
  bool allowCreate = false,
}) {
  return showModalBottomSheet<Map<String, dynamic>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _CatalogSearchSheet(
      title: title,
      hint: hint,
      search: search,
      subtitle: subtitle,
      allowCreate: allowCreate,
    ),
  );
}

class _CatalogSearchSheet extends StatefulWidget {
  const _CatalogSearchSheet({
    required this.title,
    required this.hint,
    required this.search,
    this.subtitle,
    this.allowCreate = false,
  });

  final String title;
  final String hint;
  final Future<List<Map<String, dynamic>>> Function(String? query) search;
  final String Function(Map<String, dynamic> row)? subtitle;
  final bool allowCreate;

  @override
  State<_CatalogSearchSheet> createState() => _CatalogSearchSheetState();
}

class _CatalogSearchSheetState extends State<_CatalogSearchSheet> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  @override
  void initState() {
    super.initState();
    _run('');
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _run(String raw) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = raw.trim();
      final list = await widget.search(q.isEmpty ? null : q);
      if (mounted) setState(() => _items = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final h = MediaQuery.sizeOf(context).height * 0.75;
    final query = _ctrl.text.trim();
    final exact = query.isNotEmpty &&
        _items.any((e) => '${e['name']}'.trim().toLowerCase() == query.toLowerCase());

    return SizedBox(
      height: h,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(widget.title, style: Theme.of(context).textTheme.titleMedium),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              controller: _ctrl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: widget.hint,
                prefixIcon: const Icon(Icons.search),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
              onChanged: (v) {
                setState(() {});
                _debounce?.cancel();
                _debounce = Timer(const Duration(milliseconds: 280), () => _run(v));
              },
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          if (_error != null) Padding(padding: const EdgeInsets.all(16), child: Text(_error!)),
          if (widget.allowCreate && query.isNotEmpty && !exact)
            ListTile(
              leading: const Icon(Icons.add),
              title: Text('Создать «$query»'),
              onTap: () => Navigator.pop(context, {'id': 0, 'name': query, 'is_new': true}),
            ),
          Expanded(
            child: ListView.separated(
              itemCount: _items.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final row = _items[i];
                return ListTile(
                  title: Text('${row['name']}'),
                  subtitle: widget.subtitle == null ? null : Text(widget.subtitle!(row)),
                  onTap: () => Navigator.pop(context, row),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
