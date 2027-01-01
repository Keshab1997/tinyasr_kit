import 'package:flutter_test/flutter_test.dart';
import 'package:tinyasr_kit/tinyasr_kit.dart';

const _modelsJson = '''
[
  { "languages": ["tinylid"], "model": "https://hf/tinylid.bin.gz", "version": 10 },
  { "languages": ["tinypar"], "model": "https://hf/tinypar.tpar.gz", "version": 10 },
  { "languages": ["silero-vad"], "model": "https://hf/silero_vad.onnx.gz", "version": 10 },
  { "languages": ["en", "ru", "uk"], "model": "https://hf/en-ru-uk.tzf.gz", "version": 10 },
  { "languages": ["uk"], "model": "https://hf/uk-v11.tzf.gz", "version": 11 },
  { "languages": ["bn"], "model": "https://hf/bn.tzf.gz", "version": 10 },
  { "languages": ["bg", "sr", "sr-Latn", "hr"], "model": "https://hf/bg-sr-hr.tzf.gz", "version": 10 }
]
''';

void main() {
  group('ModelsManifest.parse / resolve', () {
    final manifest = ModelsManifest.parse(_modelsJson);

    test('parse keeps entries and normalizes nothing at this stage', () {
      expect(manifest.entries, hasLength(7));
    });

    test('resolve picks entry with highest version <= library version', () {
      final v10 = manifest.resolve(10);
      expect(v10['uk']!.model, 'https://hf/en-ru-uk.tzf.gz');

      final v11 = manifest.resolve(11);
      expect(v11['uk']!.model, 'https://hf/uk-v11.tzf.gz');
      expect(v11['en']!.model, 'https://hf/en-ru-uk.tzf.gz'); // en not in v11 file
      expect(v11['ru']!.model, 'https://hf/en-ru-uk.tzf.gz');
    });

    test('resolve normalizes case and underscores', () {
      final v10 = manifest.resolve(10);
      expect(v10.containsKey('sr-latn'), isTrue);
      expect(ModelsManifest.normalizeCode('SR_Latn'), 'sr-latn');
    });

    test('resolve ignores entries newer than the library', () {
      final v10 = manifest.resolve(10);
      expect(v10['uk']!.version, 10);
    });

    test('helpers resolve too', () {
      final v10 = manifest.resolve(10);
      expect(v10['silero-vad']!.model, 'https://hf/silero_vad.onnx.gz');
      expect(v10['tinylid']!.model, 'https://hf/tinylid.bin.gz');
    });

    test('bad payloads throw FormatException', () {
      expect(() => ModelsManifest.parse('{"a": 1}'), throwsFormatException);
      expect(() => ModelsManifest.parse('not json'), throwsA(isA<FormatException>()));
    });
  });

  group('groupLanguages', () {
    test('one row per base language, variants in file order, helpers excluded', () {
      final groups = groupLanguages(ModelsManifest.parse(_modelsJson).resolve(10));
      final byBase = {for (final g in groups) g.base: g};
      expect(byBase.keys, containsAll(['en', 'bn', 'sr']));
      expect(byBase.keys, isNot(contains('silero-vad')));
      expect(byBase['sr']!.codes, ['sr', 'sr-latn']);
      expect(byBase['sr']!.defaultCode, 'sr');
    });

    test('preferred languages come first', () {
      final groups = groupLanguages(
        ModelsManifest.parse(_modelsJson).resolve(10),
        preferred: ['bn'],
      );
      expect(groups.first.base, 'bn');
    });
  });

  group('detectionCandidates', () {
    final resolved = ModelsManifest.parse(_modelsJson).resolve(10);

    test('keyboard languages first, no repeats, unknown codes dropped', () {
      final candidates = detectionCandidates(
        resolved: resolved,
        enabledKeyboardLanguages: ['bn', 'en', 'xx'],
        appLanguage: 'en',
        systemLanguages: ['hi'], // not in models.json -> dropped
        countryMainLanguage: 'ru',
      );
      expect(candidates, ['bn', 'en', 'ru']);
    });

    test('empty input yields empty list', () {
      expect(detectionCandidates(resolved: resolved), isEmpty);
    });
  });
}
