import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/goods_document.dart';
import '../../utils/formatters.dart';
import '../../utils/product_name.dart';
import 'goods_line_photo_viewer.dart';
import 'goods_live_match.dart';
import 'goods_lines_summary_screen.dart';
import 'goods_lines_table.dart';

/// Просмотр отправленного отпуска/приёмки: фото строки сверху, таблица снизу.
/// Директор видит красные строки сверки и может их открыть; сверка гоняется автоматом.
class GoodsPhaseReviewScreen extends StatefulWidget {
  const GoodsPhaseReviewScreen({
    super.key,
    required this.api,
    required this.issueId,
    required this.phase,
    required this.phaseTitle,
    required this.isEmployee,
    this.eventName,
    this.onEdit,
    this.onRefresh,
    this.showMatch = false,
    this.matchLabel,
    this.matchOk = false,
    this.onMatch,
    this.autoMatch = false,
    this.onPop,
    this.embedded = false,
  });

  final VallheimApi api;
  final int issueId;
  final String phase;
  final String phaseTitle;
  final bool isEmployee;
  final String? eventName;
  final VoidCallback? onEdit;
  final Future<void> Function()? onRefresh;
  final bool showMatch;
  final String? matchLabel;
  final bool matchOk;
  final Future<void> Function()? onMatch;
  /// Автосверка при появлении/смене строк обеих сторон (только склад/директор).
  final bool autoMatch;
  final VoidCallback? onPop;
  final bool embedded;

  @override
  State<GoodsPhaseReviewScreen> createState() => _GoodsPhaseReviewScreenState();
}

class _GoodsPhaseReviewScreenState extends State<GoodsPhaseReviewScreen> {
  GoodsDocument? _doc;
  bool _loading = true;
  int _selectedIndex = 0;
  Uint8List? _photoBytes;
  bool _photoLoading = false;
  bool _matchBusy = false;
  final Map<int, Uint8List> _photoCache = {};
  final Map<int, String> _empWriteDates = {};
  Timer? _pollTimer;
  String? _lastAutoMatchFp;

