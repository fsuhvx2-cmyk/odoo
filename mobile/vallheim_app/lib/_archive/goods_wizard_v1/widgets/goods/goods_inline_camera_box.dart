import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../media/photo_capture.dart';
import '../../media/photo_ingest.dart';

/// Активная камера в рамке; после съёмки — превью с кнопкой удаления.
class GoodsInlineCameraBox extends StatefulWidget {
  const GoodsInlineCameraBox({
    super.key,
    required this.photoBytes,
    required this.onPhotoChanged,
  });

  final Uint8List? photoBytes;
  final ValueChanged<Uint8List?> onPhotoChanged;

  @override
  State<GoodsInlineCameraBox> createState() => _GoodsInlineCameraBoxState();
}

class _GoodsInlineCameraBoxState extends State<GoodsInlineCameraBox> {
  CameraController? _controller;
  Future<void>? _initFuture;
  bool _capturing = false;

  bool get _useLiveCamera {
    if (kIsWeb) return false;
    return defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS;
  }

  @override
  void initState() {
    super.initState();
    if (widget.photoBytes == null && _useLiveCamera) {
      _startCamera();
    }
  }

  @override
  void didUpdateWidget(covariant GoodsInlineCameraBox oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.photoBytes == null && oldWidget.photoBytes != null && _useLiveCamera) {
      _startCamera();
    } else if (widget.photoBytes != null && _controller != null) {
      _disposeCamera();
    }
  }

  @override
  void dispose() {
    _disposeCamera();
    super.dispose();
  }

  Future<void> _startCamera() async {
    await _disposeCamera();
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty || !mounted) return;
      final selected = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        selected,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      _controller = controller;
      _initFuture = controller.initialize();
      setState(() {});
    } catch (_) {}
  }

  Future<void> _disposeCamera() async {
    final c = _controller;
    _controller = null;
    _initFuture = null;
    if (c != null) {
      await c.dispose();
    }
  }

  Future<void> _captureLive() async {
    if (_capturing || _controller == null) return;
    setState(() => _capturing = true);
    try {
      await _initFuture;
      final image = await _controller!.takePicture();
      final bytes = await XFile(image.path).readAsBytes();
      if (bytes.isEmpty) return;
      final prepared = await PhotoIngestService().prepareForUpload(
        bytes: bytes,
        originalFileName: 'goods_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await _disposeCamera();
      if (mounted) widget.onPhotoChanged(prepared.bytes);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Не удалось сделать фото')),
        );
      }
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _captureFallback() async {
    if (!mounted) return;
    final photo = await PhotoCapture.pick(context);
    if (photo != null) widget.onPhotoChanged(photo.bytes);
  }

  Future<void> _takePhoto() async {
    if (_useLiveCamera && _controller != null) {
      await _captureLive();
    } else {
      await _captureFallback();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final border = Border.all(color: scheme.outlineVariant);

    if (widget.photoBytes != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: border,
                borderRadius: BorderRadius.circular(12),
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(11),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Image.memory(widget.photoBytes!, fit: BoxFit.cover),
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Material(
                        color: Colors.black54,
                        shape: const CircleBorder(),
                        child: IconButton(
                          tooltip: 'Удалить фото',
                          icon: const Icon(Icons.close, color: Colors.white),
                          onPressed: () => widget.onPhotoChanged(null),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton.icon(
          onPressed: _capturing ? null : _takePhoto,
          icon: _capturing
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.camera_alt),
          label: Text(_capturing ? 'Съёмка…' : 'Сделать фото'),
        ),
        const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 4 / 3,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHighest,
              border: border,
              borderRadius: BorderRadius.circular(12),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: _useLiveCamera && _controller != null
                  ? FutureBuilder<void>(
                      future: _initFuture,
                      builder: (context, snapshot) {
                        if (snapshot.connectionState != ConnectionState.done) {
                          return const Center(child: CircularProgressIndicator());
                        }
                        if (snapshot.hasError) {
                          return _previewPlaceholder(scheme);
                        }
                        return CameraPreview(_controller!);
                      },
                    )
                  : _previewPlaceholder(scheme),
            ),
          ),
        ),
      ],
    );
  }

  Widget _previewPlaceholder(ColorScheme scheme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.photo_camera_outlined, size: 48, color: scheme.onSurfaceVariant),
          const SizedBox(height: 8),
          Text(
            _useLiveCamera ? 'Наведите камеру и нажмите «Сделать фото»' : 'Нажмите «Сделать фото»',
            textAlign: TextAlign.center,
            style: TextStyle(color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}
