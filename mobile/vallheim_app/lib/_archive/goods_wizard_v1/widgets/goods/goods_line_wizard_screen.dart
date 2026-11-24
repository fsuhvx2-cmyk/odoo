import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/odoo_client.dart';
import '../../catalog/product_catalog_cache.dart';
import '../../services/goods_entry_prefs.dart';
import '../../utils/formatters.dart';
import '../../utils/product_name.dart';
import 'goods_inline_camera_box.dart';
import 'goods_line_position_bar.dart';
import 'goods_lines_summary_screen.dart';
import 'goods_lines_table.dart';
import 'product_nomenclature_field.dart';

class GoodsLineWizardScreen extends StatefulWidget {
  const GoodsLineWizardScreen({
    super.key,
    required this.api,
    required this.issueId,
    required this.phase,
    required this.isEmployee,
    required this.phaseTitle,
    required this.initialLines,
    this.pendingPhotos = const {},
    this.embedded = false,
    this.subtitle,
    this.onSaved,
  });

  final VallheimApi api;
  final int issueId;
  final String phase;
  final bool isEmployee;
  final String phaseTitle;
  final List<Map<String, dynamic>> initialLines;
  final Map<String, Uint8List> pendingPhotos;
  final bool embedded;
  final String? subtitle;
  final Future<void> Function()? onSaved;

  static Future<bool?> open(
    BuildContext context, {
    required VallheimApi api,
    required int issueId,
    required String phase,
    required bool isEmployee,
    required String phaseTitle,
    required List<Map<String, dynamic>> initialLines,
    Map<String, Uint8List> pendingPhotos = const {},
  }) {
    return Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GoodsLineWizardScreen(
          api: api,
          issueId: issueId,
          phase: phase,
          isEmployee: isEmployee,
          phaseTitle: phaseTitle,
          initialLines: initialLines,
          pendingPhotos: pendingPhotos,
        ),
      ),
    );
  }

  @override
  State<GoodsLineWizardScreen> createState() => _GoodsLineWizardScreenState();
}

class _GoodsLineWizardScreenState extends State<GoodsLineWizardScreen> {
  late List<_GoodsLineEntry> _lines;
  late Map<String, Uint8List> _pendingPhotos;
  int _index = 0;
  bool _saving = false;
  bool _catalogReady = false;

  final _nameCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  int? _productId;
  Uint8List? _photoBytes;
  String? _photoFilename;
  String? _localKey;

  @override
  void initState() {
    super.initState();
    _pendingPhotos = Map.from(widget.pendingPhotos);
    _lines = widget.initialLines.map(_GoodsLineEntry.fromMap).toList();
    if (_lines.isEmpty) {
      _index = 0;
      _loadPrefsIntoForm();
    } else {
      _index = _lines.length - 1;
      _loadLineIntoForm(_lines[_index]);
    }
    _loadCatalog();
  }

