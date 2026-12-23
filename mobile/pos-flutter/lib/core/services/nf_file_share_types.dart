/// Metadata berkas yang berhasil diunduh ke penyimpanan perangkat (Download/NutriFresh).
class NfDownloadedFile {
  const NfDownloadedFile({
    required this.fileName,
    required this.displayPath,
    required this.mimeType,
    required this.sizeBytes,
    this.nativeUri = '',
    this.savedDirectly = true,
  });

  final String fileName;
  final String displayPath;
  final String mimeType;
  final int sizeBytes;
  final String nativeUri;
  final bool savedDirectly;

  String get formattedSize {
    if (sizeBytes >= 1024 * 1024) {
      return '${(sizeBytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    if (sizeBytes >= 1024) {
      return '${(sizeBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '$sizeBytes B';
  }
}
