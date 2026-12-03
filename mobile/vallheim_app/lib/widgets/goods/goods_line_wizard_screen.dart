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
import 'goods_line_photo_viewer.dart';
import 'goods_live_match.dart';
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

class _GoodsLineWizardScreenState extends State<GoodsLineWizardScreen>
    with WidgetsBindingObserver {
  late List<_GoodsLineEntry> _lines;
  late List<_GoodsLineEntry> _initialSnapshot;
  late Map<String, Uint8List> _pendingPhotos;

  /// null — новая строка; иначе редактирование строки списка.
  int? _editIndex;
  bool _saving = false;
  bool _catalogReady = false;
  bool _formDirty = false;

  final _nameCtrl = TextEditingController();
  final _qtyCtrl = TextEditingController();
  int? _productId;
  Uint8List? _photoBytes;
  String? _photoFilename;
  String? _localKey;
  final _cameraKey = GlobalKey<GoodsInlineCameraBoxState>();

  /// Live-строки второй стороны (сотрудник ↔ склад).
  List<Map<String, dynamic>> _peerLines = [];
  bool _matchOk = false;
  List<Map<String, dynamic>> _matchRows = [];
  String _docState = 'draft';
  bool _matching = false;
  /// Пока идёт push — новые confirm/фото ставим в очередь, не теряем.
  bool _pushQueued = false;
  bool _confirming = false;
  Timer? _photoHotSaveTimer;
  Timer? _peerPollTimer;

  /// Ввод открыт, пока документ в черновике. Сверка/закрытие — только вручную.
  bool get _editable {
    if (widget.phase == 'receive') return _docState == 'return_draft';
    return _docState == 'draft';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Та же Map, что у родителя — фото не теряются при dispose wizard.
    _pendingPhotos = widget.pendingPhotos;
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
    _peerPollTimer = Timer.periodic(const Duration(milliseconds: 2000), (_) {
      unawaited(_pollPeerAndMaybeMatch());
    });
    unawaited(_pollPeerAndMaybeMatch());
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
    WidgetsBinding.instance.removeObserver(this);
    _photoHotSaveTimer?.cancel();
    _peerPollTimer?.cancel();
    _nameCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Остановка/сворачивание Flutter (и рестарт Odoo с потерей сети):
    // успеть слить подтверждённые строки и валидный черновик на сервер.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(_flushOnAppPause());
    }
  }

  Future<void> _flushOnAppPause() async {
    if (!mounted || !_editable) return;
    _photoHotSaveTimer?.cancel();
    if (_formDirty && _hasDraftInput && _isDraftValid && !_confirming) {
      await _confirmLine();
      return;
    }
    if (_saving || _pushQueued || _hasUnsavedChanges) {
      await _flushLinesToServer();
    }
  }

  void _markDirty() {
    // Не отменяем photo hot-save: иначе правка имени/веса сбрасывает автосохранение фото.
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

  String get _submitLabel => 'Закрыть';

  String get _submitErrorHint => _isReceive
      ? 'Не удалось сохранить приёмку'
      : 'Не удалось сохранить отпуск';

  String get _persistBeforeHint => 'закрытием';

  String get _persistButtonQuote => 'галочку';

  GoodsLiveMatch get _liveMatch {
    final own = _lines
        .map((e) => (id: e.id, productId: e.productId, qty: e.qty))
        .toList();
    return GoodsLiveMatch.computeEntries(own: own, peer: _peerLines);
  }

  List<GoodsLineSummaryRow> _confirmedRows() {
    final live = _liveMatch;
    final comparing = _peerLines.isNotEmpty || _matchRows.isNotEmpty || _matchOk;
    final matchedRows = <GoodsLineSummaryRow>[];
    final unmatchedRows = <GoodsLineSummaryRow>[];

    for (var i = 0; i < _lines.length; i++) {
      final e = _lines[i];
      final matched = live.ownMatched[i] || _matchOk;
      final peerId = live.peerLineIdByOwnIndex[i];
      final row = GoodsLineSummaryRow(
        name: plainProductName(e.productName, productId: e.productId),
        grams: toGramsInt(e.qty),
        productId: e.productId,
        matched: matched,
        unmatched: comparing && !matched,
        note: comparing && !matched
            ? (widget.isEmployee ? 'нет у склада' : 'нет у сотрудника')
            : null,
        photoLineId: widget.isEmployee ? e.id : (peerId ?? e.id),
        empLineId: peerId,
        ownIndex: i,
      );
      if (matched || !comparing) {
        matchedRows.add(row);
      } else {
        unmatchedRows.add(row);
      }
    }

    // Лишние строки второй стороны — красным снизу.
    if (comparing) {
      for (var j = 0; j < _peerLines.length; j++) {
        if (live.peerMatched[j]) continue;
        final p = _peerLines[j];
        unmatchedRows.add(
          GoodsLineSummaryRow(
            name: plainProductName(
              '${p['product_name'] ?? ''}',
              productId: p['product_id'] as int?,
            ),
            grams: toGramsInt((p['qty'] as num?)?.toDouble() ?? 0),
            productId: p['product_id'] as int?,
            unmatched: true,
            note: widget.isEmployee ? 'нет у меня' : 'нет у склада',
            photoLineId: p['id'] as int?,
            empLineId: widget.isEmployee ? null : p['id'] as int?,
          ),
        );
      }
    }

    // Серверные расхождения (если live ещё не покрыл).
    if (!_matchOk && _matchRows.isNotEmpty) {
      for (final row in _matchRows) {
        if ('${row['status']}' == 'ok') continue;
        unmatchedRows.add(_unmatchedSummaryRow(row));
      }
    }

    return [...matchedRows, ...unmatchedRows];
  }

  GoodsLineSummaryRow _unmatchedSummaryRow(Map<String, dynamic> row) {
    final name = plainProductName(
      '${row['product_name'] ?? ''}',
      productId: row['product_id'] as int?,
    );
    final status = '${row['status']}';
    final adminG = toGramsInt((row['qty_admin'] as num?)?.toDouble() ?? 0);
    final empG = toGramsInt((row['qty_employee'] as num?)?.toDouble() ?? 0);
    return switch (status) {
      'missing' => GoodsLineSummaryRow(
          name: name,
          grams: adminG,
          unmatched: true,
          note: 'нет у сотрудника',
          productId: row['product_id'] as int?,
          matchStatus: status,
          adminGrams: adminG,
          empGrams: empG,
        ),
      'extra' => GoodsLineSummaryRow(
          name: name,
          grams: empG,
          unmatched: true,
          note: 'нет у склада',
          productId: row['product_id'] as int?,
          matchStatus: status,
          adminGrams: adminG,
          empGrams: empG,
        ),
      _ => GoodsLineSummaryRow(
          name: name,
          grams: empG != 0 ? empG : adminG,
          unmatched: true,
          note: 'склад ${gramsInt.format(adminG)} г ≠ ${gramsInt.format(empG)} г',
          productId: row['product_id'] as int?,
          matchStatus: status,
          adminGrams: adminG,
          empGrams: empG,
        ),
    };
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

  Future<void> _openPhotoViewer({int? ownIndex, GoodsLineSummaryRow? single}) async {
    if (single != null && single.ownIndex == null) {
      if (!mounted) return;
      await GoodsLinePhotoViewer.open(
        context,
        items: [
          GoodsLinePhotoItem(
            name: single.name,
            grams: single.grams,
            photoLineId: single.photoLineId ?? single.empLineId,
            matched: false,
          ),
        ],
        initialIndex: 0,
        api: widget.api,
      );
      return;
    }

    if (_lines.isEmpty) return;
    final live = _liveMatch;
    final items = <GoodsLinePhotoItem>[];
    for (var i = 0; i < _lines.length; i++) {
      final e = _lines[i];
      Uint8List? local;
      if (e.localKey != null) local = _pendingPhotos[e.localKey!];
      final peerId = live.peerLineIdByOwnIndex[i];
      items.add(
        GoodsLinePhotoItem(
          name: plainProductName(e.productName, productId: e.productId),
          grams: toGramsInt(e.qty),
          photoLineId: widget.isEmployee ? e.id : (peerId ?? e.id),
          localPhoto: widget.isEmployee ? local : null,
          matched: live.ownMatched[i] || _matchOk,
        ),
      );
    }
    if (!mounted) return;
    await GoodsLinePhotoViewer.open(
      context,
      items: items,
      initialIndex: (ownIndex ?? 0).clamp(0, items.length - 1),
      api: widget.api,
    );
  }

  Future<void> _onRowTap(int index) async {
    final rows = _confirmedRows();
    if (index < 0 || index >= rows.length) return;
    final row = rows[index];
    if (row.ownIndex == null) {
      await _openPhotoViewer(single: row);
      return;
    }
    await _openPhotoViewer(ownIndex: row.ownIndex);
  }

  Future<void> _startEdit(int index) async {
    final rows = _confirmedRows();
    if (index < 0 || index >= rows.length) return;
    final ownIdx = rows[index].ownIndex;
    if (ownIdx == null || ownIdx >= _lines.length) return;
    if (!_editable) return;
    if (_editIndex == ownIdx) return;
    if (!await _ensureCanLeaveForm()) return;
    if (!mounted) return;
    setState(() => _editIndex = ownIdx);
    _loadLineIntoForm(_lines[ownIdx]);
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
      final hasPhoto = match['has_photo'] == true || local.hasPhoto;
      if (sid != null &&
          local.localKey != null &&
          _pendingPhotos.containsKey(local.localKey)) {
        // Кэш превью на клиенте; на сервер фото уже ушло в payload (если было).
        widget.api.putLinePhoto(sid, _pendingPhotos[local.localKey!]!);
        // Байт не дропаем, пока сервер не подтвердил has_photo.
        if (match['has_photo'] == true) {
          _pendingPhotos.remove(local.localKey);
        }
      }
      updated.add(
        _GoodsLineEntry(
          id: sid,
          productId: match['product_id'] as int?,
          productName: '${match['product_name'] ?? local.productName}',
          qty: (match['qty'] as num?)?.toDouble() ?? local.qty,
          hasPhoto: hasPhoto,
          writeDate: '${match['write_date'] ?? ''}',
          localKey: match['has_photo'] == true ? null : local.localKey,
          photoFilename: local.photoFilename,
        ),
      );
    }
    _lines = updated;
    _initialSnapshot = updated.map((e) => e.copy()).toList();
  }

  Future<bool> _pushLinesToServer() async {
    if (_lines.isEmpty) return true;
    if (_saving) {
      _pushQueued = true;
      return false;
    }
    setState(() => _saving = true);
    var ok = false;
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
      setState(() {
        _remapLinesFromServer(_serverPhaseLines(doc));
        _applyPhaseMatch(doc);
      });
      ok = true;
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
      final queued = _pushQueued;
      if (queued && mounted && _editable) {
        _pushQueued = false;
        if (ok) {
          unawaited(_pushLinesToServer());
        } else {
          // Не теряем очередь при ошибке — повтор с backoff.
          _pushQueued = true;
          unawaited(Future<void>.delayed(const Duration(milliseconds: 800), () {
            if (mounted && _editable && _pushQueued) {
              unawaited(_pushLinesToServer());
            }
          }));
        }
      }
    }
  }

  /// Дождаться текущего push и отправить всё несохранённое.
  Future<bool> _flushLinesToServer() async {
    for (var i = 0; i < 60 && _saving; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!mounted) return false;
    if (_lines.isEmpty) return true;
    if (!_hasUnsavedChanges && !_pushQueued) return true;
    _pushQueued = false;
    final ok = await _pushLinesToServer();
    if (!ok) return false;
    for (var i = 0; i < 30 && (_saving || _pushQueued); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return !_hasUnsavedChanges && !_pushQueued && !_saving;
  }

  void _applyPhaseMatch(GoodsDocument doc) {
    final phase = widget.phase == 'receive' ? doc.receive : doc.issue;
    _matchOk = phase.matchOk;
    _matchRows = [...phase.match];
    _docState = doc.state;
    // Вторая сторона для live-зелёного.
    _peerLines = widget.isEmployee
        ? [...phase.adminLines]
        : [...phase.empLines];
  }

  bool _leavesDraft(String nextState) {
    if (widget.phase == 'issue') {
      return _docState == 'draft' && nextState != 'draft';
    }
    return _docState == 'return_draft' && nextState != 'return_draft';
  }

  /// Серверная сверка — только по явной кнопке директора/склада.
  Future<void> _runMatchNow() async {
    if (widget.isEmployee || _matching || !_editable) return;
    if (_lines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Сначала внесите свои строки')),
      );
      return;
    }
    if (_peerLines.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Ждём строки второй стороны')),
      );
      return;
    }
    // Сначала все локальные строки на сервер — иначе сверка/review их сотрёт.
    if (!await _flushLinesToServer()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось сохранить строки перед сверкой')),
        );
      }
      return;
    }
    if (!mounted || !_editable) return;
    setState(() => _matching = true);
    try {
      final Map<String, dynamic> raw;
      if (widget.phase == 'receive') {
        raw = await widget.api.receiveMatch(widget.issueId);
      } else {
        raw = await widget.api.issueMatch(widget.issueId);
      }
      if (!mounted) return;
      final updated = GoodsDocument.fromJson(raw);
      setState(() => _applyPhaseMatch(updated));
      final phase = widget.phase == 'receive' ? updated.receive : updated.issue;
      if (!phase.matchOk) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Есть расхождения — красные строки снизу')),
        );
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              widget.phase == 'receive' ? 'Приёмка сверена' : 'Отпуск сверен',
            ),
          ),
        );
        if (widget.embedded && widget.onSaved != null) {
          await widget.onSaved!.call();
          return;
        }
      }
    } on ApiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Сверка не удалась: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _matching = false);
    }
  }

  Future<void> _pollPeerAndMaybeMatch() async {
    if (_saving || _matching || _confirming) return;
    try {
      final raw = await widget.api.issueGet(widget.issueId);
      if (!mounted) return;
      final doc = GoodsDocument.fromJson(raw);
      final phase = widget.phase == 'receive' ? doc.receive : doc.issue;
      final peer = widget.isEmployee ? phase.adminLines : phase.empLines;
      final prevFp = _peerLines
          .map((l) => '${l['id']}|${l['product_id']}|${l['qty']}|${l['write_date']}')
          .join(';');
      final nextFp = peer
          .map((l) => '${l['id']}|${l['product_id']}|${l['qty']}|${l['write_date']}')
          .join(';');
      final stateChanged = doc.state != _docState;
      final matchChanged = phase.matchOk != _matchOk;
      if (!(prevFp != nextFp || matchChanged || stateChanged || phase.match.isNotEmpty)) {
        return;
      }
      // Перед уходом из черновика — слить локальные строки/фото, пока ещё можно писать.
      final leaving = _leavesDraft(doc.state);
      if (leaving && widget.isEmployee) {
        await _flushLinesToServer();
        if (!mounted) return;
      }
      setState(() => _applyPhaseMatch(doc));
      if (leaving &&
          widget.isEmployee &&
          widget.embedded &&
          widget.onSaved != null) {
        await widget.onSaved!.call();
      }
    } catch (_) {}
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
    if (_formDirty && _hasDraftInput && _isDraftValid) {
      if (!await _prepareForSend()) return;
    }
    if (_lines.isNotEmpty) {
      final ok = await _flushLinesToServer();
      if (!ok || !mounted) return;
    }
    if (!mounted) return;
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

  Future<void> _leaveScreen() async {
    if (widget.onPop != null) {
      widget.onPop!();
    } else {
      Navigator.maybePop(context);
    }
  }

  Future<void> _handleBack() async {
    // Назад внутри приложения: валидный черновик уходит на сервер сам.
    _photoHotSaveTimer?.cancel();
    if (_editable && _formDirty && _hasDraftInput && _isDraftValid) {
      await _confirmLine();
      if (!mounted) return;
    } else if (_editable && _formDirty && _hasDraftInput) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Черновик в форме'),
          content: const Text(
            'Строка заполнена не полностью и не будет сохранена. Выйти?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Остаться'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Выйти'),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
    }

    if (_saving || _pushQueued || _hasUnsavedChanges) {
      final ok = await _flushLinesToServer();
      if (!ok && mounted) {
        final leave = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Не сохранено на сервер'),
            content: const Text(
              'Строки или фото ещё не ушли на сервер. '
              'Выйти и потерять несохранённое?',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Остаться'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Выйти'),
              ),
            ],
          ),
        );
        if (leave != true || !mounted) return;
      }
    }
    await _leaveScreen();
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
    if (!_editable || _confirming) return;
    _confirming = true;
    _photoHotSaveTimer?.cancel();
    try {
      // Сначала фиксируем строку локально, даже если push ещё идёт —
      // очередь в _pushLinesToServer отправит уже полный список.
      final ok = _isEditing ? await _saveEditedLine() : await _addLine();
      if (!ok || !mounted) return;
      // Live: строка сразу на сервере — вторая сторона видит в таблице.
      // Без SnackBar: на web он дергает Scaffold и сбрасывает HtmlElementView камеры.
      await _pushLinesToServer();
    } finally {
      _confirming = false;
    }
  }

  void _onPhotoChanged(Uint8List? bytes) {
    _photoHotSaveTimer?.cancel();
    setState(() {
      _photoBytes = bytes;
      _formDirty = true;
      if (bytes != null) {
        _photoFilename = 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg';
        _localKey ??= 'local_${DateTime.now().millisecondsSinceEpoch}';
        // Сразу в shared pending — не только после галочки (меньше потерь при kill).
        _pendingPhotos[_localKey!] = bytes;
      } else {
        if (_localKey != null) _pendingPhotos.remove(_localKey);
        _photoFilename = null;
      }
    });
    if (bytes == null || !widget.isEmployee) return;
    // Горячее сохранение: фото + валидная строка → сразу на сервер.
    _photoHotSaveTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || !_editable) return;
      if (!_isDraftValid) return;
      unawaited(_confirmLine());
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
            keyboardType: const TextInputType.numberWithOptions(
              decimal: false,
              signed: false,
            ),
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
            Positioned.fill(
              child: GoodsInlineCameraBox(
                key: _cameraKey,
                fill: true,
                showCaptureButton: false,
                photoBytes: _photoBytes,
                onPhotoChanged: _onPhotoChanged,
              ),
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
            keyboardType: const TextInputType.numberWithOptions(
              decimal: false,
              signed: false,
            ),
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

  Widget _linesTableArea(List<GoodsLineSummaryRow> rows, {int flex = 1}) {
    final selectedDisplay = _editIndex == null
        ? null
        : rows.indexWhere((r) => r.ownIndex == _editIndex);
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        child: GoodsLinesTable(
          rows: rows,
          selectedIndex: selectedDisplay != null && selectedDisplay >= 0
              ? selectedDisplay
              : null,
          onRowTap: _onRowTap,
          onRowLongPress: _editable ? _startEdit : null,
          compact: true,
        ),
      ),
    );
  }

  Widget _directorBottomBar() {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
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
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: _saving || _matching ? null : _runMatchNow,
                icon: _matching
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.fact_check_outlined, size: 20),
                label: Text(
                  widget.phase == 'receive' ? 'Сверить приёмку' : 'Сверить отпуск',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rows = _confirmedRows();
    final live = _liveMatch;
    final matchedCount = live.ownMatched.where((m) => m).length;
    final posted = !_editable;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _handleBack();
      },
      child: Scaffold(
      appBar: AppBar(
        leading: widget.embedded
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _saving || _matching ? null : _handleBack,
              )
            : null,
        title: Text(
          _appBarTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (_matching)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: Center(
                child: SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ),
            ),
          // Embedded: выход только стрелкой назад (без дубля «Закрыть»).
          if (!widget.embedded)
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
          if (_lines.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  posted
                      ? 'Проведено · ${_lines.length} поз.'
                      : 'Совпало $matchedCount / ${_lines.length}',
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                        color: posted || matchedCount == _lines.length
                            ? Colors.green.shade800
                            : Theme.of(context).colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                ),
              ),
            ),
          if (widget.isEmployee) ...[
            if (_editable) ...[
              _employeeFormFields(),
              _employeeCameraArea(),
            ] else
              Expanded(
                child: Center(
                  child: Text('Отпуск проведён · ${_lines.length} поз.'),
                ),
              ),
          ] else ...[
            if (_editable) _directorFormFields(),
            _linesTableArea(rows, flex: 3),
            if (_editable) _directorBottomBar(),
          ],
        ],
      ),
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
