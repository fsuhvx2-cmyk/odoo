import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../api/odoo_client.dart';
import '../../catalog/product_catalog_cache.dart';
import '../../services/goods_entry_prefs.dart';
import '../../utils/formatters.dart';
import '../../utils/product_name.dart';
import '../../models/goods_document.dart';
import 'goods_inline_camera_box.dart';
import 'goods_live_peer_panel.dart';
import 'goods_lines_summary_screen.dart';
import 'goods_lines_table.dart';
import 'goods_position_hint_bar.dart';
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
    this.eventName,
    this.onSaved,
    this.onPop,
  });

  final VallheimApi api;
  final int issueId;
  final String phase;
  final bool isEmployee;
  final String phaseTitle;
  final List<Map<String, dynamic>> initialLines;
  final Map<String, Uint8List> pendingPhotos;
  final bool embedded;
  final String? eventName;
  final Future<void> Function()? onSaved;
  final VoidCallback? onPop;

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
  late List<_GoodsLineEntry> _initialSnapshot;
  late Map<String, Uint8List> _pendingPhotos;

  /// null — новая строка; иначе редактирование строки списка.
  int? _editIndex;
  bool _saving = false;
  bool _catalogReady = false;
  bool _formDirty = false;

  /// 0 — свои строки, 1 — live-таблица второй стороны (склад).
  int _directorTab = 0;

  final _nameCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  int? _productId;
  Uint8List? _photoBytes;
  String? _photoFilename;
  String? _localKey;
  final _cameraKey = GlobalKey<GoodsInlineCameraBoxState>();

  @override
  void initState() {
    super.initState();
    _pendingPhotos = Map.from(widget.pendingPhotos);
    // Только валидные строки с сервера; пустые/мусорные карты не показываем как «поз. 1».
    _lines = widget.initialLines
        .map(_GoodsLineEntry.fromMap)
        .where((e) => e.productId != null && e.qty > 0 && e.productName.trim().isNotEmpty)
        .toList();
    _initialSnapshot = _lines.map((e) => e.copy()).toList();
    // Старт — всегда чистый черновик; префы подставляем только по «+».
    _resetEmptyForm();
    _loadCatalog();
    _nameCtrl.addListener(_markDirty);
    _qtyCtrl.addListener(_markDirty);
  }

  void _resetEmptyForm() {
    _nameCtrl.text = '';
    _qtyCtrl.text = '';
    _productId = null;
    _photoBytes = null;
    _photoFilename = null;
    _localKey = null;
    _editIndex = null;
    _formDirty = false;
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

  void _markDirty() {
    if (!_formDirty) setState(() => _formDirty = true);
  }

  bool get _hasUnsavedChanges => !_linesEqual(_lines, _initialSnapshot);

  bool _linesEqual(List<_GoodsLineEntry> a, List<_GoodsLineEntry> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      final x = a[i];
      final y = b[i];
      if (x.id != y.id ||
          x.productId != y.productId ||
          x.qty != y.qty ||
          x.localKey != y.localKey) {
        return false;
      }
    }
    return true;
  }

  double get _currentQty =>
      double.tryParse(_qtyCtrl.text.replaceAll(',', '.').trim()) ?? 0;

  double get _listTotalGrams =>
      _lines.fold<double>(0, (s, e) => s + e.qty);

  int get _listTotalGramsInt => toGramsInt(_listTotalGrams);

  bool get _hasDraftInput =>
      _nameCtrl.text.trim().isNotEmpty || _currentQty > 0 || _photoBytes != null;

  bool get _isDraftValid {
    if (_nameCtrl.text.trim().isEmpty || _currentQty <= 0) return false;
    if (widget.isEmployee && _photoBytes == null) return false;
    return _resolveProductId(_nameCtrl.text.trim()) != null;
  }

  bool get _isEditing => _editIndex != null;

  /// Новая строка только после подтверждения галочкой (форма не «черновик»).
  bool get _canStartNewLine => _isEditing && !_formDirty;

  double get _positionProgress {
    if (_lines.isEmpty) return 0.08;
    if (_isEditing) return (_editIndex! + 1) / (_lines.length + 1);
    return _lines.length / (_lines.length + 1);
  }

  String get _appBarTitle {
    final event = widget.eventName?.trim();
    if (event == null || event.isEmpty) return widget.phaseTitle;
    return '${widget.phaseTitle} — $event';
  }

  bool get _isReceive => widget.phase == 'receive';

  String get _submitLabel => 'Готово';

  String get _submitErrorHint => _isReceive
      ? 'Не удалось сохранить приёмку'
      : 'Не удалось сохранить отпуск';

  String get _persistBeforeHint => 'отправкой';

  String get _persistButtonQuote => '«Готово»';

  List<GoodsLineSummaryRow> _confirmedRows() {
    return _lines
        .map(
          (e) => GoodsLineSummaryRow(
            name: plainProductName(e.productName, productId: e.productId),
            grams: toGramsInt(e.qty),
          ),
        )
        .toList();
  }

  Future<void> _loadPrefsIntoForm() async {
    final prefs = await GoodsEntryPrefs.load(
      phase: widget.phase,
      employee: widget.isEmployee,
    );
    if (!mounted) return;
    setState(() {
      // Повторяем наименование — вес всегда новый: строка 100 г и строка 911 г не сливаются.
      _nameCtrl.text = prefs.name;
      _qtyCtrl.text = '';
      _productId = prefs.name.isEmpty
          ? null
          : ProductCatalogCache.instance.resolveItem(prefs.name)?.id;
      _photoBytes = null;
      _photoFilename = null;
      _localKey = null;
      _formDirty = false;
    });
  }

  Future<void> _beginNewLine() async {
    if (!_canStartNewLine) return;
    if (!mounted) return;
    setState(() => _editIndex = null);
    await _loadPrefsIntoForm();
  }

  void _loadLineIntoForm(_GoodsLineEntry line) {
    setState(() {
      _productId = line.productId;
      _nameCtrl.text = line.productName;
      _qtyCtrl.text = line.qty > 0 ? '${line.qty.round()}' : '';
      _photoFilename = line.photoFilename;
      _localKey = line.localKey;
      _photoBytes = line.localKey != null ? _pendingPhotos[line.localKey!] : null;
      _formDirty = false;
    });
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

  void _tryBeginNewLine() {
    if (_canStartNewLine) {
      unawaited(_beginNewLine());
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Сначала подтвердите текущую строку галочкой'),
      ),
    );
  }

  Future<bool> _ensureCanLeaveForm() async {
    if (!_formDirty || !_hasDraftInput) return true;
    if (!mounted) return false;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Несохранённые изменения'),
        content: Text(
          _isEditing
              ? 'Сохранить изменения в строке ${_editIndex! + 1}?'
              : 'Текущая строка не добавлена в список. Что сделать?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'cancel'),
            child: const Text('Отмена'),
          ),
          if (_isDraftValid)
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: Text(_isEditing ? 'Сохранить' : 'Добавить'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, 'discard'),
            child: const Text('Не сохранять'),
          ),
        ],
      ),
    );

    if (action == 'cancel' || action == null) return false;
    if (action == 'save' && _isDraftValid) {
      return _isEditing ? await _saveEditedLine() : await _addLine(stayOnNew: true);
    }
    return true;
  }

  Future<void> _startEdit(int index) async {
    if (index < 0 || index >= _lines.length) return;
    if (_editIndex == index) return;
    if (!await _ensureCanLeaveForm()) return;
    if (!mounted) return;
    setState(() => _editIndex = index);
    _loadLineIntoForm(_lines[index]);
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

  Future<bool> _validateForm({required String emptyMessage}) async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty || _currentQty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(emptyMessage)));
      return false;
    }
    if (widget.isEmployee && _photoBytes == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сделайте фото товара')),
      );
      return false;
    }
    if (_resolveProductId(name) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Выберите товар из списка подсказок')),
      );
      return false;
    }
    _productId = _resolveProductId(name);
    return true;
  }

  Future<bool> _addLine({bool stayOnNew = false}) async {
    if (!await _validateForm(
      emptyMessage: 'Укажите наименование и граммы',
    )) {
      return false;
    }

    final savedName = _nameCtrl.text.trim();
    await GoodsEntryPrefs.save(
      phase: widget.phase,
      employee: widget.isEmployee,
      name: savedName,
      qty: _qtyCtrl.text.trim(),
    );

    final entry = _entryFromForm();
    setState(() {
      _lines.add(entry);
      _formDirty = false;
    });
    if (stayOnNew) {
      // Перед отправкой черновик уже в списке — форму не трогаем.
      setState(() => _editIndex = _lines.length - 1);
      return true;
    }
    // Сразу новая строка: то же наименование, пустой вес — повтор не суммируется.
    setState(() => _editIndex = null);
    await _loadPrefsIntoForm();
    return true;
  }

  Future<bool> _saveEditedLine() async {
    final index = _editIndex;
    if (index == null) return false;
    if (!await _validateForm(
      emptyMessage: 'Укажите наименование и граммы',
    )) {
      return false;
    }

    final entry = _entryFromForm(id: _lines[index].id);
    setState(() {
      _lines[index] = entry;
      _formDirty = false;
    });
    return true;
  }

  List<Map<String, dynamic>> _serverPhaseLines(GoodsDocument doc) {
    final phase = widget.phase == 'receive' ? doc.receive : doc.issue;
    return widget.isEmployee ? phase.empLines : phase.adminLines;
  }

  void _remapLinesFromServer(List<Map<String, dynamic>> server) {
    final used = <int>{};
    final updated = <_GoodsLineEntry>[];
    for (final local in _lines) {
      Map<String, dynamic>? match;
      if (local.id != null) {
        for (final s in server) {
          if (s['id'] == local.id) {
            match = s;
            break;
          }
        }
      }
      if (match == null) {
        for (final s in server) {
          final sid = s['id'] as int?;
          if (sid == null || used.contains(sid)) continue;
          if (s['product_id'] != local.productId) continue;
          if (toGramsInt((s['qty'] as num?)?.toDouble() ?? 0) != toGramsInt(local.qty)) {
            continue;
          }
          match = s;
          break;
        }
      }
      if (match == null) {
        updated.add(local);
        continue;
      }
      final sid = match['id'] as int?;
      if (sid != null) used.add(sid);
      if (sid != null &&
          local.localKey != null &&
          _pendingPhotos.containsKey(local.localKey)) {
        widget.api.putLinePhoto(sid, _pendingPhotos[local.localKey!]!);
        _pendingPhotos.remove(local.localKey);
      }
      updated.add(
        _GoodsLineEntry(
          id: sid,
          productId: match['product_id'] as int?,
          productName: '${match['product_name'] ?? local.productName}',
          qty: (match['qty'] as num?)?.toDouble() ?? local.qty,
          hasPhoto: match['has_photo'] == true || local.hasPhoto,
          writeDate: '${match['write_date'] ?? ''}',
        ),
      );
    }
    _lines = updated;
    _initialSnapshot = updated.map((e) => e.copy()).toList();
  }

  Future<bool> _pushLinesToServer() async {
    if (_lines.isEmpty) return true;
    setState(() => _saving = true);
    try {
      final Map<String, dynamic> raw;
      if (widget.isEmployee) {
        raw = await widget.api.saveEmp(
          issueId: widget.issueId,
          phase: widget.phase,
          lines: _payloadLines(),
        );
      } else {
        raw = await widget.api.saveAdmin(
          issueId: widget.issueId,
          phase: widget.phase,
          lines: _payloadLines(),
        );
      }
      if (!mounted) return false;
      final doc = GoodsDocument.fromJson(raw);
      setState(() => _remapLinesFromServer(_serverPhaseLines(doc)));
      return true;
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.message.trim().isEmpty ? _submitErrorHint : e.message,
            ),
            duration: const Duration(seconds: 6),
          ),
        );
      }
      return false;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Ошибка отправки: $e')),
        );
      }
      return false;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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

  Future<bool> _prepareForSend() async {
    if (_isEditing && _formDirty && _isDraftValid) {
      final save = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Сохранить строку?'),
          content: Text(
            'В строке ${_editIndex! + 1} есть несохранённые изменения. '
            'Сохранить перед отправкой?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Сохранить')),
          ],
        ),
      );
      if (save != true) return false;
      if (!await _saveEditedLine()) return false;
    } else if (!_isEditing && _isDraftValid) {
      final add = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Добавить строку?'),
          content: Text(
            'Текущая строка заполнена, но не добавлена в список. '
            'Добавить перед $_persistBeforeHint?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Добавить')),
          ],
        ),
      );
      if (add != true) return false;
      if (!await _addLine(stayOnNew: true)) return false;
    } else if (_hasDraftInput && !_isDraftValid) {
      final cont = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Неполная строка'),
          content: const Text(
            'Текущая строка заполнена не полностью и не будет отправлена. Продолжить?',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Продолжить')),
          ],
        ),
      );
      if (cont != true) return false;
    }
    return true;
  }

  Future<void> _persist() async {
    if (_saving) return;
    if (!await _prepareForSend()) return;
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Добавьте хотя бы одну строку в список')),
      );
      return;
    }

    final ok = await _pushLinesToServer();
    if (!ok || !mounted) return;
    if (widget.embedded) {
      await widget.onSaved?.call();
    } else {
      Navigator.pop(context, true);
    }
  }

  Future<void> _goPrev() async {
    final index = _editIndex;
    if (index == null || index <= 0) return;
    if (!await _ensureCanLeaveForm()) return;
    await _startEdit(index - 1);
  }

  Future<void> _goNext() async {
    final index = _editIndex;
    if (index == null || index >= _lines.length - 1) return;
    if (!await _ensureCanLeaveForm()) return;
    await _startEdit(index + 1);
  }

  void _openSummary() async {
    final rows = _confirmedRows();
    if (rows.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('В списке пока нет строк')),
      );
      return;
    }
    final selected = await GoodsLinesSummaryScreen.open(
      context,
      title: widget.phaseTitle,
      rows: rows,
      totalGrams: _listTotalGramsInt,
      selectedIndex: _editIndex,
      selectable: true,
    );
    if (selected != null && mounted) {
      await _startEdit(selected);
    }
  }

  Future<void> _handleBack() async {
    if (_hasUnsavedChanges || (_formDirty && _hasDraftInput)) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Есть несохранённые строки'),
          content: Text(
            'Подтверждённые строки уже уходят на сервер сразу. '
            'Сейчас в форме есть незафиксированные правки — '
            'они пропадут, если не нажать $_persistButtonQuote.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Остаться')),
            TextButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Выйти')),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }
    if (widget.onPop != null) {
      widget.onPop!();
    } else {
      Navigator.maybePop(context);
    }
  }

  Widget _totalBar(BuildContext context) {
    final theme = Theme.of(context);
    final draftGrams = (!_isEditing && _hasDraftInput && _currentQty > 0)
        ? toGramsInt(_currentQty)
        : 0;
    return Material(
      color: theme.colorScheme.primaryContainer,
      child: InkWell(
        onTap: _openSummary,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'В списке: ${gramsInt.format(_listTotalGramsInt)} г · ${_lines.length} поз.',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (draftGrams > 0)
                    Text(
                      '+${gramsInt.format(draftGrams)}',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              GoodsPositionHintBar(progress: _positionProgress),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmLine() async {
    if (_saving) return;
    final ok = _isEditing ? await _saveEditedLine() : await _addLine();
    if (!ok || !mounted) return;
    // Live: строка сразу на сервере — вторая сторона видит в таблице.
    final pushed = await _pushLinesToServer();
    if (pushed && mounted) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Строка на сервере'),
          duration: Duration(milliseconds: 900),
        ),
      );
    }
  }

  void _onPhotoChanged(Uint8List? bytes) {
    setState(() {
      _photoBytes = bytes;
      _formDirty = true;
      if (bytes != null) {
        _photoFilename = 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
        _localKey ??= 'local_${DateTime.now().millisecondsSinceEpoch}';
      } else {
        _photoFilename = null;
      }
    });
  }

  Widget _employeeFormFields() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ProductNomenclatureField(
            controller: _nameCtrl,
            label: 'Наименование',
            catalogReady: _catalogReady,
            onProductSelected: (item) {
              setState(() {
                _productId = item.id;
                _nameCtrl.text = item.display;
                _formDirty = true;
              });
            },
            onTextChanged: (_) {
              setState(() {
                _productId = null;
                _formDirty = true;
              });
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
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
            ],
            onChanged: (_) => setState(() => _formDirty = true),
          ),
        ],
      ),
    );
  }

  Widget _employeeCameraArea() {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
        child: Stack(
          fit: StackFit.expand,
          children: [
            GoodsInlineCameraBox(
              key: _cameraKey,
              fill: true,
              showCaptureButton: false,
              photoBytes: _photoBytes,
              onPhotoChanged: _onPhotoChanged,
            ),
            Positioned(
              right: 12,
              bottom: 12,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  FloatingActionButton(
                    heroTag: 'goods_photo',
                    onPressed:
                        _saving ? null : () => _cameraKey.currentState?.takePhoto(),
                    tooltip: 'Фото',
                    child: const Icon(Icons.photo_camera_outlined),
                  ),
                  const SizedBox(height: 12),
                  FloatingActionButton(
                    heroTag: 'goods_confirm',
                    onPressed: _saving ? null : _confirmLine,
                    tooltip: _isEditing ? 'Сохранить' : 'Подтвердить строку',
                    child: const Icon(Icons.check_rounded),
                  ),
                  const SizedBox(height: 12),
                  FloatingActionButton(
                    heroTag: 'goods_new',
                    onPressed: _saving ? null : _tryBeginNewLine,
                    tooltip: 'Новая строка',
                    child: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _directorFormFields() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ProductNomenclatureField(
            controller: _nameCtrl,
            label: 'Наименование',
            catalogReady: _catalogReady,
            onProductSelected: (item) {
              setState(() {
                _productId = item.id;
                _nameCtrl.text = item.display;
                _formDirty = true;
              });
            },
            onTextChanged: (_) {
              setState(() {
                _productId = null;
                _formDirty = true;
              });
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
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
            ],
            onChanged: (_) => setState(() => _formDirty = true),
          ),
        ],
      ),
    );
  }

  Widget _directorTabBar() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      child: SegmentedButton<int>(
        segments: const [
          ButtonSegment(value: 0, label: Text('Склад')),
          ButtonSegment(value: 1, label: Text('Сотрудник · live')),
        ],
        selected: {_directorTab},
        onSelectionChanged: (s) => setState(() => _directorTab = s.first),
      ),
    );
  }

  Widget _directorTableArea(List<GoodsLineSummaryRow> rows) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: GoodsLinesTable(
          rows: rows,
          selectedIndex: _editIndex,
          onRowTap: _startEdit,
          compact: true,
        ),
      ),
    );
  }

  Widget _directorLivePeerArea() {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
            borderRadius: BorderRadius.circular(12),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(11),
            child: GoodsLivePeerPanel(
              api: widget.api,
              issueId: widget.issueId,
              phase: widget.phase,
              viewEmployeeLines: true,
              title: 'Сотрудник',
            ),
          ),
        ),
      ),
    );
  }

  Widget _directorBottomBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Row(
          children: [
            if (_isEditing && _lines.length > 1)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      onPressed: _editIndex == 0 || _saving ? null : _goPrev,
                      icon: const Icon(Icons.chevron_left_rounded),
                    ),
                    IconButton(
                      onPressed: _editIndex == null ||
                              _editIndex! >= _lines.length - 1 ||
                              _saving
                          ? null
                          : _goNext,
                      icon: const Icon(Icons.chevron_right_rounded),
                    ),
                  ],
                ),
              ),
            if (_isEditing && _lines.length > 1) const SizedBox(width: 8),
            Expanded(
              child: FilledButton.icon(
                onPressed: _saving ? null : _confirmLine,
                icon: const Icon(Icons.check_rounded, size: 20),
                label: Text(_isEditing ? 'Сохранить' : 'Подтвердить'),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _saving ? null : _tryBeginNewLine,
              child: const Icon(Icons.add),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _confirmedRows();

    return Scaffold(
      appBar: AppBar(
        leading: widget.embedded
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _saving ? null : _handleBack,
              )
            : null,
        title: Text(
          _appBarTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : _persist,
            child: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(_submitLabel),
          ),
        ],
      ),
      body: Column(
        children: [
          _totalBar(context),
          if (widget.isEmployee) ...[
            _employeeFormFields(),
            _employeeCameraArea(),
          ] else ...[
            _directorTabBar(),
            if (_directorTab == 0) ...[
              _directorFormFields(),
              _directorTableArea(rows),
              _directorBottomBar(),
            ] else
              _directorLivePeerArea(),
          ],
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
    this.writeDate = '',
  });

  factory _GoodsLineEntry.fromMap(Map<String, dynamic> m) {
    return _GoodsLineEntry(
      id: m['id'] as int?,
      productId: m['product_id'] as int?,
      productName: '${m['product_name'] ?? ''}',
      qty: (m['qty'] as num?)?.toDouble() ?? 0,
      hasPhoto: m['has_photo'] == true,
      localKey: m['_local_key']?.toString(),
      writeDate: '${m['write_date'] ?? ''}',
    );
  }

  _GoodsLineEntry copy() => _GoodsLineEntry(
        id: id,
        productId: productId,
        productName: productName,
        qty: qty,
        photoFilename: photoFilename,
        localKey: localKey,
        hasPhoto: hasPhoto,
        writeDate: writeDate,
      );

  int? id;
  int? productId;
  String productName;
  double qty;
  String? photoFilename;
  String? localKey;
  bool hasPhoto;
  String writeDate;
}
