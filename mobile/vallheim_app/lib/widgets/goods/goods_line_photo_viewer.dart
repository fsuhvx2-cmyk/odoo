import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../api/odoo_client.dart';
import '../../utils/formatters.dart';

class GoodsLinePhotoItem {
  const GoodsLinePhotoItem({
    required this.name,
    required this.grams,
    this.photoLineId,
    this.localPhoto,
    this.matched = false,
  });

  final String name;
  final int grams;
  final int? photoLineId;
  final Uint8List? localPhoto;
  final bool matched;
}

/// Полноэкранный просмотр строки: фото, снизу имя+вес, свайп, крестик справа сверху.
class GoodsLinePhotoViewer extends StatefulWidget {
  const GoodsLinePhotoViewer({
    super.key,
    required this.items,
    required this.initialIndex,
    this.api,
  });

  final List<GoodsLinePhotoItem> items;
  final int initialIndex;
  final VallheimApi? api;

  static Future<void> open(
    BuildContext context, {
    required List<GoodsLinePhotoItem> items,
    required int initialIndex,
    VallheimApi? api,
  }) {
    if (items.isEmpty) return Future.value();
    final i = initialIndex.clamp(0, items.length - 1);
    return Navigator.of(context).push(
      PageRouteBuilder(
        opaque: true,
        barrierColor: Colors.black,
        pageBuilder: (_, _, _) => GoodsLinePhotoViewer(
          items: items,
          initialIndex: i,
          api: api,
        ),
        transitionsBuilder: (_, anim, _, child) =>
            FadeTransition(opacity: anim, child: child),
      ),
    );
  }

  @override
  State<GoodsLinePhotoViewer> createState() => _GoodsLinePhotoViewerState();
}

class _GoodsLinePhotoViewerState extends State<GoodsLinePhotoViewer> {
  late final PageController _page;
  late int _index;
  final Map<int, Uint8List> _cache = {};
  final Set<int> _loading = {};

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.items.length - 1);
    _page = PageController(initialPage: _index);
    _ensurePhoto(_index);
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  GoodsLinePhotoItem get _current => widget.items[_index];

  Future<void> _ensurePhoto(int index) async {
    if (index < 0 || index >= widget.items.length) return;
    final item = widget.items[index];
    if (item.localPhoto != null) {
      _cache[index] = item.localPhoto!;
      return;
    }
    final lineId = item.photoLineId;
    final api = widget.api;
    if (lineId == null || api == null) return;
    if (_cache.containsKey(index) || _loading.contains(index)) return;
    _loading.add(index);
    try {
      final bytes = await api.issueLinePhoto(lineId);
      if (!mounted) return;
      if (bytes != null) {
        setState(() => _cache[index] = bytes);
      }
    } catch (_) {
      // нет фото — покажем заглушку
    } finally {
      _loading.remove(index);
    }
  }

  Widget _photoPane(int i) {
    final item = widget.items[i];
    final bytes = item.localPhoto ?? _cache[i];
    final loading = _loading.contains(i) && bytes == null;
    if (loading) {
      return const Center(child: CircularProgressIndicator(color: Colors.white70));
    }
    if (bytes == null) {
      return Icon(
        Icons.photo_camera_outlined,
        size: 72,
        color: Colors.white.withValues(alpha: 0.45),
      );
    }
    // Жёстко ограничиваем область: иначе Image.memory лезет intrinsic-размером.
    return LayoutBuilder(
      builder: (context, constraints) {
        return InteractiveViewer(
          minScale: 1,
          maxScale: 4,
          child: SizedBox(
            width: constraints.maxWidth,
            height: constraints.maxHeight,
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              alignment: Alignment.center,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = _current;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Column(
              children: [
                Expanded(
                  child: PageView.builder(
                    controller: _page,
                    itemCount: widget.items.length,
                    onPageChanged: (i) {
                      setState(() => _index = i);
                      _ensurePhoto(i);
                      if (i + 1 < widget.items.length) _ensurePhoto(i + 1);
                      if (i - 1 >= 0) _ensurePhoto(i - 1);
                    },
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.fromLTRB(8, 40, 8, 8),
                      child: _photoPane(i),
                    ),
                  ),
                ),
                Container(
                  width: double.infinity,
                  color: Colors.black.withValues(alpha: 0.85),
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (item.matched) ...[
                            Icon(Icons.check_circle, color: Colors.greenAccent.shade400, size: 20),
                            const SizedBox(width: 8),
                          ],
                          Expanded(
                            child: Text(
                              item.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${gramsInt.format(item.grams)} г',
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${_index + 1} / ${widget.items.length}',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: Colors.white54,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            Positioned(
              top: 4,
              right: 4,
              child: IconButton(
                tooltip: 'Закрыть',
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded, color: Colors.white, size: 28),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black45,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
