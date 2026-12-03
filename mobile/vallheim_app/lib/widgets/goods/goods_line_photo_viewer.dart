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

/// Просмотр строки: фото, снизу имя+вес, свайп влево/вправо, крестик справа сверху.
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
  /// Отдельный transform на страницу — иначе зум ломает свайп PageView.
  final Map<int, TransformationController> _transforms = {};

  @override
  void initState() {
    super.initState();
    _index = widget.initialIndex.clamp(0, widget.items.length - 1);
    _page = PageController(initialPage: _index);
    _ensurePhoto(_index);
    if (_index + 1 < widget.items.length) _ensurePhoto(_index + 1);
    if (_index - 1 >= 0) _ensurePhoto(_index - 1);
  }

  @override
  void dispose() {
    _page.dispose();
    for (final t in _transforms.values) {
      t.dispose();
    }
    super.dispose();
  }

  GoodsLinePhotoItem get _current => widget.items[_index];

  TransformationController _transformFor(int i) =>
      _transforms.putIfAbsent(i, TransformationController.new);

  bool _isZoomed(int i) {
    final t = _transforms[i];
    if (t == null) return false;
    return t.value.getMaxScaleOnAxis() > 1.05;
  }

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
      // нет фото
    } finally {
      _loading.remove(index);
    }
  }

  Future<void> _goTo(int i) async {
    if (i < 0 || i >= widget.items.length) return;
    await _page.animateToPage(
      i,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Widget _photoPane(int i) {
    final bytes = widget.items[i].localPhoto ?? _cache[i];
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
    final transform = _transformFor(i);
    return LayoutBuilder(
      builder: (context, constraints) {
        return InteractiveViewer(
          transformationController: transform,
          minScale: 1,
          maxScale: 4,
          // Пока не увеличено — не перехватываем горизонтальный свайп PageView.
          panEnabled: _isZoomed(i),
          onInteractionEnd: (_) {
            if (!mounted) return;
            setState(() {});
            // Сброс почти 1× — чтобы снова работал свайп между строками.
            if (!_isZoomed(i)) {
              transform.value = Matrix4.identity();
            }
          },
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
    final multi = widget.items.length > 1;
    final zoomed = _isZoomed(_index);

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
                    // При зуме свайп страниц отключаем.
                    physics: zoomed
                        ? const NeverScrollableScrollPhysics()
                        : const BouncingScrollPhysics(),
                    onPageChanged: (i) {
                      setState(() => _index = i);
                      _ensurePhoto(i);
                      if (i + 1 < widget.items.length) _ensurePhoto(i + 1);
                      if (i - 1 >= 0) _ensurePhoto(i - 1);
                    },
                    itemBuilder: (context, i) => Padding(
                      padding: const EdgeInsets.fromLTRB(8, 44, 8, 8),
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
                        multi
                            ? '${_index + 1} / ${widget.items.length}  ·  свайп влево/вправо'
                            : '1 / 1',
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
                style: IconButton.styleFrom(backgroundColor: Colors.black45),
              ),
            ),
            if (multi && !zoomed && _index > 0)
              Positioned(
                left: 4,
                top: 0,
                bottom: 120,
                child: Center(
                  child: IconButton(
                    tooltip: 'Предыдущая',
                    onPressed: () => _goTo(_index - 1),
                    icon: const Icon(Icons.chevron_left_rounded, color: Colors.white, size: 36),
                    style: IconButton.styleFrom(backgroundColor: Colors.black38),
                  ),
                ),
              ),
            if (multi && !zoomed && _index < widget.items.length - 1)
              Positioned(
                right: 4,
                top: 0,
                bottom: 120,
                child: Center(
                  child: IconButton(
                    tooltip: 'Следующая',
                    onPressed: () => _goTo(_index + 1),
                    icon: const Icon(Icons.chevron_right_rounded, color: Colors.white, size: 36),
                    style: IconButton.styleFrom(backgroundColor: Colors.black38),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
