import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../utils/web_camera.dart';
import 'camera_capture_screen.dart';
import 'photo_ingest.dart';
import 'platform_file_bytes_stub.dart'
    if (dart.library.io) 'platform_file_bytes_io.dart';

bool get _isDesktopTarget {
  if (kIsWeb) return false;
  return defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.linux ||
      defaultTargetPlatform == TargetPlatform.macOS;
}

/// Camera → file fallback for desktop and Flutter web (tablet browser).
bool get _allowCameraFileFallback => kIsWeb || _isDesktopTarget;

bool get _useInAppCamera => useLiveCameraPreview;

class DocumentPhotoCapture {
  DocumentPhotoCapture._();

  static Future<String?> pickSource(BuildContext context) {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(
                _allowCameraFileFallback ? 'Камера / снимок' : 'Сделать фото',
              ),
              onTap: () => Navigator.pop(sheetContext, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Галерея'),
              onTap: () => Navigator.pop(sheetContext, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.upload_file_outlined),
              title: const Text('Выбрать файл'),
              onTap: () => Navigator.pop(sheetContext, 'file'),
            ),
          ],
        ),
      ),
    );
  }

  static Future<PreparedPhoto?> captureFromCamera({
    BuildContext? context,
  }) async {
    if (context != null && context.mounted && _useInAppCamera) {
      final inApp = await _captureWithInAppCamera(context);
      if (inApp != null) return inApp;
    }

    // Web: без ImagePicker — он поднимает системный chooser «камера/галерея».
    if (kIsWeb) return null;

    XFile? photo;
    try {
      photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
        imageQuality: 85,
        preferredCameraDevice: CameraDevice.rear,
      );
    } catch (_) {
      return null;
    }
    if (photo == null) return null;
    return _fromXFile(photo);
  }

  static Future<PreparedPhoto?> captureFromGallery() async {
    XFile? photo;
    try {
      photo = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        imageQuality: 85,
      );
    } catch (_) {
      return null;
    }
    if (photo == null) return null;
    return _fromXFile(photo);
  }

  static Future<PreparedPhoto?> _fromXFile(XFile photo) async {
    Uint8List bytes;
    try {
      bytes = await photo.readAsBytes();
    } catch (_) {
      return null;
    }
    if (bytes.isEmpty) return null;
    final rawName = photo.name.trim();
    final fileName = rawName.isEmpty
        ? 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg'
        : rawName;
    return _prepareCapture(fileName: fileName, bytes: bytes);
  }

  static Future<PreparedPhoto?> _captureWithInAppCamera(
    BuildContext context,
  ) async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) return null;
      final selected = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      if (!context.mounted) return null;
      final imagePath = await Navigator.of(context).push<String>(
        MaterialPageRoute(
          builder: (_) => CameraCaptureScreen(camera: selected),
        ),
      );
      if (imagePath == null || imagePath.trim().isEmpty) return null;
      final bytes = await XFile(imagePath).readAsBytes();
      if (bytes.isEmpty) return null;
      final name = imagePath.split(RegExp(r'[/\\]')).last.trim();
      final fileName = name.isEmpty
          ? 'photo_${DateTime.now().millisecondsSinceEpoch}.jpg'
          : name;
      return _prepareCapture(fileName: fileName, bytes: bytes);
    } catch (_) {
      return null;
    }
  }

  static Future<PreparedPhoto?> captureFromFile({
    FileType type = FileType.image,
  }) async {
    FilePickerResult? picked;
    try {
      picked = await FilePicker.pickFiles(
        allowMultiple: false,
        withData: true,
        type: type,
      );
    } catch (_) {
      return null;
    }
    if (picked == null || picked.files.isEmpty) return null;

    final pickedFile = picked.files.single;
    Uint8List? bytes;
    try {
      bytes = await loadPlatformFileBytes(pickedFile);
    } catch (_) {
      bytes = null;
    }
    final fileName = pickedFile.name.trim();
    if (bytes == null || bytes.isEmpty || fileName.isEmpty) return null;
    if (type == FileType.image) {
      return _prepareCapture(fileName: fileName, bytes: bytes);
    }
    return PreparedPhoto(
      bytes: bytes,
      fileName: fileName,
      mimeType: 'application/octet-stream',
      wasCompressed: false,
    );
  }

  /// Web/tablet: camera → gallery → file, without requiring a sheet choice.
  static Future<PreparedPhoto?> captureWebFriendly() async {
    final fromCamera = await captureFromCamera();
    if (fromCamera != null) return fromCamera;
    final fromGallery = await captureFromGallery();
    if (fromGallery != null) return fromGallery;
    return captureFromFile(type: FileType.image);
  }

  static Future<void> pickAndCapture({
    required BuildContext context,
    required Future<void> Function({
      required String fileName,
      required Uint8List bytes,
    })
    onReady,
    required void Function(String message) onError,
    FileType fileType = FileType.image,
  }) async {
    // On web skip the sheet — tablet browsers handle camera/gallery prompts.
    if (kIsWeb) {
      final captured = await captureWebFriendly();
      if (captured == null) {
        onError('Не удалось получить фото. Разрешите камеру или выберите файл.');
        return;
      }
      await onReady(fileName: captured.fileName, bytes: captured.bytes);
      return;
    }

    final action = await pickSource(context);
    if (!context.mounted || action == null) return;

    PreparedPhoto? captured;
    if (action == 'camera') {
      captured = await captureFromCamera(context: context);
      if (captured == null && _allowCameraFileFallback) {
        captured = await captureFromFile(type: fileType);
      }
    } else if (action == 'gallery') {
      captured = await captureFromGallery();
      if (captured == null) {
        captured = await captureFromFile(type: fileType);
      }
    } else {
      captured = await captureFromFile(type: fileType);
    }
    if (captured == null) {
      onError(
        action == 'camera'
            ? (_allowCameraFileFallback
                ? 'Камера недоступна. Выберите файл изображения.'
                : 'Не удалось открыть камеру.')
            : 'Файл не содержит данных.',
      );
      return;
    }
    await onReady(fileName: captured.fileName, bytes: captured.bytes);
  }

  static Future<PreparedPhoto?> _prepareCapture({
    required String fileName,
    required Uint8List bytes,
    bool alreadyCompressed = false,
  }) async {
    if (bytes.isEmpty) return null;
    return PhotoIngestService().prepareForUpload(
      bytes: bytes,
      originalFileName: fileName,
      alreadyCompressed: alreadyCompressed,
    );
  }
}

class PhotoCapture {
  PhotoCapture._();

  static Future<PreparedPhoto?> pick(BuildContext context) async {
    PreparedPhoto? result;
    String? error;
    await DocumentPhotoCapture.pickAndCapture(
      context: context,
      onError: (message) => error = message,
      onReady: ({required fileName, required bytes}) async {
        result = PreparedPhoto(bytes: bytes, fileName: fileName);
      },
    );
    if (result == null && error != null && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error!)),
      );
    }
    return result;
  }
}
