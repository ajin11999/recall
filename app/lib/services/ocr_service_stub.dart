/// Fallback OCR service for platforms where on-device ML Kit is unavailable (e.g. Web).
class OnDeviceOcrService {
  static bool get isSupported => false;

  static Future<String> recognizeFromFilePath(String path, {String script = 'latin'}) async {
    throw UnsupportedError('On-device OCR is only available on Android and iOS.');
  }
}