  @override
  void initState() {
    super.initState();
    _load();
    _pollTimer = Timer.periodic(const Duration(milliseconds: 2500), (_) {
      if (!_matchBusy) unawaited(_load(quiet: true));
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  String _linesFingerprint(GoodsDocument doc) {
    final phase = widget.phase == 'receive' ? doc.receive : doc.issue;
    final own = widget.isEmployee ? phase.empLines : phase.adminLines;
    final peer = widget.isEmployee ? phase.adminLines : phase.empLines;
    String pack(List<Map<String, dynamic>> lines) => lines
        .map((l) => '${l['id']}|${l['product_id']}|${l['qty']}|${l['has_photo']}|${l['write_date']}')
        .join(';');
    return '${pack(own)}#${pack(peer)}#${phase.matchOk}';
  }

  Future<void> _load({bool quiet = false}) async {
    if (!quiet) setState(() => _loading = true);
    try {
      final raw = await widget.api.issueGet(widget.issueId);
      if (!mounted) return;
      final next = GoodsDocument.fromJson(raw);
      if (quiet && _doc != null && _linesFingerprint(next) == _linesFingerprint(_doc!)) {
        return;
      }
      final prevEmp = _doc == null
          ? <Map<String, dynamic>>[]
          : ((widget.phase == 'receive' ? _doc!.receive : _doc!.issue).empLines);
      setState(() {
        _doc = next;
        _loading = false;
      });
      _invalidateStaleEmpPhotos(
        prevEmp,
        (widget.phase == 'receive' ? next.receive : next.issue).empLines,
      );
      await _loadSelectionVisual();
      unawaited(_maybeAutoMatch(next));
    } on ApiException catch (e) {
      if (!mounted) return;
      if (!quiet) {
        setState(() => _loading = false);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (_) {
      if (!mounted) return;
      if (!quiet) setState(() => _loading = false);
    }
  }

  Future<void> _maybeAutoMatch(GoodsDocument doc) async {
    if (!widget.autoMatch || widget.isEmployee || widget.onMatch == null) return;
    if (_matchBusy) return;
    final phase = widget.phase == 'receive' ? doc.receive : doc.issue;
    if (phase.matchOk) return;
    if (phase.empLines.isEmpty || phase.adminLines.isEmpty) return;
    final fp = _linesFingerprint(doc);
    if (fp == _lastAutoMatchFp) return;
    _lastAutoMatchFp = fp;
    await _runMatch(quiet: true);
  }

  void _invalidateStaleEmpPhotos(
    List<Map<String, dynamic>> prev,
    List<Map<String, dynamic>> next,
  ) {
    final prevMap = {
      for (final l in prev)
        if (l['id'] is int) l['id'] as int: '${l['write_date'] ?? ''}',
    };
    for (final l in next) {
      final id = l['id'];
      if (id is! int) continue;
      final wd = '${l['write_date'] ?? ''}';
      final old = prevMap[id] ?? _empWriteDates[id];
      if (old != null && old != wd) {
        _photoCache.remove(id);
        widget.api.invalidateLinePhoto(id);
      }
      _empWriteDates[id] = wd;
    }
  }

  GoodsDocumentPhase? get _phaseData {
    final d = _doc;
    if (d == null) return null;
    return widget.phase == 'receive' ? d.receive : d.issue;
  }

  List<Map<String, dynamic>> get _ownLines {
    final phase = _phaseData;
    if (phase == null) return [];
    return widget.isEmployee ? phase.empLines : phase.adminLines;
  }

  List<Map<String, dynamic>> get _empLines => _phaseData?.empLines ?? [];

  int? _empLineIdForMatch(Map<String, dynamic> row) {
    final productId = row['product_id'];
    final empG = toGramsInt((row['qty_employee'] as num?)?.toDouble() ?? 0);
    final status = '${row['status']}';
    for (final emp in _empLines) {
      if (emp['product_id'] != productId) continue;
      final g = toGramsInt((emp['qty'] as num?)?.toDouble() ?? 0);
      if (status == 'extra' || status == 'mismatch' || empG == 0 || g == empG) {
        if (empG == 0 || g == empG || status == 'extra') {
          return emp['id'] as int?;
        }
      }
    }
    // fallback: first emp line with same product
    for (final emp in _empLines) {
      if (emp['product_id'] == productId) return emp['id'] as int?;
    }
    return null;
  }

  List<GoodsLineSummaryRow> get _rows {
    final phase = _phaseData;
    final peer = widget.isEmployee
        ? (phase?.adminLines ?? [])
        : (phase?.empLines ?? []);
    final live = GoodsLiveMatch.compute(own: _ownLines, peer: peer);
    final comparing = peer.isNotEmpty || (phase?.match.isNotEmpty ?? false) || (phase?.matchOk ?? false);
    final matchedRows = <GoodsLineSummaryRow>[];
    final unmatchedRows = <GoodsLineSummaryRow>[];

    for (var i = 0; i < _ownLines.length; i++) {
      final l = _ownLines[i];
      final peerId = live.peerLineIdByOwnIndex[i];
      final matched = live.ownMatched[i] || (phase?.matchOk ?? false);
      final row = GoodsLineSummaryRow(
        name: plainProductName(
          '${l['product_name'] ?? ''}',
          productId: l['product_id'] as int?,
        ),
        grams: toGramsInt((l['qty'] as num?)?.toDouble() ?? 0),
        productId: l['product_id'] as int?,
        matched: matched,
        unmatched: comparing && !matched,
        note: comparing && !matched
            ? (widget.isEmployee ? 'нет у склада' : 'нет у сотрудника')
            : null,
        empLineId: peerId,
        photoLineId: widget.isEmployee ? l['id'] as int? : peerId,
        ownIndex: i,
      );
      if (matched || !comparing) {
        matchedRows.add(row);
      } else {
        unmatchedRows.add(row);
      }
    }

    if (comparing) {
      for (var j = 0; j < peer.length; j++) {
        if (live.peerMatched[j]) continue;
        final p = peer[j];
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

    if (phase != null && !phase.matchOk && phase.match.isNotEmpty) {
      for (final row in phase.match) {
        if ('${row['status']}' == 'ok') continue;
        unmatchedRows.add(_unmatchedRow(row));
      }
    }
    return [...matchedRows, ...unmatchedRows];
  }

  GoodsLineSummaryRow _unmatchedRow(Map<String, dynamic> row) {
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
          empLineId: _empLineIdForMatch(row),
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
          empLineId: _empLineIdForMatch(row),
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
          empLineId: _empLineIdForMatch(row),
        ),
    };
  }

  int get _totalGramsInt =>
      _ownLines.fold<int>(0, (s, l) => s + toGramsInt((l['qty'] as num?)?.toDouble() ?? 0));

  Map<String, dynamic>? _empLineForAdminIndex(int index) {
    final used = <int>{};
    Map<String, dynamic>? found;
    for (var i = 0; i < _ownLines.length && i <= index; i++) {
      final line = _ownLines[i];
      final productId = line['product_id'] as int?;
      final qty = toGramsInt((line['qty'] as num?)?.toDouble() ?? 0);
      Map<String, dynamic>? match;
      for (final emp in _empLines) {
        final id = emp['id'] as int?;
        if (id != null && used.contains(id)) continue;
        if (emp['product_id'] != productId) continue;
        if (toGramsInt((emp['qty'] as num?)?.toDouble() ?? 0) != qty) continue;
        match = emp;
        if (id != null) used.add(id);
        break;
      }
      if (i == index) found = match;
    }
    return found;
  }

  Future<void> _loadSelectionVisual() async {
    final rows = _rows;
    if (rows.isEmpty) {
      if (mounted) setState(() => _photoBytes = null);
      return;
    }
    if (_selectedIndex >= rows.length) {
      _selectedIndex = rows.length - 1;
    }
    await _loadVisualForRow(rows[_selectedIndex], _selectedIndex);
  }

  Future<void> _loadVisualForRow(GoodsLineSummaryRow row, int index) async {
    if (row.unmatched) {
      await _loadUnmatchedVisual(row);
      return;
    }
    await _loadOwnPhotoAt(index);
  }

  Future<void> _loadOwnPhotoAt(int index) async {
    final lines = _ownLines;
    if (index < 0 || index >= lines.length) {
      if (mounted) setState(() => _photoBytes = null);
      return;
    }
    final line = lines[index];
    Map<String, dynamic>? photoLine = line;
    if (!widget.isEmployee) {
      photoLine = _empLineForAdminIndex(index) ?? line;
    }
    if (photoLine['has_photo'] != true || photoLine['id'] == null) {
      if (mounted) setState(() => _photoBytes = null);
      return;
    }
    await _setPhotoFromLineId(photoLine['id'] as int);
  }

  Future<void> _loadUnmatchedVisual(GoodsLineSummaryRow row) async {
    final empId = row.empLineId;
    if (empId != null) {
      Map<String, dynamic>? emp;
      for (final l in _empLines) {
        if (l['id'] == empId) {
          emp = l;
          break;
        }
      }
      if (emp != null && emp['has_photo'] == true) {
        await _setPhotoFromLineId(empId);
        return;
      }
    }
    if (mounted) setState(() => _photoBytes = null);
  }

  static const _localPhotoCacheMax = 12;

  Future<void> _setPhotoFromLineId(int lineId) async {
    if (_photoCache.containsKey(lineId)) {
      final hit = _photoCache.remove(lineId)!;
      _photoCache[lineId] = hit;
      if (mounted) setState(() => _photoBytes = hit);
      return;
    }
    setState(() => _photoLoading = true);
    try {
      final bytes = await widget.api.issueLinePhoto(lineId);
      if (bytes != null) {
        _photoCache[lineId] = bytes;
        while (_photoCache.length > _localPhotoCacheMax) {
          _photoCache.remove(_photoCache.keys.first);
        }
      }
      if (mounted) setState(() => _photoBytes = bytes);
    } finally {
      if (mounted) setState(() => _photoLoading = false);
    }
  }

  Future<void> _selectIndex(int index) async {
    final rows = _rows;
    if (index < 0 || index >= rows.length) return;
    setState(() => _selectedIndex = index);
    await _loadVisualForRow(rows[index], index);
  }

  Future<void> _openPhotoViewer(int index) async {
    final ownCount = _ownLines.length;
    if (ownCount == 0) return;
    final rows = _rows;
    final items = <GoodsLinePhotoItem>[];
    for (var i = 0; i < ownCount; i++) {
      final l = _ownLines[i];
      final row = i < rows.length ? rows[i] : null;
      items.add(
        GoodsLinePhotoItem(
          name: plainProductName(
            '${l['product_name'] ?? ''}',
            productId: l['product_id'] as int?,
          ),
          grams: toGramsInt((l['qty'] as num?)?.toDouble() ?? 0),
          photoLineId: row?.photoLineId ??
              (widget.isEmployee ? l['id'] as int? : row?.empLineId),
          matched: row?.matched ?? false,
        ),
      );
    }
    final start = index.clamp(0, items.length - 1);
    if (!mounted) return;
    await GoodsLinePhotoViewer.open(
      context,
      items: items,
      initialIndex: start,
      api: widget.api,
    );
  }

  Future<void> _goPrev() async {
    if (_selectedIndex <= 0) return;
    await _selectIndex(_selectedIndex - 1);
  }

  Future<void> _goNext() async {
    final rows = _rows;
    if (_selectedIndex >= rows.length - 1) return;
    await _selectIndex(_selectedIndex + 1);
  }

  Future<void> _runMatch({bool quiet = false}) async {
    if (widget.onMatch == null || _matchBusy) return;
    if ((_phaseData?.matchOk ?? widget.matchOk) == true) return;
    setState(() => _matchBusy = true);
    try {
      await widget.onMatch!();
      await widget.onRefresh?.call();
      await _load(quiet: true);
      if (!mounted) return;
      final ok = _phaseData?.matchOk == true;
      if (!ok) {
        final rows = _rows;
        final firstRed = rows.indexWhere((r) => r.unmatched);
        if (firstRed >= 0) {
          _selectedIndex = firstRed;
          await _loadSelectionVisual();
        }
      }
    } catch (_) {
      await _load(quiet: true);
      final rows = _rows;
      final firstRed = rows.indexWhere((r) => r.unmatched);
      if (firstRed >= 0) {
        _selectedIndex = firstRed;
        await _loadSelectionVisual();
      }
    } finally {
      if (mounted) setState(() => _matchBusy = false);
    }
  }

  String get _title {
    final event = widget.eventName?.trim();
    if (event == null || event.isEmpty) return widget.phaseTitle;
    return '${widget.phaseTitle} — $event';
  }

  String _headerText(bool matchOk, int ownCount) {
    final own = '${gramsInt.format(_totalGramsInt)} г · $ownCount поз.';
    if (matchOk) return 'Сверено · $own';
    final reds = _rows.where((r) => r.unmatched).length;
    if (reds > 0) return 'Расхождения: $reds · $own';
    return own;
  }

  Widget _selectionCaption(GoodsLineSummaryRow? row) {
    if (row == null || !row.unmatched) {
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final admin = row.adminGrams ?? 0;
    final emp = row.empGrams ?? 0;
    final detail = switch (row.matchStatus) {
      'missing' => 'Есть у склада (${gramsInt.format(admin)} г), нет у сотрудника',
      'extra' => 'Есть у сотрудника (${gramsInt.format(emp)} г), нет у склада',
      _ => 'Склад ${gramsInt.format(admin)} г · сотрудник ${gramsInt.format(emp)} г',
    };
    return Material(
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Text(
          '${row.name}: $detail',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onErrorContainer,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final ownLines = _ownLines;
    final rows = _rows;
    if (_selectedIndex >= rows.length) {
      _selectedIndex = rows.isEmpty ? 0 : rows.length - 1;
    }
    final selectedRow = rows.isEmpty ? null : rows[_selectedIndex];

    final phase = _phaseData;
    final matchOk = phase?.matchOk ?? widget.matchOk;
    final canEdit = widget.onEdit != null && !matchOk;

    return PopScope(
      canPop: widget.onPop == null,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        widget.onPop?.call();
      },
      child: Scaffold(
      appBar: AppBar(
        leading: widget.embedded && widget.onPop != null
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: widget.onPop,
              )
            : null,
        title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            onPressed: () async {
              await widget.onRefresh?.call();
              await _load(quiet: false);
            },
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
            Material(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Text(
                  _headerText(matchOk, ownLines.length),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ),
            _selectionCaption(selectedRow),
            Expanded(
              flex: 2,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(11),
                    child: _photoLoading
                        ? const Center(child: CircularProgressIndicator())
                        : _photoBytes != null
                            ? InteractiveViewer(
                                child: Center(
                                  child: Image.memory(_photoBytes!, fit: BoxFit.contain),
                                ),
                              )
                            : Center(
                                child: Text(
                                  selectedRow?.unmatched == true
                                      ? (selectedRow?.note ?? 'Нет фото')
                                      : 'Нет фото',
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                                        color: Colors.white70,
                                      ),
                                ),
                              ),
                  ),
                ),
              ),
            ),
            const Divider(height: 1),
            Expanded(
              flex: 3,
              child: Stack(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 72, bottom: 8),
                    child: GoodsLinesTable(
                      rows: rows,
                      selectedIndex: rows.isEmpty ? null : _selectedIndex,
                      onRowTap: (i) {
                        unawaited(_selectIndex(i));
                        final row = rows[i];
                        final ownIdx = row.ownIndex;
                        if (ownIdx != null) {
                          unawaited(_openPhotoViewer(ownIdx));
                        } else {
                          unawaited(
                            GoodsLinePhotoViewer.open(
                              context,
                              items: [
                                GoodsLinePhotoItem(
                                  name: row.name,
                                  grams: row.grams,
                                  photoLineId: row.photoLineId ?? row.empLineId,
                                ),
                              ],
                              initialIndex: 0,
                              api: widget.api,
                            ),
                          );
                        }
                      },
                      compact: true,
                    ),
                  ),
                  Positioned(
                    right: 12,
                    bottom: 12,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        FloatingActionButton(
                          heroTag: 'review_prev',
                          onPressed: _selectedIndex <= 0 ? null : _goPrev,
                          tooltip: 'Предыдущая строка',
                          child: const Icon(Icons.keyboard_arrow_up_rounded),
                        ),
                        const SizedBox(height: 12),
                        FloatingActionButton(
                          heroTag: 'review_next',
                          onPressed:
                              _selectedIndex >= rows.length - 1 ? null : _goNext,
                          tooltip: 'Следующая строка',
                          child: const Icon(Icons.keyboard_arrow_down_rounded),
                        ),
                        if (canEdit) ...[
                          const SizedBox(height: 12),
                          FloatingActionButton(
                            heroTag: 'review_edit',
                            onPressed: widget.onEdit,
                            tooltip: 'Редактировать',
                            child: const Icon(Icons.edit_outlined),
                          ),
                        ],
                        if ((widget.showMatch && widget.onMatch != null) ||
                            (!matchOk &&
                                widget.onMatch != null &&
                                (phase?.empLines.isNotEmpty ?? false) &&
                                (phase?.adminLines.isNotEmpty ?? false))) ...[
                          const SizedBox(height: 12),
                          FloatingActionButton(
                            heroTag: 'review_match',
                            tooltip: widget.matchLabel ?? 'Сверить',
                            backgroundColor: matchOk
                                ? Colors.green.shade600
                                : Theme.of(context).colorScheme.secondaryContainer,
                            foregroundColor: matchOk
                                ? Colors.white
                                : Theme.of(context).colorScheme.onSecondaryContainer,
                            onPressed: matchOk || _matchBusy ? null : () => _runMatch(),
                            child: _matchBusy
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(strokeWidth: 2),
                                  )
                                : Icon(
                                    matchOk
                                        ? Icons.check_rounded
                                        : Icons.fact_check_outlined,
                                  ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
    );
  }
}
