import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;

import 'photo_compress_config.dart';

Uint8List _compressIsolate(Map<String, Object> args) {
  final input = args['bytes'] as Uint8List;
  final maxSide = args['maxSide'] as int;
  final quality = args['quality'] as int;
  if (input.isEmpty) return input;

  final decoded = img.decodeImage(input);
  if (decoded == null) return input;

  img.Image processed = decoded;
  if (decoded.width > maxSide || decoded.height > maxSide) {
    if (decoded.width >= decoded.height) {
      processed = img.copyResize(decoded, width: maxSide);
    } else {
      processed = img.copyResize(decoded, height: maxSide);
    }
  }
  return Uint8List.fromList(img.encodeJpg(processed, quality: quality));
}

class PhotoCompressService {
  const PhotoCompressService({this.config = PhotoCompressConfig.standard});

  final PhotoCompressConfig config;

  Future<Uint8List> compress(Uint8List input) async {
    if (input.isEmpty) return input;
    return compute(_compressIsolate, <String, Object>{
      'bytes': input,
      'maxSide': config.maxSide,
      'quality': config.jpegQuality,
    });
  }
}
