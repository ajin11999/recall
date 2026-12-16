import 'dart:io';

import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// On-device offline OCR powered by Google ML Kit (Android & iOS, Latin script bundled).
/// Non-Latin scripts (Japanese, Chinese, Korean, etc.) are handled via server Vision AI.
class OnDeviceOcrService {
  static bool get isSupported => Platform.isAndroid || Platform.isIOS;

  static Future<String> recognizeFromFilePath(String path, {String script = 'latin'}) async {
    if (!isSupported) {
      throw UnsupportedError('On-device OCR is only supported on Android and iOS.');
    }
    final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    try {
      final inputImage = InputImage.fromFilePath(path);
      final recognized = await recognizer.processImage(inputImage);
      return recognized.text.trim();
    } finally {
      await recognizer.close();
    }
  }
}
