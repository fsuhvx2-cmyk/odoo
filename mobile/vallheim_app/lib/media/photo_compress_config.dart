class PhotoCompressConfig {
  const PhotoCompressConfig({
    this.maxSide = 2400,
    this.jpegQuality = 98,
  });

  final int maxSide;
  final int jpegQuality;

  static const PhotoCompressConfig standard = PhotoCompressConfig();
}
