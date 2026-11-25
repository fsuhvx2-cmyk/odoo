import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../api/odoo_client.dart';
import '../catalog/product_catalog_cache.dart';
import '../widgets/common/content_loader.dart';
import '../widgets/common/fade_slide_in.dart';
import '../widgets/common/pressable_card.dart';

final _priceFormat = NumberFormat('#,##0.##', 'ru_RU');

String _priceLabel(num? value) => '${_priceFormat.format(value ?? 0)} ₽/г';

double? _parsePrice(String raw) {
  final text = raw.trim().replaceAll(' ', '').replaceAll(',', '.');
  if (text.isEmpty) return null;
  return double.tryParse(text);
}

class AdminScreen extends StatelessWidget {
  const AdminScreen({
    super.key,
    required this.api,
    this.embedded = false,
  });

  final VallheimApi api;
  final bool embedded;

  @override
  Widget build(BuildContext context) {
    final body = DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const Material(
            child: TabBar(
              tabs: [
                Tab(text: 'Номенклатура'),
                Tab(text: 'Профили'),
              ],
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                _ProductAdminTab(api: api),
                _ProfileAdminTab(api: api),
              ],
            ),
          ),
        ],
      ),
    );
    if (embedded) return body;
    return Scaffold(
      appBar: AppBar(title: const Text('Админ')),
      body: body,
    );
  }
}

class _ProductAdminTab extends StatefulWidget {
  const _ProductAdminTab({required this.api});

  final VallheimApi api;

  @override
  State<_ProductAdminTab> createState() => _ProductAdminTabState();
}

