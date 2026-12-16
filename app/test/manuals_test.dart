import 'package:flutter_test/flutter_test.dart';
import 'package:recall/models.dart';
import 'package:recall/services/markdown_beautifier.dart';

void main() {
  group('MarkdownBeautifier tests', () {
    test('converts raw OCR manual text into clean structured Markdown', () {
      const raw = '''
SAFETY PRECAUTIONS
WARNING: Unplug before cleaning.
• Keep dry at all times
• Store upright

HOW TO USE
1. Press power button to start heat-
ing.
2. Select desired mode.

SPECIFICATIONS
Voltage: 220V
Power: 800W
''';

      final md = MarkdownBeautifier.beautify(raw, title: 'Rice Cooker');
      expect(md, contains('# Rice Cooker'));
      expect(md, contains('## Safety Precautions'));
      expect(md, contains('> **WARNING:** Unplug before cleaning.'));
      expect(md, contains('- Keep dry at all times'));
      expect(md, contains('1. Press power button to start heating.'));
      expect(md, contains('| Specification | Value |'));
      expect(md, contains('| **Voltage** | 220V |'));
      expect(md, contains('| **Power** | 800W |'));
    });

    test('handles empty input gracefully', () {
      expect(MarkdownBeautifier.beautify('   \n  '), isEmpty);
    });
  });

  group('Manual & Capabilities model tests', () {
    test('Manual.fromJson parses pages, cover page, and metadata', () {
      final manual = Manual.fromJson({
        'id': 4,
        'item_id': 12,
        'item_name': 'Espresso Machine',
        'title': 'Barista Express Manual',
        'brand': 'Breville',
        'model_number': 'BES870',
        'language': 'id',
        'markdown_content': '# Guide\nBrew espresso.',
        'pages': [
          {'id': 20, 'manual_id': 4, 'content_type': 'image/jpeg', 'size': 42000, 'sort_order': 0},
          {'id': 21, 'manual_id': 4, 'content_type': 'image/jpeg', 'size': 43000, 'sort_order': 1},
        ],
      });

      expect(manual.id, equals(4));
      expect(manual.subtitleLine, equals('Breville · BES870'));
      expect(manual.coverPageId, equals(20));
      expect(manual.pageCount, equals(2));
      expect(manual.hasMarkdown, isTrue);
      expect(ManualLanguages.labelFor(manual.language), equals('Indonesian'));
    });

    test('ServerCapabilities.fromJson resolves friendly provider label', () {
      final caps = ServerCapabilities.fromJson({
        'version': '2.0.0',
        'ai_available': true,
        'ai_provider': 'cloudflare',
        'ai_vision': true,
        'ai_model': '@cf/meta/llama-4-scout-17b-16e-instruct',
      });
      expect(caps.aiAvailable, isTrue);
      expect(caps.providerLabel, equals('Cloudflare Workers AI'));
    });
  });
}
