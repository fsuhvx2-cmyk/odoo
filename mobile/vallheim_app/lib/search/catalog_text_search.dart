// Shared catalog search (from platform/work/ynmm).

String normalizeCatalogText(String raw) {
  var text = raw.trim().toLowerCase().replaceAll('ё', 'е');
  if (text.isEmpty) return text;
  var prev = '';
  while (prev != text) {
    prev = text;
    text = text.replaceAllMapped(
      RegExp(r'(\d),(\d)'),
      (m) => '${m[1]}.${m[2]}',
    );
  }
  return text;
}

List<String> tokenizeCatalogQuery(String rawQuery) {
  final normalized = normalizeCatalogText(rawQuery);
  if (normalized.isEmpty) return const [];
  return normalized
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
}

bool isPureDigitCatalogQuery(String rawQuery) {
  final trimmed = rawQuery.trim();
  if (trimmed.isEmpty) return false;
  return RegExp(r'^\d+$').hasMatch(trimmed);
}

bool catalogTokensMatch({
  required String haystack,
  required List<String> tokens,
  bool normalizeHaystack = true,
}) {
  if (tokens.isEmpty) return false;
  final h = normalizeHaystack ? normalizeCatalogText(haystack) : haystack;
  if (h.isEmpty) return false;
  for (final token in tokens) {
    if (!h.contains(token)) return false;
  }
  return true;
}

class CatalogMatchScore {
  const CatalogMatchScore({
    this.codeExact = false,
    this.codePrefix = false,
    this.nameStartsWithFirstToken = false,
    this.nameLength = 0,
    this.sortKey = '',
  });

  final bool codeExact;
  final bool codePrefix;
  final bool nameStartsWithFirstToken;
  final int nameLength;
  final String sortKey;

  int compareTo(CatalogMatchScore other) {
    if (codeExact != other.codeExact) return codeExact ? -1 : 1;
    if (codePrefix != other.codePrefix) return codePrefix ? -1 : 1;
    if (nameStartsWithFirstToken != other.nameStartsWithFirstToken) {
      return nameStartsWithFirstToken ? -1 : 1;
    }
    if (nameLength != other.nameLength) {
      return nameLength.compareTo(other.nameLength);
    }
    return sortKey.compareTo(other.sortKey);
  }
}

CatalogMatchScore scoreCatalogMatch({
  required String name,
  String? code,
  required List<String> tokens,
}) {
  final normName = normalizeCatalogText(name);
  final normCode = normalizeCatalogText(code ?? '');
  final first = tokens.isEmpty ? '' : tokens.first;

  final codeExact =
      normCode.isNotEmpty && tokens.length == 1 && normCode == tokens.first;
  final codePrefix = normCode.isNotEmpty &&
      tokens.any((t) => t.isNotEmpty && normCode.startsWith(t));
  final nameStarts = first.isNotEmpty && normName.startsWith(first);

  return CatalogMatchScore(
    codeExact: codeExact,
    codePrefix: codePrefix,
    nameStartsWithFirstToken: nameStarts,
    nameLength: normName.length,
    sortKey: normName,
  );
}

List<T> rankCatalogMatches<T>({
  required Iterable<T> items,
  required CatalogMatchScore? Function(T item) match,
  int? limit,
}) {
  final scored = <({T item, CatalogMatchScore score})>[];
  for (final item in items) {
    final score = match(item);
    if (score == null) continue;
    scored.add((item: item, score: score));
  }
  scored.sort((a, b) => a.score.compareTo(b.score));
  if (limit != null && scored.length > limit) {
    return scored.take(limit).map((e) => e.item).toList(growable: false);
  }
  return scored.map((e) => e.item).toList(growable: false);
}
