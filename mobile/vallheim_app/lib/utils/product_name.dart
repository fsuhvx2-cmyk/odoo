import '../catalog/product_catalog_cache.dart';

/// Только наименование товара без артикула в скобках.
String plainProductName(String raw, {int? productId}) {
  if (productId != null) {
    final item = ProductCatalogCache.instance.itemById(productId);
    if (item != null) return item.name;
  }
  final resolved = ProductCatalogCache.instance.resolveItem(raw);
  if (resolved != null) return resolved.name;

  final trimmed = raw.trim();
  final displayMatch = RegExp(r'^(.+?)\s+\([^()]+\)\s*$').firstMatch(trimmed);
  if (displayMatch != null) {
    return displayMatch.group(1)!.trim();
  }
  return trimmed;
}
