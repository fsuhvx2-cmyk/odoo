import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/goods_document.dart';
import '../../utils/formatters.dart';
import '../../utils/product_name.dart';
import 'goods_lines_summary_screen.dart';
import 'goods_lines_table.dart';

/// Живая таблица «второй стороны»: polling строк и фото по write_date.
class GoodsLivePeerPanel extends StatefulWidget {
  const GoodsLivePeerPanel({
    super.key,
    required this.api,
    required this.issueId,
    required this.phase,
    required this.viewEmployeeLines,
    this.pollInterval = const Duration(milliseconds: 2500),
    this.title,
    this.compact = true,
  });

  final VallheimApi api;
  final int issueId;
  final String phase;

  /// true — показываем строки сотрудника (обычно экран склада).
  final bool viewEmployeeLines;
  final Duration pollInterval;
  final String? title;
  final bool compact;

  @override
  State<GoodsLivePeerPanel> createState() => _GoodsLivePeerPanelState();
}

class _GoodsLivePeerPanelState extends State<GoodsLivePeerPanel> {
  Timer? _timer;
  List<Map<String, dynamic>> _lines = [];
  int _selectedIndex = 0;
  Uint8List? _photoBytes;
  bool _photoLoading = false;
  bool _loading = true;
  String? _error;
  final Map<int, String> _writeDates = {};
  final Map<int, Uint8List> _photoCache = {};

  @override
  void initState() {
    super.initState();
    _refresh(initial: true);
    _timer = Timer.periodic(widget.pollInterval, (_) => _refresh());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  GoodsDocumentPhase? _phaseOf(GoodsDocument doc) =>
      widget.phase == 'receive' ? doc.receive : doc.issue;

  List<Map<String, dynamic>> _peerLines(GoodsDocument doc) {
    final phase = _phaseOf(doc);
    if (phase == null) return [];
    return widget.viewEmployeeLines ? phase.empLines : phase.adminLines;
  }

  String _fingerprint(List<Map<String, dynamic>> lines) {
    return lines
        .map((l) => '${l['id']}|${l['product_id']}|${l['qty']}|${l['has_photo']}|${l['write_date']}')
        .join(';');
  }

  Future<void> _refresh({bool initial = false}) async {
    try {
      final raw = await widget.api.issueGet(widget.issueId);
      if (!mounted) return;
      final doc = GoodsDocument.fromJson(raw);
      final next = _peerLines(doc);
      final changed = _fingerprint(next) != _fingerprint(_lines);
      if (!changed && !initial) return;

      final stalePhotoIds = <int>[];
      for (final line in next) {
        final id = line['id'] as int?;
        if (id == null) continue;
        final wd = '${line['write_date'] ?? ''}';
        final prev = _writeDates[id];
        if (prev != null && prev != wd) {
          stalePhotoIds.add(id);
          _photoCache.remove(id);
          widget.api.invalidateLinePhoto(id);
        }
        _writeDates[id] = wd;
      }

      setState(() {
        _lines = next;
        _loading = false;
        _error = null;
        if (_selectedIndex >= _lines.length) {
          _selectedIndex = _lines.isEmpty ? 0 : _lines.length - 1;
        }
      });

      if (stalePhotoIds.contains(_selectedLineId) || initial || changed) {
        await _loadPhotoForIndex(_selectedIndex);
      }
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  int? get _selectedLineId {
    if (_lines.isEmpty || _selectedIndex < 0 || _selectedIndex >= _lines.length) {
      return null;
    }
    return _lines[_selectedIndex]['id'] as int?;
  }

  Future<void> _loadPhotoForIndex(int index) async {
    if (!widget.viewEmployeeLines) {
      if (mounted) setState(() => _photoBytes = null);
      return;
    }
    if (index < 0 || index >= _lines.length) {
      if (mounted) setState(() => _photoBytes = null);
      return;
    }
    final line = _lines[index];
    final id = line['id'] as int?;
    if (line['has_photo'] != true || id == null) {
      if (mounted) setState(() => _photoBytes = null);
      return;
    }
    if (_photoCache.containsKey(id)) {
      if (mounted) setState(() => _photoBytes = _photoCache[id]);
      return;
    }
    setState(() => _photoLoading = true);
    try {
      final bytes = await widget.api.issueLinePhoto(id);
      if (bytes != null) _photoCache[id] = bytes;
      if (mounted) setState(() => _photoBytes = bytes);
    } finally {
      if (mounted) setState(() => _photoLoading = false);
    }
  }

  Future<void> _selectIndex(int index) async {
    if (index < 0 || index >= _lines.length) return;
    setState(() => _selectedIndex = index);
    await _loadPhotoForIndex(index);
  }

  List<GoodsLineSummaryRow> get _rows {
    return _lines
        .map(
          (l) => GoodsLineSummaryRow(
            name: plainProductName(
              '${l['product_name'] ?? ''}',
              productId: l['product_id'] as int?,
            ),
            grams: toGramsInt((l['qty'] as num?)?.toDouble() ?? 0),
          ),
        )
        .toList();
  }

  int get _totalGrams =>
      _lines.fold<int>(0, (s, l) => s + toGramsInt((l['qty'] as num?)?.toDouble() ?? 0));

  String get _titleText {
    final base = widget.title ??
        (widget.viewEmployeeLines ? 'Сотрудник' : 'Склад');
    return '$base · live · ${gramsInt.format(_totalGrams)} г · ${_lines.length} поз.';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_loading && _lines.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _lines.isEmpty) {
      return Center(child: Text(_error!, textAlign: TextAlign.center));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: theme.colorScheme.secondaryContainer,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              children: [
                Icon(Icons.sync_rounded, size: 18, color: theme.colorScheme.onSecondaryContainer),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _titleText,
                    style: theme.textTheme.labelLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Обновить',
                  onPressed: () => _refresh(initial: true),
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                ),
              ],
            ),
          ),
        ),
        if (widget.viewEmployeeLines)
          Expanded(
            flex: 2,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(9),
                  child: _photoLoading
                      ? const Center(child: CircularProgressIndicator())
                      : _photoBytes != null
                          ? InteractiveViewer(
                              child: Center(
                                child: Image.memory(_photoBytes!, fit: BoxFit.contain),
                              ),
                            )
                          : Center(
                              child: Icon(
                                Icons.photo_camera_outlined,
                                size: 40,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                ),
              ),
            ),
          ),
        Expanded(
          flex: 3,
          child: GoodsLinesTable(
            rows: _rows,
            selectedIndex: _lines.isEmpty ? null : _selectedIndex,
            onRowTap: _selectIndex,
            compact: widget.compact,
          ),
        ),
      ],
    );
  }
}
