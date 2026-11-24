import '../search/catalog_text_search.dart';

class ProductCatalogItem {
  const ProductCatalogItem({
    required this.id,
    required this.name,
    required this.code,
  });

  final int id;
  final String name;
  final String code;

  String get display =>
      code.trim().isEmpty ? name : '$name (${code.trim()})';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ProductCatalogItem && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// Кэш номенклатуры Odoo + поиск как NomenclatureCache (platform).
class ProductCatalogCache {
  ProductCatalogCache._();

  static final ProductCatalogCache instance = ProductCatalogCache._();

  final List<ProductCatalogItem> _items = [];
  final Map<String, ProductCatalogItem> _byDisplay = {};
  final Map<String, List<int>> _prefixIndex = {};
  final List<({String code, int index})> _codesSorted = [];
  bool _loading = false;
  Future<bool>? _ensureFuture;

  bool get isReady => _items.isNotEmpty;
  int get count => _items.length;

  void clear() {
    _items.clear();
    _byDisplay.clear();
    _prefixIndex.clear();
    _codesSorted.clear();
  }

  Future<bool> ensureLoaded({
    required Future<List<Map<String, dynamic>>> Function() fetchItems,
  }) async {
    if (_loading && _ensureFuture != null) {
      return _ensureFuture!;
    }
    if (isReady) return true;
    _loading = true;
    _ensureFuture = _load(fetchItems);
    try {
      return await _ensureFuture!;
    } finally {
      _loading = false;
      _ensureFuture = null;
    }
  }

  Future<bool> _load(
    Future<List<Map<String, dynamic>>> Function() fetchItems,
  ) async {
    final raw = await fetchItems();
    final next = <ProductCatalogItem>[];
    final byDisplay = <String, ProductCatalogItem>{};
    for (final row in raw) {
      final id = row['id'] as int?;
      final name = '${row['name'] ?? ''}'.trim();
      if (id == null || name.isEmpty) continue;
      final code = '${row['code'] ?? row['default_code'] ?? ''}'.trim();
      final item = ProductCatalogItem(id: id, name: name, code: code);
      if (byDisplay.containsKey(item.display)) continue;
      next.add(item);
      byDisplay[item.display] = item;
    }
    _items
      ..clear()
      ..addAll(next);
    _byDisplay
      ..clear()
      ..addAll(byDisplay);
    _rebuildSearchIndex();
    return isReady;
  }

  void _rebuildSearchIndex() {
    _prefixIndex.clear();
    _codesSorted.clear();
    for (var i = 0; i < _items.length; i++) {
      final item = _items[i];
      final codeNorm = normalizeCatalogText(item.code);
      if (codeNorm.isNotEmpty) {
        _codesSorted.add((code: codeNorm, index: i));
      }
      final tokens = tokenizeCatalogQuery('${item.name} ${item.code}');
      for (final token in tokens) {
        final maxLen = token.length < 8 ? token.length : 8;
        for (var len = 2; len <= maxLen; len++) {
          final prefix = token.substring(0, len);
          final list = _prefixIndex.putIfAbsent(prefix, () => <int>[]);
          if (list.isEmpty || list.last != i) {
            list.add(i);
          }
        }
      }
    }
    _codesSorted.sort((a, b) => a.code.compareTo(b.code));
  }

  bool isExactDisplay(String raw) => _byDisplay.containsKey(raw.trim());

  ProductCatalogItem? itemById(int id) {
    for (final item in _items) {
      if (item.id == id) return item;
    }
    return null;
  }

  ProductCatalogItem? resolveItem(String rawInput) {
    final raw = rawInput.trim();
    if (raw.isEmpty) return null;
    final direct = _byDisplay[raw];
    if (direct != null) return direct;
    final displayMatch = RegExp(r'^(.+)\s+\(([^()]+)\)\s*$').firstMatch(raw);
    if (displayMatch != null) {
      final name = displayMatch.group(1)?.trim() ?? '';
      final code = displayMatch.group(2)?.trim() ?? '';
      for (final item in _items) {
        if (item.name == name && item.code == code) return item;
      }
    }
    final norm = normalizeCatalogText(raw);
    for (final item in _items) {
      if (normalizeCatalogText(item.name) == norm) return item;
    }
    return null;
  }

  List<int> _codePrefixCandidates(String qNorm) {
    if (_codesSorted.isEmpty || qNorm.isEmpty) return const [];
    var lo = 0;
    var hi = _codesSorted.length;
    while (lo < hi) {
      final mid = (lo + hi) >> 1;
      if (_codesSorted[mid].code.compareTo(qNorm) < 0) {
        lo = mid + 1;
      } else {
        hi = mid;
      }
    }
    final out = <int>[];
    for (var i = lo; i < _codesSorted.length; i++) {
      final code = _codesSorted[i].code;
      if (!code.startsWith(qNorm)) break;
      out.add(_codesSorted[i].index);
      if (out.length >= 200) break;
    }
    return out;
  }

  List<int> _tokenCandidates(List<String> tokens) {
    Set<int>? intersection;
    for (final token in tokens) {
      final key = token.length <= 8 ? token : token.substring(0, 8);
      final hits = _prefixIndex[key];
      if (hits == null || hits.isEmpty) return const [];
      final set = hits.toSet();
      intersection = intersection == null ? set : intersection.intersection(set);
      if (intersection.isEmpty) return const [];
    }
    return intersection?.toList(growable: false) ?? const [];
  }

  List<ProductCatalogItem> search(String rawQuery, {int limit = 30}) {
    final query = rawQuery.trim();
    if (query.isEmpty || _items.isEmpty) return const [];

    if (isPureDigitCatalogQuery(query)) {
      final qNorm = normalizeCatalogText(query);
      final idxs = _codePrefixCandidates(qNorm);
      final candidates = [for (final i in idxs) _items[i]];
      return rankCatalogMatches<ProductCatalogItem>(
        items: candidates,
        limit: limit,
        match: (item) {
          final code = normalizeCatalogText(item.code);
          if (!code.startsWith(qNorm)) return null;
          return CatalogMatchScore(
            codeExact: code == qNorm,
            codePrefix: true,
            nameLength: code.length,
            sortKey: code,
          );
        },
      );
    }

    final tokens = tokenizeCatalogQuery(query);
    if (tokens.isEmpty) return const [];
    if (tokens.join().length < 2) return const [];

    final idxs = _tokenCandidates(tokens);
    final pool = idxs.isEmpty ? _items : [for (final i in idxs) _items[i]];

    return rankCatalogMatches<ProductCatalogItem>(
      items: pool,
      limit: limit,
      match: (item) {
        final haystack = '${item.name} ${item.code}';
        if (!catalogTokensMatch(haystack: haystack, tokens: tokens)) {
          return null;
        }
        return scoreCatalogMatch(name: item.name, code: item.code, tokens: tokens);
      },
    );
  }
}
