String compressedPhotoFileName(String originalName) {
  final base = originalName.trim().isEmpty ? 'photo' : originalName.trim();
  if (base.toLowerCase().endsWith('.jpg') ||
      base.toLowerCase().endsWith('.jpeg')) {
    return base;
  }
  final dot = base.lastIndexOf('.');
  if (dot > 0) {
    return '${base.substring(0, dot)}.jpg';
  }
  return '$base.jpg';
}
