import 'package:flutter/material.dart';

import '../../catalog/product_catalog_cache.dart';

/// Поле «Наименование» — порт registry_form_nomenclature_field (platform).
class ProductNomenclatureField extends StatefulWidget {
  const ProductNomenclatureField({
    super.key,
    required this.controller,
    required this.label,
    required this.catalogReady,
    required this.onProductSelected,
    this.onTextChanged,
  });

  final TextEditingController controller;
  final String label;
  final bool catalogReady;
  final void Function(ProductCatalogItem item) onProductSelected;
  final ValueChanged<String>? onTextChanged;

  @override
  State<ProductNomenclatureField> createState() => _ProductNomenclatureFieldState();
}

class _ProductNomenclatureFieldState extends State<ProductNomenclatureField> {
  TextEditingController? _inner;
  FocusNode? _focus;
  bool _listeningFocus = false;
  bool _hadText = false;

  @override
  void dispose() {
    _detachFocus();
    super.dispose();
  }

  void _detachFocus() {
    if (_focus != null && _listeningFocus) {
      _focus!.removeListener(_onFocusChanged);
      _listeningFocus = false;
    }
  }

  void _attachFocus(FocusNode node) {
    if (identical(_focus, node) && _listeningFocus) return;
    _detachFocus();
    _focus = node;
    _focus!.addListener(_onFocusChanged);
    _listeningFocus = true;
  }

  void _onFocusChanged() {
    final focus = _focus;
    final inner = _inner;
    if (focus == null || inner == null || !mounted) return;
    if (focus.hasFocus && inner.text.trim().isNotEmpty) {
      inner.selection = TextSelection(
        baseOffset: 0,
        extentOffset: inner.text.length,
      );
    }
    setState(() {});
  }

  Iterable<ProductCatalogItem> _optionsFor(TextEditingValue value) {
    if (!widget.catalogReady) {
      return const Iterable<ProductCatalogItem>.empty();
    }
    final query = value.text.trim();
    if (query.isEmpty) return const Iterable<ProductCatalogItem>.empty();
    if (ProductCatalogCache.instance.isExactDisplay(query)) {
      return const Iterable<ProductCatalogItem>.empty();
    }
    return ProductCatalogCache.instance.search(query, limit: 30);
  }

  void _clear() {
    final inner = _inner;
    if (inner != null) inner.clear();
    widget.controller.clear();
    widget.onTextChanged?.call('');
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.catalogReady) {
      return TextField(
        controller: widget.controller,
        enabled: false,
        decoration: InputDecoration(
          labelText: widget.label,
          border: const OutlineInputBorder(),
          suffixIcon: const Padding(
            padding: EdgeInsets.all(12),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
          helperText: 'Загрузка каталога товаров…',
        ),
      );
    }

    return Autocomplete<ProductCatalogItem>(
      key: ValueKey('product-noms-${widget.catalogReady}'),
      initialValue: TextEditingValue(text: widget.controller.text),
      displayStringForOption: (item) => item.display,
      optionsBuilder: _optionsFor,
      onSelected: (selected) {
        widget.controller.text = selected.display;
        _inner?.value = TextEditingValue(
          text: selected.display,
          selection: TextSelection.collapsed(offset: selected.display.length),
        );
        widget.onProductSelected(selected);
        _focus?.unfocus();
      },
      fieldViewBuilder: (context, textEditingController, focusNode, onFieldSubmitted) {
        _inner = textEditingController;
        _attachFocus(focusNode);

        if (!focusNode.hasFocus &&
            textEditingController.text != widget.controller.text) {
          textEditingController.value = widget.controller.value;
        }

        return TextField(
          controller: textEditingController,
          focusNode: focusNode,
          decoration: InputDecoration(
            labelText: widget.label,
            border: const OutlineInputBorder(),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            suffixIcon: textEditingController.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Очистить и выбрать заново',
                    icon: const Icon(Icons.clear),
                    onPressed: _clear,
                  ),
          ),
          textInputAction: TextInputAction.next,
          onChanged: (value) {
            widget.controller.value = textEditingController.value;
            widget.onTextChanged?.call(value);
            final hasText = value.isNotEmpty;
            if (hasText != _hadText) {
              _hadText = hasText;
              setState(() {});
            }
          },
        );
      },
      optionsViewBuilder: (context, onSelected, options) {
        if (options.isEmpty) return const SizedBox.shrink();
        final width = MediaQuery.sizeOf(context).width - 48;
        return Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            child: SizedBox(
              width: width.clamp(280, 480),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 280),
                child: ListView.builder(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: options.length,
                  itemBuilder: (context, index) {
                    final option = options.elementAt(index);
                    return ListTile(
                      dense: true,
                      title: Text(option.display),
                      onTap: () {
                        onSelected(option);
                        _focus?.unfocus();
                      },
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