class _ProductAdminTabState extends State<_ProductAdminTab> {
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
      final list = await widget.api.adminProductList(search: search);
      if (mounted) setState(() => items = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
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
      builder: (ctx) => _ProductCreateSheet(api: widget.api),
    );
    if (created == true) {
      ProductCatalogCache.instance.clear();
      await _load(search: _search.text.trim().isEmpty ? null : _search.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  hintText: 'Наименование или код',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) {
                  setState(() {});
                  _onSearchChanged(v);
                },
              ),
            ),
            Expanded(child: _list()),
          ],
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            heroTag: 'admin-product',
            onPressed: _create,
            icon: const Icon(Icons.add),
            label: const Text('Товар'),
          ),
        ),
      ],
    );
  }

  Widget _list() {
    if (loading && items.isEmpty) {
      return const ContentLoader(message: 'Загрузка номенклатуры…');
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
    if (items.isEmpty) {
      return const Center(child: Text('Номенклатуры нет'));
    }
    return RefreshIndicator(
      onRefresh: () => _load(search: _search.text.trim().isEmpty ? null : _search.text.trim()),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[i];
          final code = '${item['code'] ?? ''}'.trim();
          return FadeSlideIn(
            index: i,
            child: PressableCard(
              child: ListTile(
                title: Text('${item['name']}'),
                subtitle: Text(code.isEmpty ? 'без кода' : code),
                trailing: Text(_priceLabel(item['price'] as num?)),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ProductCreateSheet extends StatefulWidget {
  const _ProductCreateSheet({required this.api});

  final VallheimApi api;

  @override
  State<_ProductCreateSheet> createState() => _ProductCreateSheetState();
}

class _ProductCreateSheetState extends State<_ProductCreateSheet> {
  final _name = TextEditingController();
  final _price = TextEditingController();
  bool busy = false;

  @override
  void dispose() {
    _name.dispose();
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final price = _parsePrice(_price.text);
    if (name.isEmpty) {
      _toast('Укажите наименование');
      return;
    }
    if (price == null || price < 0) {
      _toast('Укажите цену за грамм');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.adminProductCreate(name: name, price: price);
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
          Text('Новый товар', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            autofocus: true,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              labelText: 'Наименование',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[\d.,]'))],
            decoration: const InputDecoration(
              labelText: 'Цена за грамм, ₽',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => busy ? null : _save(),
          ),
          const SizedBox(height: 8),
          Text(
            'Код VH-… и единица «грамм» проставятся сами.',
            style: Theme.of(context).textTheme.bodySmall,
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

class _ProfileAdminTab extends StatefulWidget {
  const _ProfileAdminTab({required this.api});

  final VallheimApi api;

  @override
  State<_ProfileAdminTab> createState() => _ProfileAdminTabState();
}

class _ProfileAdminTabState extends State<_ProfileAdminTab> {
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
      final list = await widget.api.adminProfileList(search: search);
      if (mounted) setState(() => items = list);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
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
      builder: (ctx) => _ProfileCreateSheet(api: widget.api),
    );
    if (created == true) {
      await _load(search: _search.text.trim().isEmpty ? null : _search.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: TextField(
                controller: _search,
                decoration: const InputDecoration(
                  hintText: 'Имя или логин',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (v) {
                  setState(() {});
                  _onSearchChanged(v);
                },
              ),
            ),
            Expanded(child: _list()),
          ],
        ),
        Positioned(
          right: 16,
          bottom: 16,
          child: FloatingActionButton.extended(
            heroTag: 'admin-profile',
            onPressed: _create,
            icon: const Icon(Icons.person_add_alt_1),
            label: const Text('Профиль'),
          ),
        ),
      ],
    );
  }

  Widget _list() {
    if (loading && items.isEmpty) {
      return const ContentLoader(message: 'Загрузка профилей…');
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
    if (items.isEmpty) {
      return const Center(child: Text('Профилей нет'));
    }
    return RefreshIndicator(
      onRefresh: () => _load(search: _search.text.trim().isEmpty ? null : _search.text.trim()),
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
        itemCount: items.length,
        itemBuilder: (context, i) {
          final item = items[i];
          final role = '${item['role_label'] ?? ''}'.trim();
          return FadeSlideIn(
            index: i,
            child: PressableCard(
              child: ListTile(
                leading: const CircleAvatar(child: Icon(Icons.person_outline)),
                title: Text('${item['name']}'),
                subtitle: Text(
                  [
                    item['login'],
                    if (role.isNotEmpty) role,
                  ].where((x) => x != null && '$x'.isNotEmpty).join(' · '),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ProfileCreateSheet extends StatefulWidget {
  const _ProfileCreateSheet({required this.api});

  final VallheimApi api;

  @override
  State<_ProfileCreateSheet> createState() => _ProfileCreateSheetState();
}

class _ProfileCreateSheetState extends State<_ProfileCreateSheet> {
  final _name = TextEditingController();
  final _login = TextEditingController();
  final _password = TextEditingController();
  String role = 'seller';
  bool busy = false;

  @override
  void dispose() {
    _name.dispose();
    _login.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      _toast('Укажите имя');
      return;
    }
    if (_login.text.trim().isEmpty) {
      _toast('Укажите логин');
      return;
    }
    if (_password.text.length < 4) {
      _toast('Пароль — не короче 4 символов');
      return;
    }
    setState(() => busy = true);
    try {
      await widget.api.adminProfileCreate(
        name: _name.text.trim(),
        login: _login.text.trim(),
        password: _password.text,
        role: role,
      );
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
          Text('Новый профиль', style: Theme.of(context).textTheme.titleLarge),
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
            controller: _login,
            textInputAction: TextInputAction.next,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Логин',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(
              labelText: 'Пароль',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: role,
            decoration: const InputDecoration(
              labelText: 'Роль',
              border: OutlineInputBorder(),
            ),
            items: const [
              DropdownMenuItem(value: 'seller', child: Text('Сотрудник')),
              DropdownMenuItem(value: 'warehouse', child: Text('Склад')),
              DropdownMenuItem(value: 'admin', child: Text('Директор')),
            ],
            onChanged: busy ? null : (v) => setState(() => role = v ?? 'seller'),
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
