import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../media/photo_capture.dart';
import '../../media/photo_ingest.dart';
import '../../utils/web_camera.dart';

/// Активная камера в рамке; после съёмки — превью с кнопкой удаления.
///
/// На Flutter web live-превью — HtmlElementView: нельзя клипать/трансформировать
/// (ClipRRect / FittedBox / Opacity), иначе видео чёрное, а takePicture всё ещё
/// работает. Рамку рисуем без clip; скругление — только у снимка.
class GoodsInlineCameraBox extends StatefulWidget {
  const GoodsInlineCameraBox({
    super.key,
    required this.photoBytes,
    required this.onPhotoChanged,
    this.showCaptureButton = true,
    /// Заполнить родителя (без AspectRatio 4:3) — для нижней зоны отпуска.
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
  Future<void>? _initFuture;
  bool _capturing = false;
  bool _liveFailed = false;
  bool _previewReady = false;
  Future<void>? _startTask;
  int _startGen = 0;

  bool get _useLiveCamera => useLiveCameraPreview && !_liveFailed;

  ResolutionPreset get _preset {
    // Web / слабые планшеты: medium часто даёт чёрный/рваный preview.
    if (kIsWeb) return ResolutionPreset.low;
    return ResolutionPreset.medium;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.photoBytes == null && _useLiveCamera) {
      _startCamera();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final c = _controller;
    if (!_useLiveCamera || c == null || !c.value.isInitialized) return;
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      // Web: вкладка в фоне — поток часто «замирает»; после возврата переоткроем.
      if (kIsWeb) {
        _disposeCamera();
        if (mounted) setState(() => _previewReady = false);
      }
    } else if (state == AppLifecycleState.resumed) {
      if (widget.photoBytes == null && _controller == null) {
        _startCamera();
      }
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
    WidgetsBinding.instance.removeObserver(this);
    _disposeCamera();
    super.dispose();
  }

  Future<void> takePhoto() => _takePhoto();

  Future<void> _startCamera() {
    final pending = _startTask;
    if (pending != null) return pending;
    final task = _openCameraOnce();
    _startTask = task;
    return task.whenComplete(() {
      if (identical(_startTask, task)) _startTask = null;
    });
  }

  Future<void> _openCameraOnce() async {
    final gen = ++_startGen;
    await _disposeCamera();
    if (mounted) {
      setState(() {
        _previewReady = false;
        _liveFailed = false;
      });
    }
    try {
      final cameras = await availableCameras();
      if (gen != _startGen || !mounted) return;
      if (cameras.isEmpty) {
        setState(() => _liveFailed = true);
        return;
      }
      final selected = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final controller = CameraController(
        selected,
        _preset,
        enableAudio: false,
      );
      _controller = controller;
      final init = controller.initialize();
      _initFuture = init;
      await init;
      if (gen != _startGen || !mounted) {
        await controller.dispose();
        if (identical(_controller, controller)) _controller = null;
        return;
      }
      // Web: один кадр после init — иначе HtmlElementView иногда остаётся пустым.
      setState(() {
        _liveFailed = false;
        _previewReady = true;
      });
      if (kIsWeb) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || gen != _startGen) return;
          if (identical(_controller, controller)) setState(() {});
        });
      }
    } catch (_) {
      if (gen == _startGen) {
        await _disposeCamera();
        if (mounted) {
          setState(() {
            _liveFailed = true;
            _previewReady = false;
          });
        }
      }
    }
  }

  Future<void> _disposeCamera() async {
    final c = _controller;
    _controller = null;
    _initFuture = null;
    _previewReady = false;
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
      if (!mounted) return;
      // Сначала показать фото, потом гасить превью — без пустой рамки между ними.
      widget.onPhotoChanged(prepared.bytes);
      await _disposeCamera();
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
    if (!mounted || _capturing) return;
    // В браузере повторный вызов камеры снова спрашивает разрешение и перезапускает превью.
    if (kIsWeb) {
      final insecure = !webLiveCameraSupported();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            insecure
                ? 'Откройте https://…:8443/app/ и разрешите камеру'
                : 'Разрешите камеру один раз (постоянно) и нажмите «фото» ещё раз.',
          ),
        ),
      );
      return;
    }
    setState(() => _capturing = true);
    try {
      final photo = await DocumentPhotoCapture.captureFromCamera(context: context);
      if (photo != null && mounted) widget.onPhotoChanged(photo.bytes);
    } finally {
      if (mounted) setState(() => _capturing = false);
    }
  }

  Future<void> _takePhoto() async {
    if (_capturing) return;
    if (_useLiveCamera && !_liveFailed) {
      if (_controller == null) {
        await _startCamera();
      } else {
        await _initFuture;
      }
      if (_controller != null) {
        await _captureLive();
        return;
      }
    }
    await _captureFallback();
  }

  /// Рамка без ClipRRect — обязательно для web HtmlElementView.
  Widget _frameLive({required Widget child}) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: Colors.black,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: child,
    );
  }

  Widget _framePhoto({required Widget child}) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(11),
        child: child,
      ),
    );
  }

  Widget _photoContent() {
    return Stack(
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
    );
  }

  Widget _cameraPreviewLayer(CameraController controller) {
    // Не клипать и не масштабировать через FittedBox на web — ломает video element.
    // ValueKey(controller): при setState родителя не пересоздаём HtmlElementView.
    final preview = KeyedSubtree(
      key: ValueKey(controller),
      child: CameraPreview(controller),
    );
    if (!widget.fill) return preview;
    return SizedBox.expand(child: preview);
  }

  Widget _liveContent(ColorScheme scheme) {
    if (!_useLiveCamera || _controller == null) {
      return _previewPlaceholder(scheme);
    }
    return FutureBuilder<void>(
      future: _initFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done ||
            snapshot.hasError ||
            !_previewReady ||
            _controller == null ||
            !_controller!.value.isInitialized) {
          if (snapshot.hasError) return _previewPlaceholder(scheme);
          return const ColoredBox(
            color: Colors.black,
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return _cameraPreviewLayer(_controller!);
      },
    );
  }

  Widget _previewPlaceholder(ColorScheme scheme) {
    final insecureWeb = kIsWeb && !webLiveCameraSupported();
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: _capturing ? null : _takePhoto,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.photo_camera_outlined,
                  size: 56,
                  color: scheme.primary,
                ),
                const SizedBox(height: 12),
                Text(
                  _capturing
                      ? 'Открытие…'
                      : (_useLiveCamera
                          ? 'Наведите камеру и нажмите «Сделать фото»'
                          : 'Нажмите, чтобы сделать фото'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        color: scheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                ),
                const SizedBox(height: 6),
                Text(
                  insecureWeb
                      ? 'Живая камера: откройте https://<IP>:8443/app/ (разрешите сертификат)'
                      : (_liveFailed
                          ? 'Не удалось открыть live-камеру. Обновите страницу или проверьте разрешение.'
                          : 'Камера или файл с планшета'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    if (widget.fill) {
      if (widget.photoBytes != null) {
        return SizedBox.expand(child: _framePhoto(child: _photoContent()));
      }
      return SizedBox.expand(child: _frameLive(child: _liveContent(scheme)));
    }

    if (widget.photoBytes != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 4 / 3,
            child: _framePhoto(child: _photoContent()),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showCaptureButton)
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
        if (widget.showCaptureButton) const SizedBox(height: 8),
        AspectRatio(
          aspectRatio: 4 / 3,
          child: _frameLive(child: _liveContent(scheme)),
        ),
      ],
    );
  }
}
