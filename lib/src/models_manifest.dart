/// models.json manifest handling and the per-code `resolve()` rule from
/// INTEGRATION.md. Pure Dart — no Flutter imports — so it is unit-testable.
library;

import 'dart:convert';

/// One entry of models.json: a downloadable (gzipped) model file.
class ModelEntry {
  const ModelEntry({
    required this.languages,
    required this.model,
    required this.version,
  });

  /// Codes this file is offered for (helpers: `tinylid`, `tinypar`, `silero-vad`).
  final List<String> languages;

  /// Direct download URL (gzipped).
  final String model;

  /// Lowest `tinyasr_version()` allowed to use this file.
  final int version;

  /// True for the helper models, which are not speech languages.
  static const helpers = {'tinylid', 'tinypar', 'silero-vad'};
  bool get isHelper => languages.length == 1 && helpers.contains(languages.first);

  factory ModelEntry.fromJson(Map<String, dynamic> json) {
    return ModelEntry(
      languages: [
        for (final l in (json['languages'] as List)) l as String,
      ],
      model: json['model'] as String,
      version: (json['version'] as num).toInt(),
    );
  }
}

/// The cached models.json, refetched ~once a day by [ModelManager].
class ModelsManifest {
  const ModelsManifest(this.entries);

  final List<ModelEntry> entries;

  static const url =
      'https://huggingface.co/TelegramMessenger/TinyASR/resolve/main/models.json';

  factory ModelsManifest.parse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! List) {
      throw const FormatException('models.json: expected a JSON array');
    }
    return ModelsManifest([
      for (final e in decoded)
        ModelEntry.fromJson(e as Map<String, dynamic>),
    ]);
  }

  /// Normalizes a code the way the docs prescribe: case-insensitive, `_` == `-`.
  static String normalizeCode(String code) =>
      code.toLowerCase().replaceAll('_', '-');

  /// Per-code resolution: for each code, the entry with the highest `version`
  /// that is <= [libraryVersion]. Same version: the first entry wins.
  ///
  /// Keys are the normalized codes, values the chosen entry.
  Map<String, ModelEntry> resolve(int libraryVersion) {
    final best = <String, ModelEntry>{};
    for (final entry in entries) {
      if (entry.version > libraryVersion) continue; // newer file than we understand
      for (final rawCode in entry.languages) {
        final code = normalizeCode(rawCode);
        final current = best[code];
        if (current == null || entry.version > current.version) {
          best[code] = entry;
        }
      }
    }
    return best;
  }

  /// Base language of a code: the part before the first `-` or `_`.
  static String baseOf(String code) {
    final normalized = normalizeCode(code);
    final cut = normalized.indexOf(RegExp('[-_]'));
    return cut < 0 ? normalized : normalized.substring(0, cut);
  }
}

/// One row for a language picker: a base language plus its variants, in file
/// order, first variant is the default.
class LanguageGroup {
  const LanguageGroup({required this.base, required this.codes});

  final String base;

  /// Variants (normalized codes); `codes.first` is the default.
  final List<String> codes;

  String get defaultCode => codes.first;
}

/// Builds the picker list from a resolved map: one row per base language,
/// user's preferred languages first (in their order), then file order.
/// Helpers (tinylid, ...) are excluded.
List<LanguageGroup> groupLanguages(
  Map<String, ModelEntry> resolved, {
  List<String> preferred = const [],
}) {
  final buckets = <String, List<String>>{};
  final order = <String>[];
  for (final entry in resolved.values) {
    for (final rawCode in entry.languages) {
      final code = ModelsManifest.normalizeCode(rawCode);
      if (ModelEntry.helpers.contains(code)) continue;
      final base = ModelsManifest.baseOf(code);
      final bucket = buckets.putIfAbsent(base, () {
        order.add(base);
        return <String>[];
      });
      if (!bucket.contains(code)) bucket.add(code);
    }
  }

  final preferredBases = [
    for (final p in preferred) ModelsManifest.baseOf(ModelsManifest.normalizeCode(p)),
  ];
  String bucketKey(String base) {
    final i = preferredBases.indexOf(base);
    return i < 0 ? '~$base' : String.fromCharCode(0x21 + i).padLeft(2, '0');
  }

  order.sort((a, b) => bucketKey(a).compareTo(bucketKey(b)));
  return [
    for (final base in order) LanguageGroup(base: base, codes: buckets[base]!),
  ];
}

/// Candidate order for tinylid auto-detection, most likely first, no repeats:
/// enabled keyboard languages first, then app language, system languages,
/// country's main language, hand-downloaded ones. Anything not present in the
/// resolved map is dropped; if only one remains, return it and skip detection.
List<String> detectionCandidates({
  required Map<String, ModelEntry> resolved,
  List<String> enabledKeyboardLanguages = const [],
  String? appLanguage,
  List<String> systemLanguages = const [],
  String? countryMainLanguage,
  List<String> downloadedLanguages = const [],
}) {
  final raw = <String>[
    ...enabledKeyboardLanguages,
    if (appLanguage != null) appLanguage,
    ...systemLanguages,
    if (countryMainLanguage != null) countryMainLanguage,
    ...downloadedLanguages,
  ];
  final seen = <String>{};
  final result = <String>[];
  for (final candidate in raw) {
    final code = ModelsManifest.normalizeCode(candidate);
    if (seen.add(code) && resolved.containsKey(code) && !ModelEntry.helpers.contains(code)) {
      result.add(code);
    }
  }
  return result;
}