  Future<void> _loadCatalog() async {
    final ok = await ProductCatalogCache.instance.ensureLoaded(
      fetchItems: () => widget.api.productCatalog(),
    );
    if (!mounted) return;
    setState(() => _catalogReady = ok);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadPrefsIntoForm() async {
    final prefs = await GoodsEntryPrefs.load(
      phase: widget.phase,
      employee: widget.isEmployee,
    );
    if (!mounted) return;
    setState(() {
      _nameCtrl.text = prefs.name;
      _qtyCtrl.text = prefs.qty.isEmpty ? '100' : prefs.qty;
      _productId = ProductCatalogCache.instance.resolveItem(prefs.name)?.id;
      _photoBytes = null;
      _photoFilename = null;
      _localKey = null;
    });
  }

  void _loadLineIntoForm(_GoodsLineEntry line) {
    _productId = line.productId;
    _nameCtrl.text = line.productName;
    _qtyCtrl.text = line.qty > 0 ? '${line.qty}' : '';
    _photoFilename = line.photoFilename;
    _localKey = line.localKey;
    _photoBytes = line.localKey != null ? _pendingPhotos[line.localKey!] : null;
    if (_photoBytes == null && line.hasPhoto && line.id != null && widget.isEmployee) {
      _loadServerPhoto(line.id!);
    }
  }

  Future<void> _loadServerPhoto(int lineId) async {
    try {
      final bytes = await widget.api.issueLinePhoto(lineId);
      if (bytes != null && bytes.isNotEmpty && mounted) {
        setState(() => _photoBytes = bytes);
      }
    } catch (_) {}
  }

  double get _currentQty =>
      double.tryParse(_qtyCtrl.text.replaceAll(',', '.').trim()) ?? 0;

  double get _totalGrams {
    var sum = 0.0;
    for (var i = 0; i < _lines.length; i++) {
      sum += i == _index && !_isNewSlot ? _currentQty : _lines[i].qty;
    }
    if (_isNewSlot) sum += _currentQty;
    return sum;
  }

  int get _totalGramsInt => toGramsInt(_totalGrams);

  List<GoodsLineSummaryRow> _summaryRows() {
    final rows = <GoodsLineSummaryRow>[];
    for (var i = 0; i < _lines.length; i++) {
      if (i == _index && !_isNewSlot) {
        rows.add(_summaryFromForm());
      } else {
        rows.add(_summaryFromEntry(_lines[i]));
      }
    }
    if (_isNewSlot && _nameCtrl.text.trim().isNotEmpty && _currentQty > 0) {
      rows.add(_summaryFromForm());
    }
    return rows;
  }

  GoodsLineSummaryRow _summaryFromEntry(_GoodsLineEntry entry) {
    return GoodsLineSummaryRow(
      name: plainProductName(entry.productName, productId: entry.productId),
      grams: toGramsInt(entry.qty),
    );
  }

  GoodsLineSummaryRow _summaryFromForm() {
    final resolved = ProductCatalogCache.instance.resolveItem(_nameCtrl.text);
    return GoodsLineSummaryRow(
      name: plainProductName(
        resolved?.name ?? _nameCtrl.text.trim(),
        productId: _productId ?? resolved?.id,
      ),
      grams: toGramsInt(_currentQty),
    );
  }

  void _openSummary() async {
    final rows = _summaryRows();
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Пока нет записей')),
      );
      return;
    }
    final selected = await GoodsLinesSummaryScreen.open(
      context,
      title: widget.phaseTitle,
      rows: rows,
      totalGrams: _totalGramsInt,
      selectedIndex: _currentSlotIndex < rows.length ? _currentSlotIndex : null,
      selectable: true,
    );
    if (selected != null && mounted) {
      await _jumpToLine(selected);
    }
  }

  Future<void> _jumpToLine(int index) async {
    if (index < 0 || index > _lines.length) return;
    if (!_isNewSlot && _canConfirmLine()) {
      final ok = await _commitCurrentLine();
      if (!ok) return;
    }
    if (!mounted) return;
    setState(() {
      _index = index;
      if (index < _lines.length) {
        _loadLineIntoForm(_lines[index]);
      }
    });
    if (index >= _lines.length) {
      await _loadPrefsIntoForm();
    }
  }

  int get _slotCount => _lines.length + 1;

  int get _currentSlotIndex => _isNewSlot ? _lines.length : _index;

  bool get _isNewSlot => _index >= _lines.length;

  bool _canConfirmLine() {
    if (_nameCtrl.text.trim().isEmpty || _currentQty <= 0) return false;
    if (widget.isEmployee && _photoBytes == null) return false;
    return true;
  }

  int? _resolveProductId(String name) {
    if (_productId != null) return _productId;
    return ProductCatalogCache.instance.resolveItem(name)?.id;
  }

  _GoodsLineEntry _entryFromForm({int? id}) {
    final key = _localKey ?? 'local_${DateTime.now().millisecondsSinceEpoch}';
    if (_photoBytes != null) {
      _pendingPhotos[key] = _photoBytes!;
      _localKey = key;
    }
    final resolved = ProductCatalogCache.instance.resolveItem(_nameCtrl.text);
    return _GoodsLineEntry(
      id: id,
      productId: _productId ?? resolved?.id,
      productName: resolved?.display ?? _nameCtrl.text.trim(),
      qty: _currentQty,
      photoFilename: _photoFilename ?? 'photo.jpg',
      localKey: _photoBytes != null ? key : _localKey,
      hasPhoto: _photoBytes != null,
    );
  }

  Future<bool> _commitCurrentLine() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _currentQty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Укажите наименование и граммы')),
      );
      return false;
    }
    if (widget.isEmployee && _photoBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сделайте фото товара')),
      );
      return false;
    }

    final pid = _resolveProductId(name);
    if (pid == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Выберите товар из списка подсказок')),
      );
      return false;
    }
    _productId = pid;

    await GoodsEntryPrefs.save(
      phase: widget.phase,
      employee: widget.isEmployee,
      name: _nameCtrl.text.trim(),
      qty: _qtyCtrl.text.trim(),
    );

    final entry = _entryFromForm(id: _isNewSlot ? null : _lines[_index].id);
    entry.productId = pid;

    setState(() {
      if (_isNewSlot) {
        _lines.add(entry);
        _index = _lines.length;
      } else {
        _lines[_index] = entry;
      }
    });
    return true;
  }

  List<Map<String, dynamic>> _payloadLines() {
    return _lines.map((e) {
      final m = <String, dynamic>{
        if (e.id != null) 'id': e.id,
        'product_id': e.productId,
        'qty': e.qty,
        'notes': '',
      };
      if (widget.isEmployee &&
          e.localKey != null &&
          _pendingPhotos.containsKey(e.localKey)) {
        m['photo'] = base64Encode(_pendingPhotos[e.localKey!]!);
        m['photo_filename'] = e.photoFilename ?? 'photo.jpg';
      }
      return m;
    }).toList();
  }

  Future<void> _persist() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (widget.isEmployee) {
        await widget.api.saveEmp(
          issueId: widget.issueId,
          phase: widget.phase,
          lines: _payloadLines(),
        );
      } else {
        await widget.api.saveAdmin(
          issueId: widget.issueId,
          phase: widget.phase,
          lines: _payloadLines(),
        );
      }
      if (!mounted) return;
      if (widget.embedded) {
        await widget.onSaved?.call();
      } else {
        Navigator.pop(context, true);
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _goPrev() async {
    if (_index == 0) return;
    if (_canConfirmLine()) {
      final ok = await _commitCurrentLine();
      if (!ok) return;
    }
    if (!mounted) return;
    setState(() {
      _index--;
      _loadLineIntoForm(_lines[_index]);
    });
  }

  Future<void> _goNext() async {
    if (_isNewSlot) return;
    if (_canConfirmLine()) {
      final ok = await _commitCurrentLine();
      if (!ok) return;
    }
    if (!mounted) return;
    if (_index < _lines.length - 1) {
      setState(() {
        _index++;
        _loadLineIntoForm(_lines[_index]);
      });
    } else {
      await _loadPrefsIntoForm();
      setState(() => _index = _lines.length);
    }
  }

  Future<void> _confirmAndNext() async {
    if (!_canConfirmLine()) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.isEmployee
                ? 'Выберите товар, укажите граммы и сделайте фото'
                : 'Выберите товар из списка и укажите граммы',
          ),
        ),
      );
      return;
    }
    final ok = await _commitCurrentLine();
    if (!ok || !mounted) return;

    if (_index < _lines.length - 1) {
      setState(() {
        _index++;
        _loadLineIntoForm(_lines[_index]);
      });
    } else {
      await _loadPrefsIntoForm();
      setState(() => _index = _lines.length);
    }
  }

  Future<void> _saveAndClose() async {
    if (_canConfirmLine()) {
      final ok = await _commitCurrentLine();
      if (!ok) return;
    }
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Добавьте хотя бы одну строку')),
      );
      return;
    }
    await _persist();
  }

  @override
  Widget build(BuildContext context) {
    final position = _isNewSlot ? _lines.length + 1 : _index + 1;
    final countLabel = '$position/${_lines.length + 1}';

    return Scaffold(
      appBar: AppBar(
        leading: widget.embedded
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _saving ? null : () => Navigator.maybePop(context),
              )
            : null,
        title: Text(widget.phaseTitle),
        actions: [
          TextButton(
            onPressed: _saving ? null : _saveAndClose,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('Отправить'),
          ),
        ],
      ),
      body: Column(
        children: [
          if (widget.subtitle != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  widget.subtitle!,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                ),
              ),
            ),
          Material(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: InkWell(
              onTap: _openSummary,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Итого: ${gramsInt.format(_totalGramsInt)} г',
                        style: Theme.of(context).textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                    ),
                    Text(countLabel, style: Theme.of(context).textTheme.labelLarge),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right,
                      color: Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                  ],
                ),
              ),
            ),
          ),
          GoodsLinePositionBar(
            currentIndex: _currentSlotIndex,
            slotCount: _slotCount,
            onSegmentTap: (i) => _jumpToLine(i),
          ),
          Expanded(
            flex: widget.isEmployee ? 1 : 2,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                ProductNomenclatureField(
                  controller: _nameCtrl,
                  label: 'Наименование',
                  catalogReady: _catalogReady,
                  onProductSelected: (item) {
                    setState(() {
                      _productId = item.id;
                      _nameCtrl.text = item.display;
                    });
                  },
                  onTextChanged: (_) {
                    setState(() => _productId = null);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _qtyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Вес, г',
                    border: OutlineInputBorder(),
                    suffixText: 'г',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[\d.,]')),
                  ],
                  onChanged: (_) => setState(() {}),
                ),
                if (widget.isEmployee) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Фото товара',
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 280,
                    child: GoodsInlineCameraBox(
                      photoBytes: _photoBytes,
                      onPhotoChanged: (bytes) {
                        setState(() {
                          _photoBytes = bytes;
                          if (bytes != null) {
                            _photoFilename =
                                'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
                            _localKey ??=
                                'local_${DateTime.now().millisecondsSinceEpoch}';
                          } else {
                            _photoFilename = null;
                          }
                        });
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (!widget.isEmployee) ...[
            const Divider(height: 1),
            Expanded(
              flex: 1,
              child: Builder(
                builder: (context) {
                  final rows = _summaryRows();
                  return GoodsLinesTable(
                    rows: rows,
                    selectedIndex:
                        _currentSlotIndex < rows.length ? _currentSlotIndex : null,
                    onRowTap: (i) => _jumpToLine(i),
                    compact: true,
                  );
                },
              ),
            ),
          ],
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Row(
                children: [
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          onPressed: _index == 0 || _saving ? null : _goPrev,
                          icon: const Icon(Icons.chevron_left_rounded),
                          tooltip: 'Назад',
                        ),
                        IconButton(
                          onPressed: _isNewSlot || _saving ? null : _goNext,
                          icon: const Icon(Icons.chevron_right_rounded),
                          tooltip: 'Вперёд',
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton(
                      onPressed: _saving ? null : _confirmAndNext,
                      child: Text(_isNewSlot ? 'Подтвердить → новая' : 'Подтвердить → далее'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _GoodsLineEntry {
  _GoodsLineEntry({
    this.id,
    this.productId,
    required this.productName,
    required this.qty,
    this.photoFilename,
    this.localKey,
    this.hasPhoto = false,
  });

  factory _GoodsLineEntry.fromMap(Map<String, dynamic> m) {
    return _GoodsLineEntry(
      id: m['id'] as int?,
      productId: m['product_id'] as int?,
      productName: '${m['product_name'] ?? ''}',
      qty: (m['qty'] as num?)?.toDouble() ?? 0,
      hasPhoto: m['has_photo'] == true,
      localKey: m['_local_key']?.toString(),
    );
  }

  int? id;
  int? productId;
  String productName;
  double qty;
  String? photoFilename;
  String? localKey;
  bool hasPhoto;
}
