import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

Future<Uint8List?> loadPlatformFileBytes(PlatformFile file) async {
  final bytes = file.bytes;
  if (bytes != null && bytes.isNotEmpty) {
    return Uint8List.fromList(bytes);
  }
  final path = file.path;
  if (path == null || path.trim().isEmpty) {
    return null;
  }
  final diskBytes = await File(path).readAsBytes();
  if (diskBytes.isEmpty) {
    return null;
  }
  return diskBytes;
}
