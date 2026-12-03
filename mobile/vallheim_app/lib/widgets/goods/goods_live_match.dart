import '../../utils/formatters.dart';

/// Клиентское live-сопоставление строк (как на сервере: товар + граммы, без сумм).
class GoodsLiveMatch {
  GoodsLiveMatch._({
    required this.ownMatched,
    required this.peerMatched,
    required this.peerLineIdByOwnIndex,
  });

  /// ownMatched[i] — своя i-я строка нашла пару.
  final List<bool> ownMatched;

  /// peerMatched[j] — строка второй стороны нашла пару.
  final List<bool> peerMatched;

  /// Для своей строки — id строки сотрудника (фото), если есть.
  final List<int?> peerLineIdByOwnIndex;

  bool get allOwnMatched =>
      ownMatched.isNotEmpty && ownMatched.every((m) => m);

  static GoodsLiveMatch compute({
    required List<Map<String, dynamic>> own,
    required List<Map<String, dynamic>> peer,
  }) {
    final usedPeer = <int>{};
    final ownMatched = List<bool>.filled(own.length, false);
    final peerMatched = List<bool>.filled(peer.length, false);
    final peerIds = List<int?>.filled(own.length, null);

    for (var i = 0; i < own.length; i++) {
      final o = own[i];
      final productId = o['product_id'];
      final qty = toGramsInt((o['qty'] as num?)?.toDouble() ?? 0);
      for (var j = 0; j < peer.length; j++) {
        if (usedPeer.contains(j)) continue;
        final p = peer[j];
        if (p['product_id'] != productId) continue;
        final pq = toGramsInt((p['qty'] as num?)?.toDouble() ?? 0);
        if (pq != qty) continue;
        usedPeer.add(j);
        ownMatched[i] = true;
        peerMatched[j] = true;
        peerIds[i] = p['id'] as int?;
        break;
      }
    }

    return GoodsLiveMatch._(
      ownMatched: ownMatched,
      peerMatched: peerMatched,
      peerLineIdByOwnIndex: peerIds,
    );
  }

  static GoodsLiveMatch computeEntries({
    required List<({int? id, int? productId, double qty})> own,
    required List<Map<String, dynamic>> peer,
  }) {
    final ownMaps = own
        .map(
          (e) => <String, dynamic>{
            'id': e.id,
            'product_id': e.productId,
            'qty': e.qty,
          },
        )
        .toList();
    return compute(own: ownMaps, peer: peer);
  }
}
