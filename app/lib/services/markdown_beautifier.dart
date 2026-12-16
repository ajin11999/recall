class ManualLanguageOption {
  const ManualLanguageOption({
    required this.code,
    required this.label,
    required this.nativeLabel,
  });

  final String code;
  final String label;
  final String nativeLabel;

  String get display => nativeLabel == label ? label : '$label ($nativeLabel)';
}

class ManualLanguages {
  static const List<ManualLanguageOption> all = [
    ManualLanguageOption(code: 'original', label: 'Keep Original', nativeLabel: 'Auto'),
    ManualLanguageOption(code: 'en', label: 'English', nativeLabel: 'English'),
    ManualLanguageOption(code: 'id', label: 'Indonesian', nativeLabel: 'Bahasa Indonesia'),
    ManualLanguageOption(code: 'ja', label: 'Japanese', nativeLabel: '日本語'),
    ManualLanguageOption(code: 'zh', label: 'Chinese', nativeLabel: '简体中文'),
    ManualLanguageOption(code: 'ko', label: 'Korean', nativeLabel: '한국어'),
    ManualLanguageOption(code: 'es', label: 'Spanish', nativeLabel: 'Español'),
    ManualLanguageOption(code: 'fr', label: 'French', nativeLabel: 'Français'),
    ManualLanguageOption(code: 'de', label: 'German', nativeLabel: 'Deutsch'),
    ManualLanguageOption(code: 'pt', label: 'Portuguese', nativeLabel: 'Português'),
    ManualLanguageOption(code: 'ms', label: 'Malay', nativeLabel: 'Bahasa Melayu'),
    ManualLanguageOption(code: 'vi', label: 'Vietnamese', nativeLabel: 'Tiếng Việt'),
    ManualLanguageOption(code: 'th', label: 'Thai', nativeLabel: 'ไทย'),
  ];

  static String labelFor(String code) {
    final norm = code.trim().toLowerCase();
    for (final opt in all) {
      if (opt.code == norm) return opt.label;
    }
    return code.toUpperCase();
  }
}

/// Pure-Dart offline Markdown beautifier for raw OCR output from paper manuals.
/// Cleans hyphenated line breaks, structures headings, numbered steps, bullets,
/// safety callout blockquotes, and key-value specification tables.
class MarkdownBeautifier {
  static final _calloutRe = RegExp(
    r'^(WARNING|CAUTION|DANGER|IMPORTANT|NOTE|TIP|PERHATIAN|PERINGATAN)\s*[:!\-–]?\s*(.*)$',
    caseSensitive: false,
  );
  static final _bulletRe = RegExp(r'^[•●▪▫◦‣∙*\-–—]\s+(.+)$');
  static final _stepRe = RegExp(r'^(?:step\s+)?(\d{1,2})[.)\-:]\s+(.+)$', caseSensitive: false);
  static final _kvRe = RegExp(r'^([A-Za-z0-9 /()_-]{2,32})\s*[:：]\s+(.{1,80})$');
  static final _sectionRe = RegExp(
    r'^(overview|introduction|getting started|quick start|safety|specifications?|operation|how to use|controls?|buttons?|troubleshooting|maintenance|cleaning|warranty|package contents?|parts?|cara penggunaan|spesifikasi|perawatan|keamanan)\b',
    caseSensitive: false,
  );

  static String beautify(String rawText, {String? title}) {
    final normalized = rawText
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .replaceAllMapped(RegExp(r'([a-zA-Z])-\n([a-z])'), (m) => '${m[1]}${m[2]}')
        .trim();

    if (normalized.isEmpty) return '';

    final rawLines = normalized.split('\n');
    final out = <String>[];
    final pendingSpecs = <(String, String)>[];

    void flushSpecs() {
      if (pendingSpecs.isEmpty) return;
      if (pendingSpecs.length >= 2) {
        out.add('');
        out.add('| Specification | Value |');
        out.add('| --- | --- |');
        for (final (k, v) in pendingSpecs) {
          out.add('| **$k** | $v |');
        }
        out.add('');
      } else {
        final (k, v) = pendingSpecs.first;
        out.add('- **$k:** $v');
      }
      pendingSpecs.clear();
    }

    if (title != null && title.trim().isNotEmpty) {
      out.add('# ${title.trim()}');
      out.add('');
    }

    for (final rawLine in rawLines) {
      final line = rawLine.trim().replaceAll(RegExp(r'\s{2,}'), ' ');
      if (line.isEmpty) {
        flushSpecs();
        if (out.isNotEmpty && out.last.isNotEmpty) out.add('');
        continue;
      }

      final calloutMatch = _calloutRe.firstMatch(line);
      if (calloutMatch != null) {
        flushSpecs();
        final tag = calloutMatch.group(1)!.toUpperCase();
        final rest = calloutMatch.group(2)!.trim();
        out.add('');
        out.add(rest.isNotEmpty ? '> **$tag:** $rest' : '> **$tag**');
        out.add('');
        continue;
      }

      final bulletMatch = _bulletRe.firstMatch(line);
      if (bulletMatch != null) {
        flushSpecs();
        out.add('- ${bulletMatch.group(1)!.trim()}');
        continue;
      }

      final stepMatch = _stepRe.firstMatch(line);
      if (stepMatch != null) {
        flushSpecs();
        out.add('${stepMatch.group(1)}. ${stepMatch.group(2)!.trim()}');
        continue;
      }

      final kvMatch = _kvRe.firstMatch(line);
      if (kvMatch != null && !kvMatch.group(1)!.toLowerCase().startsWith('http')) {
        pendingSpecs.add((kvMatch.group(1)!.trim(), kvMatch.group(2)!.trim()));
        continue;
      }

      flushSpecs();

      final letters = line.replaceAll(RegExp(r'[^a-zA-Z]'), '');
      final isAllCapsHeading = letters.length >= 3 &&
          letters == letters.toUpperCase() &&
          line.length <= 64 &&
          !RegExp(r'[.?!]$').hasMatch(line);

      final isSectionKeyword = _sectionRe.hasMatch(line) && line.length <= 56;

      if (isAllCapsHeading || isSectionKeyword) {
        final formatted = isAllCapsHeading
            ? line
                .toLowerCase()
                .replaceAllMapped(RegExp(r'\b\w'), (m) => m.group(0)!.toUpperCase())
            : line;
        out.add('');
        out.add('## $formatted');
        out.add('');
        continue;
      }

      final prev = out.isNotEmpty ? out.last : null;
      if (prev != null &&
          prev.isNotEmpty &&
          !prev.startsWith('#') &&
          !prev.startsWith('-') &&
          !prev.startsWith('>') &&
          !prev.startsWith('|') &&
          !RegExp(r'^\d+\.\s').hasMatch(prev) &&
          !RegExp(r'[.!?:]$').hasMatch(prev)) {
        out[out.length - 1] = '$prev $line';
      } else {
        out.add(line);
      }
    }

    flushSpecs();

    return out.join('\n').replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }
}
