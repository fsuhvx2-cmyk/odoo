import 'package:flutter/material.dart';

import '../api/odoo_client.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/fade_slide_in.dart';
import '../widgets/common/pressable_card.dart';

class EmployeeListScreen extends StatefulWidget {
  const EmployeeListScreen({
    super.key,
    required this.api,
    this.embedded = false,
  });

  final VallheimApi api;
  final bool embedded;

  @override
  State<EmployeeListScreen> createState() => _EmployeeListScreenState();
}

class _EmployeeListScreenState extends State<EmployeeListScreen> {
  List<Map<String, dynamic>> items = [];
  bool loading = true;
  String? error;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({String? search}) async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final list = await widget.api.employeeList(search: search);
      setState(() => items = list);
    } on ApiException catch (e) {
      setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> _openDetail(Map<String, dynamic> emp) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('${emp['name']}', style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (emp['job_title'] != null && '${emp['job_title']}'.isNotEmpty)
              _row('Должность', '${emp['job_title']}'),
            if (emp['department'] != null) _row('Отдел', '${emp['department']}'),
            if (emp['work_phone'] != null && '${emp['work_phone']}'.isNotEmpty)
              _row('Телефон', '${emp['work_phone']}'),
            if (emp['mobile_phone'] != null && '${emp['mobile_phone']}'.isNotEmpty)
              _row('Мобильный', '${emp['mobile_phone']}'),
            if (emp['work_email'] != null && '${emp['work_email']}'.isNotEmpty)
              _row('Email', '${emp['work_email']}'),
            if (emp['user_name'] != null) _row('Пользователь', '${emp['user_name']}'),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 110, child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600))),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }

  Widget _body() {
    if (loading && items.isEmpty) {
      return const ContentLoader(message: 'Загрузка сотрудников…');
    }
    if (error != null && items.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(error!),
            const SizedBox(height: 12),
            FilledButton(onPressed: () => _load(), child: const Text('Повторить')),
          ],
        ),
      );
    }

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            controller: _search,
            decoration: InputDecoration(
              hintText: 'Поиск по имени',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      onPressed: () {
                        _search.clear();
                        _load();
                      },
                      icon: const Icon(Icons.clear),
                    ),
            ),
            onSubmitted: (v) => _load(search: v.trim().isEmpty ? null : v.trim()),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: () => _load(search: _search.text.trim().isEmpty ? null : _search.text.trim()),
            child: items.isEmpty
                ? ListView(
                    children: const [
                      SizedBox(height: 120),
                      Center(child: Text('Сотрудников нет')),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: items.length,
                    itemBuilder: (ctx, i) {
                      final emp = items[i];
                      return FadeSlideIn(
                        index: i,
                        child: PressableCard(
                          onTap: () => _openDetail(emp),
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Text(
                                '${emp['name']}'.isNotEmpty ? '${emp['name']}'.substring(0, 1) : '?',
                              ),
                            ),
                            title: Text('${emp['name']}'),
                            subtitle: Text(
                              [
                                emp['job_title'],
                                emp['department'],
                              ].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                            ),
                            trailing: emp['work_phone'] != null && '${emp['work_phone']}'.isNotEmpty
                                ? Icon(Icons.phone_outlined, color: Theme.of(context).colorScheme.primary)
                                : null,
                          ),
                        ),
                      );
                    },
                  ),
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
        title: const Text('Сотрудники'),
        actions: [IconButton(onPressed: () => _load(), icon: const Icon(Icons.refresh_rounded))],
      ),
      body: _body(),
    );
  }
}
