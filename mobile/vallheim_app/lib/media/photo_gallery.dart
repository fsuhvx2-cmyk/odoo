import 'dart:typed_data';

import 'package:flutter/material.dart';

Future<void> openMemoryPhotoGallery({
  required BuildContext context,
  required List<Uint8List> images,
  int initialIndex = 0,
}) {
  if (images.isEmpty) return Future.value();
  final index = initialIndex.clamp(0, images.length - 1);
  return Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (_) => _MemoryPhotoGalleryPage(
        images: images,
        initialIndex: index,
      ),
    ),
  );
}

class MemoryPhotoThumb extends StatelessWidget {
  const MemoryPhotoThumb({
    super.key,
    required this.bytes,
    required this.allBytes,
    required this.index,
    this.size = 72,
    this.onRemove,
  });

  final Uint8List bytes;
  final List<Uint8List> allBytes;
  final int index;
  final double size;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final cache = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(48, 512);
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => openMemoryPhotoGallery(
              context: context,
              images: allBytes,
              initialIndex: index,
            ),
            borderRadius: BorderRadius.circular(10),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.memory(
                bytes,
                width: size,
                height: size,
                fit: BoxFit.cover,
                cacheWidth: cache,
                cacheHeight: cache,
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
        if (onRemove != null)
          Positioned(
            top: -8,
            right: -8,
            child: IconButton.filledTonal(
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: onRemove,
              icon: const Icon(Icons.close_rounded),
            ),
          ),
      ],
    );
  }
}

class OdooPhotoThumb extends StatelessWidget {
  const OdooPhotoThumb({
    super.key,
    required this.lineId,
    required this.loadPhoto,
    this.size = 72,
  });

  final int lineId;
  final Future<Uint8List?> Function(int lineId) loadPhoto;
  final double size;

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<Uint8List?>(
      future: loadPhoto(lineId),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return SizedBox(
            width: size,
            height: size,
            child: const Center(
              child: SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final bytes = snapshot.data;
        if (bytes == null || bytes.isEmpty) {
          return Icon(Icons.broken_image_outlined, size: size * 0.6);
        }
        return MemoryPhotoThumb(
          bytes: bytes,
          allBytes: [bytes],
          index: 0,
          size: size,
        );
      },
    );
  }
}

class _MemoryPhotoGalleryPage extends StatefulWidget {
  const _MemoryPhotoGalleryPage({
    required this.images,
    required this.initialIndex,
  });

  final List<Uint8List> images;
  final int initialIndex;

  @override
  State<_MemoryPhotoGalleryPage> createState() =>
      _MemoryPhotoGalleryPageState();
}

class _MemoryPhotoGalleryPageState extends State<_MemoryPhotoGalleryPage> {
  late final PageController _controller =
      PageController(initialPage: widget.initialIndex);
  late int _index = widget.initialIndex;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.images.length;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text('${_index + 1} / $total'),
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: total,
        onPageChanged: (i) => setState(() => _index = i),
        itemBuilder: (context, i) {
          return InteractiveViewer(
            minScale: 1,
            maxScale: 4,
            child: SizedBox.expand(
              child: Center(
                child: Image.memory(
                  widget.images[i],
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
