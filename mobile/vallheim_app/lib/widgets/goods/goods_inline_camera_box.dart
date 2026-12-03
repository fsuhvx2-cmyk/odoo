import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../media/photo_ingest.dart';
import '../../utils/web_camera.dart';

/// Live-камера как обычно: превью → снимок → показать фото / переснять.
///
/// Без лишних обёрток вокруг [CameraPreview] (на web это HtmlElementView:
/// ClipRRect / FittedBox ломают картинку).
class GoodsInlineCameraBox extends StatefulWidget {
  const GoodsInlineCameraBox({
    super.key,
    required this.photoBytes,
    required this.onPhotoChanged,
    this.showCaptureButton = true,
    this.fill = false,
  });

  final Uint8List? photoBytes;
  final ValueChanged<Uint8List?> onPhotoChanged;
  final bool showCaptureButton;
  final bool fill;

  @override
  State<GoodsInlineCameraBox> createState() => GoodsInlineCameraBoxState();
}

class GoodsInlineCameraBoxState extends State<GoodsInlineCameraBox>
    with WidgetsBindingObserver {
  CameraController? _controller;
  Future<void>? _init;
  bool _busy = false;
  String? _error;
  final _ingest = PhotoIngestService();

  bool get _hasPhoto => widget.photoBytes != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!_hasPhoto) {
      _open();
    }
  }

  @override
  void didUpdateWidget(covariant GoodsInlineCameraBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_hasPhoto && oldWidget.photoBytes == null) {
      _close();
    } else if (!_hasPhoto && oldWidget.photoBytes != null) {
      _open();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _close();
    } else if (state == AppLifecycleState.resumed && !_hasPhoto) {
      _open();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    final c = _controller;
    _controller = null;
    _init = null;
    c?.dispose();
    super.dispose();
  }

  Future<void> takePhoto() => _shoot();

  Future<void> _open() async {
    if (!useLiveCameraPreview) {
      setState(() {
        _error = kIsWeb && !webLiveCameraSupported()
            ? 'Откройте https://…:8443/app/ для камеры'
            : 'Камера недоступна на этой платформе';
      });
      return;
    }
    await _close();
    if (!mounted) return;
    setState(() {
      _error = null;
      _busy = false;
    });
    try {
      final cameras = await availableCameras();
      if (!mounted) return;
      if (cameras.isEmpty) {
        setState(() => _error = 'Камера не найдена');
        return;
      }
      final cam = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        cam,
        kIsWeb ? ResolutionPreset.medium : ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      _controller = controller;
      final init = controller.initialize();
      _init = init;
      await init;
      if (!mounted || !identical(_controller, controller)) {
        await controller.dispose();
        return;
      }
      setState(() {});
    } catch (e) {
      await _close();
      if (mounted) {
        setState(() => _error = 'Не удалось открыть камеру');
      }
    }
  }

  Future<void> _close() async {
    final c = _controller;
    _controller = null;
    _init = null;
    if (c != null) {
      try {
        await c.dispose();
      } catch (_) {}
    }
  }

  Future<void> _shoot() async {
    if (_busy || _hasPhoto) return;
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      await _open();
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(_error ?? 'Камера не готова')),
        );
      }
      return;
    }
    setState(() => _busy = true);
    try {
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      final prepared = await _ingest.prepareForUpload(
        bytes: bytes,
        originalFileName: 'goods_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      if (!mounted) return;
      widget.onPhotoChanged(prepared.bytes);
      await _close();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось сделать фото')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _border({required Widget child}) {
    final scheme = Theme.of(context).colorScheme;
    // Без ClipRRect — иначе на web превью чёрное.
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  Widget _preview() {
    final c = _controller;
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white70),
          ),
        ),
      );
    }
    if (c == null || _init == null) {
      return const Center(child: CircularProgressIndicator(color: Colors.white70));
    }
    return FutureBuilder<void>(
      future: _init,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done ||
            !c.value.isInitialized) {
          return const Center(
            child: CircularProgressIndicator(color: Colors.white70),
          );
        }
        // Превью на весь бокс, без FittedBox/Clip — стабильно на web и native.
        return SizedBox.expand(child: CameraPreview(c));
      },
    );
  }

  Widget _photo() {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.memory(
          widget.photoBytes!,
          fit: BoxFit.contain,
          gaplessPlayback: true,
        ),
        Positioned(
          top: 8,
          right: 8,
          child: Material(
            color: Colors.black54,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Переснять',
              icon: const Icon(Icons.close, color: Colors.white),
              onPressed: _busy ? null : () => widget.onPhotoChanged(null),
            ),
          ),
        ),
      ],
    );
  }

  Widget _body() {
    final child = _hasPhoto ? _photo() : _preview();
    final boxed = _border(child: child);
    if (widget.fill) return SizedBox.expand(child: boxed);
    return AspectRatio(aspectRatio: 4 / 3, child: boxed);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.showCaptureButton || widget.fill) {
      return _body();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: _busy || _hasPhoto ? null : _shoot,
          icon: _busy
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.camera_alt),
          label: Text(_busy ? 'Съёмка…' : 'Сделать фото'),
        ),
        const SizedBox(height: 8),
        _body(),
      ],
    );
  }
}
