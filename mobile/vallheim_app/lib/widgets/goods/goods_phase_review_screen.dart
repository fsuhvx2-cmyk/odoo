import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../models/goods_document.dart';
import '../../utils/formatters.dart';
import '../../utils/product_name.dart';
import 'goods_live_peer_panel.dart';
import 'goods_lines_summary_screen.dart';
import 'goods_lines_table.dart';

/// Просмотр отправленного отпуска/приёмки: фото строки сверху, таблица снизу.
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
  /// 0 — свои строки, 1 — live сотрудника (только склад).
  int _viewTab = 0;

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
      _invalidateStaleEmpPhotos(prevEmp, (widget.phase == 'receive' ? next.receive : next.issue).empLines);
      await _loadPhotoForIndex(_selectedIndex);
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

  List<Map<String, dynamic>> get _lines {
    final phase = _phaseData;
    if (phase == null) return [];
    return widget.isEmployee ? phase.empLines : phase.adminLines;
  }

  List<Map<String, dynamic>> get _empLines => _phaseData?.empLines ?? [];

  List<GoodsLineSummaryRow> get _rows {
    final own = _lines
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
    final phase = _phaseData;
    if (phase == null || phase.matchOk || phase.match.isEmpty) return own;
    for (final row in phase.match) {
      if ('${row['status']}' == 'ok') continue;
      own.add(_unmatchedRow(row));
    }
    return own;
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
        ),
      'extra' => GoodsLineSummaryRow(
          name: name,
          grams: empG,
          unmatched: true,
          note: 'нет у склада',
        ),
      _ => GoodsLineSummaryRow(
          name: name,
          grams: empG != 0 ? empG : adminG,
          unmatched: true,
          note: 'склад ${gramsInt.format(adminG)} г ≠ ${gramsInt.format(empG)} г',
        ),
    };
  }

  int get _totalGramsInt =>
      _lines.fold<int>(0, (s, l) => s + toGramsInt((l['qty'] as num?)?.toDouble() ?? 0));

  Map<String, dynamic>? _empLineForAdminIndex(int index) {
    final used = <int>{};
    Map<String, dynamic>? found;
    for (var i = 0; i < _lines.length && i <= index; i++) {
      final line = _lines[i];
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

  Future<void> _loadPhotoForIndex(int index) async {
    final lines = _lines;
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
    final lineId = photoLine['id'] as int;
    if (_photoCache.containsKey(lineId)) {
      if (mounted) setState(() => _photoBytes = _photoCache[lineId]);
      return;
    }
    setState(() => _photoLoading = true);
    try {
      final bytes = await widget.api.issueLinePhoto(lineId);
      if (bytes != null) _photoCache[lineId] = bytes;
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

  Future<void> _goPrev() async {
    if (_selectedIndex <= 0) return;
    await _selectIndex(_selectedIndex - 1);
  }

  Future<void> _goNext() async {
    if (_selectedIndex >= _lines.length - 1) return;
    await _selectIndex(_selectedIndex + 1);
  }

  Future<void> _runMatch() async {
    if (widget.onMatch == null || _matchBusy) return;
    if ((_phaseData?.matchOk ?? widget.matchOk) == true) return;
    setState(() => _matchBusy = true);
    try {
      await widget.onMatch!();
      await widget.onRefresh?.call();
      await _load();
    } finally {
      if (mounted) {
        await _load();
        setState(() => _matchBusy = false);
      }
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
    return own;
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(_title, maxLines: 1, overflow: TextOverflow.ellipsis)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final lines = _lines;
    final rows = _rows;
    if (_selectedIndex >= lines.length) {
      _selectedIndex = lines.isEmpty ? 0 : lines.length - 1;
    }

    final phase = _phaseData;
    final matchOk = phase?.matchOk ?? widget.matchOk;
    final canEdit = widget.onEdit != null;

    final showPeerTab = !widget.isEmployee && !matchOk;

    return Scaffold(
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
          if (showPeerTab)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('Склад')),
                  ButtonSegment(value: 1, label: Text('Сотрудник · live')),
                ],
                selected: {_viewTab},
                onSelectionChanged: (s) => setState(() => _viewTab = s.first),
              ),
            ),
          if (showPeerTab && _viewTab == 1)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outlineVariant,
                    ),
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
            )
          else ...[
            Material(
              color: Theme.of(context).colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Text(
                  _headerText(matchOk, lines.length),
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ),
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
                                child: Icon(
                                  Icons.photo_camera_outlined,
                                  size: 56,
                                  color: Theme.of(context).colorScheme.onSurfaceVariant,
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
                      selectedIndex: lines.isEmpty ? null : _selectedIndex,
                      onRowTap: _selectIndex,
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
                              _selectedIndex >= lines.length - 1 ? null : _goNext,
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
                            onPressed: matchOk || _matchBusy ? null : _runMatch,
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
        ],
      ),
    );
  }
}
