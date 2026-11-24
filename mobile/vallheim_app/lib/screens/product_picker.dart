import 'package:flutter/material.dart';

import '../api/odoo_client.dart';

class ProductPicker extends StatefulWidget {
  const ProductPicker({super.key, required this.api});

  final VallheimApi api;

  @override
  State<ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<ProductPicker> {
  List<Map<String, dynamic>> items = [];
  bool loading = true;

  Future<void> _search(String q) async {
    setState(() => loading = true);
    try {
      final list = await widget.api.productSearch(q);
      setState(() => items = list);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _search('');
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: 480,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                decoration: const InputDecoration(
                  hintText: 'Поиск товара',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: _search,
              ),
            ),
            Expanded(
              child: loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      itemCount: items.length,
                      itemBuilder: (_, i) {
                        final p = items[i];
                        return ListTile(
                          title: Text('${p['name']}'),
                          onTap: () => Navigator.pop(context, p),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
