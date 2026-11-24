import 'dart:typed_data';

import 'photo_compress_service.dart';
import 'photo_file_naming.dart';

class PreparedPhoto {
  const PreparedPhoto({
    required this.bytes,
    required this.fileName,
    this.mimeType = 'image/jpeg',
    this.wasCompressed = true,
  });

  final Uint8List bytes;
  final String fileName;
  final String mimeType;
  final bool wasCompressed;
}

typedef PhotoIngestResult = PreparedPhoto;

class PhotoIngest {
  PhotoIngest({PhotoCompressService? compressService})
      : _compressService = compressService ?? const PhotoCompressService();

  final PhotoCompressService _compressService;

  Future<PreparedPhoto> prepareForUpload({
    required Uint8List bytes,
    required String originalFileName,
    bool alreadyCompressed = false,
  }) async {
    final name = compressedPhotoFileName(originalFileName);
    if (alreadyCompressed) {
      return PreparedPhoto(
        bytes: bytes,
        fileName: name,
        wasCompressed: false,
      );
    }
    final compressed = await _compressService.compress(bytes);
    return PreparedPhoto(
      bytes: compressed,
      fileName: name,
      wasCompressed: true,
    );
  }
}

class PhotoIngestService extends PhotoIngest {
  PhotoIngestService({super.compressService});
}
