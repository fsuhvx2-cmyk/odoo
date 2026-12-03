import '../../utils/formatters.dart';

class GoodsLiveMatch {
  GoodsLiveMatch._({
    required this.ownMatched,
    required this.peerMatched,
    required this.peerLineIdByOwnIndex,
  });

  final List<bool> ownMatched;
  final List<bool> peerMatched;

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
