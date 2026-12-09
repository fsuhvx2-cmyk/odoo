import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../media/photo_capture.dart';
import '../../media/photo_ingest.dart';
import '../../utils/web_camera.dart';

/// Live-камера: превью → снимок → показать фото / переснять.
///
/// После снимка поток закрываем и открываем снова на новой строке —
/// иначе на web превью часто «залипает» на прошлом кадре.
/// Без ClipRRect/FittedBox вокруг [CameraPreview] (HtmlElementView).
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
  Future<void>? _openTask;
  int _openGen = 0;
  bool _busy = false;
  String? _error;
  final _ingest = PhotoIngestService();

  static List<CameraDescription>? _cachedCameras;

  bool get _hasPhoto => widget.photoBytes != null;
  // Первая стабильная реализация в репозитории не держала MediaStream на web:
  // системная камера возвращала один XFile через image_picker.
  bool get _useLiveCamera => !kIsWeb && useLiveCameraPreview;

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
      // Снимок сделан — поток больше не нужен, покажем статичное фото.
      unawaited(_close());
    } else if (!_hasPhoto && oldWidget.photoBytes != null) {
      // Строка сохранена / пересъёмка — снова живое превью.
      _open();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Не гасим на inactive: диалог разрешения / краткий blur иначе
    // даёт цикл close → open → getUserMedia → снова запрос.
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      if (_controller != null) {
        unawaited(_close());
      }
      return;
    }
    if (state == AppLifecycleState.resumed &&
        !_hasPhoto &&
        _controller == null &&
        _openTask == null) {
      _open();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _openGen++;
    final c = _controller;
    _controller = null;
    _init = null;
    _openTask = null;
    c?.dispose();
    super.dispose();
  }

  Future<void> takePhoto() => _shoot();

  Future<void> _open() {
    if (_hasPhoto) return Future.value();
    final pending = _openTask;
    if (pending != null) return pending;
    final task = _openOnce();
    _openTask = task;
    return task.whenComplete(() {
      if (identical(_openTask, task)) _openTask = null;
    });
  }

  Future<List<CameraDescription>> _cameras() async {
    final cached = _cachedCameras;
    if (cached != null && cached.isNotEmpty) return cached;
    final cameras = await availableCameras();
    _cachedCameras = cameras;
    return cameras;
  }

  Future<void> _openOnce() async {
    if (!_useLiveCamera) {
      if (mounted) {
        setState(() => _error = null);
      }
      return;
    }
    final gen = ++_openGen;
    await _close(bumpGen: false);
    if (!mounted || gen != _openGen) return;
    if (mounted) {
      setState(() {
        _error = null;
        _busy = false;
      });
    }
    try {
      final cameras = await _cameras();
      if (!mounted || gen != _openGen) return;
      if (cameras.isEmpty) {
        setState(() => _error = 'Камера не найдена');
        return;
      }
      final cam = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      // Не используем low/medium: на весах и этикетках должны читаться детали.
      final controller = CameraController(
        cam,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      _controller = controller;
      final init = controller.initialize();
      _init = init;
      await init;
      if (!mounted || gen != _openGen || !identical(_controller, controller)) {
        await controller.dispose();
        if (identical(_controller, controller)) _controller = null;
        return;
      }
      setState(() {});
    } catch (_) {
      if (gen == _openGen) {
        await _close(bumpGen: false);
        if (mounted) {
          setState(() => _error = 'Не удалось открыть камеру');
        }
      }
    }
  }

  Future<void> _close({bool bumpGen = true}) async {
    if (bumpGen) _openGen++;
    final c = _controller;
    _controller = null;
    _init = null;
    if (c != null) {
      try {
        await c.dispose();
      } catch (_) {}
      // camera_web останавливает MediaStream синхронно, но браузер освобождает
      // устройство позже. Без паузы следующий controller получает старый кадр
      // или чёрный preview: https://github.com/flutter/flutter/issues/183390
      if (kIsWeb) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    if (mounted) setState(() {});
  }

  Future<void> _shoot() async {
    if (_busy || _hasPhoto) return;
    if (!_useLiveCamera) {
      setState(() => _busy = true);
      try {
        final photo = await PhotoCapture.pick(context);
        if (photo != null && mounted) {
          widget.onPhotoChanged(photo.bytes);
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
      return;
    }
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      await _open();
    }
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_error ?? 'Камера не готова')));
      }
      return;
    }
    setState(() => _busy = true);
    try {
      await _init;
      final file = await controller.takePicture();
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      final prepared = await _ingest.prepareForUpload(
        bytes: bytes,
        originalFileName: 'goods_${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      if (!mounted) return;
      // Сначала полностью освобождаем web MediaStream и лишь затем публикуем
      // фото в форму. Тогда галочка не может пересоздать камеру во время dispose.
      await _close();
      if (!mounted) return;
      widget.onPhotoChanged(prepared.bytes);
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
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.photo_camera_outlined, size: 56, color: Colors.white70),
            SizedBox(height: 8),
            Text(
              'Нажмите кнопку камеры',
              style: TextStyle(color: Colors.white70),
            ),
          ],
        ),
      );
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
        return SizedBox.expand(
          child: KeyedSubtree(key: ValueKey(c), child: CameraPreview(c)),
        );
      },
    );
  }

  Widget _photo() {
    final bytes = widget.photoBytes!;
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.memory(
          bytes,
          key: ValueKey<int>(identityHashCode(bytes) ^ bytes.length),
          fit: BoxFit.contain,
          gaplessPlayback: false,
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
