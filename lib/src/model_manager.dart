/// On-demand model downloads (HuggingFace), gunzip, atomic swap, and the
/// models.json cache, following the rules in INTEGRATION.md:
///
/// - unpack to a temporary file, then rename;
/// - keep using the old file until the new one is ready (download to .tmp first);
/// - remember the link + version of each unpacked file; a different link from
///   resolve() means an update;
/// - drop files no code resolves to anymore;
/// - check the saved version <= tinyasr_version() before loading.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'models_manifest.dart';

class TinyAsrModelException implements Exception {
  TinyAsrModelException(this.message);
  final String message;
  @override
  String toString() => 'TinyAsrModelException: $message';
}

/// What is stored on disk for one unpacked file.
class DownloadedModel {
  const DownloadedModel({required this.path, required this.version, required this.url});
  final String path;
  final int version;
  final String url;

  Map<String, dynamic> toJson() => {'path': path, 'version': version, 'url': url};

  static DownloadedModel fromJson(Map<String, dynamic> json) => DownloadedModel(
        path: json['path'] as String,
        version: (json['version'] as num).toInt(),
        url: json['url'] as String,
      );
}

/// Manages models.json and the downloaded .tzf / .onnx / .tpar files under
/// `<app support>/tinyasr_models/`.
class ModelManager {
  ModelManager({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  Directory? _dir;

  /// models.json is refetched at most once a day; [refetchManifest] forces it.
  static const _manifestMaxAge = Duration(hours: 24);

  Future<Directory> get directory async {
    if (_dir != null) return _dir!;
    final support = await getApplicationSupportDirectory();
    final dir = Directory(p.join(support.path, 'tinyasr_models'));
    await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  File get _manifestFile => File.fromUri(Uri.file(p.join(_dir!.path, 'models.json')));
  File get _stateFile => File.fromUri(Uri.file(p.join(_dir!.path, 'state.json')));

  /// Loads the cached manifest, or downloads it if missing/stale.
  Future<ModelsManifest> manifest({bool refetch = false}) async {
    await directory;
    if (!refetch) {
      final file = _manifestFile;
      if (await file.exists()) {
        final stat = await file.stat();
        if (DateTime.now().difference(stat.modified) < _manifestMaxAge) {
          try {
            return ModelsManifest.parse(await file.readAsString());
          } catch (_) {
            // Corrupted cache: fall through to refetch.
          }
        }
      }
    }
    return refetchManifest();
  }

  /// Downloads models.json unconditionally and caches it.
  Future<ModelsManifest> refetchManifest() async {
    await directory;
    final response = await _client.get(Uri.parse(ModelsManifest.url));
    if (response.statusCode != 200) {
      throw TinyAsrModelException('models.json download failed (HTTP ${response.statusCode})');
    }
    final manifest = ModelsManifest.parse(response.body);
    await _manifestFile.writeAsString(response.body, flush: true);
    return manifest;
  }

  Future<Map<String, DownloadedModel>> _readState() async {
    await directory;
    final file = _stateFile;
    if (!await file.exists()) return {};
    try {
      final decoded = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return decoded.map((k, v) => MapEntry(k, DownloadedModel.fromJson(v as Map<String, dynamic>)));
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeState(Map<String, DownloadedModel> state) async {
    await directory;
    await _stateFile.writeAsString(jsonEncode(state.map((k, v) => MapEntry(k, v.toJson()))), flush: true);
  }

  /// Downloads [url] (.gz) into [destPath] uncompressed. The downloaded file goes
  /// to `<destPath>.new` and is renamed over [destPath] at the end, so a failure
  /// never destroys the previous model.
  Future<void> _downloadAndUnpack(String url, String destPath) async {
    final newPath = '$destPath.new';
    final gz = File('$destPath.gz.tmp');
    try {
      final response = await _client.send(http.Request('GET', Uri.parse(url)));
      if (response.statusCode != 200) {
        throw TinyAsrModelException('Download failed (HTTP ${response.statusCode}): $url');
      }
      await response.stream.pipe(gz.openWrite());
      final bytes = gzip.decode(await gz.readAsBytes());
      await File(newPath).writeAsBytes(bytes, flush: true);
      await File(newPath).rename(destPath);
    } catch (e) {
      // Clean partial downloads; the old model stays usable.
      for (final f in [File(newPath), gz]) {
        if (await f.exists()) await f.delete();
      }
      if (e is TinyAsrModelException) rethrow;
      throw TinyAsrModelException('Download failed: $url ($e)');
    }
    if (await gz.exists()) await gz.delete();
  }

  /// Ensures the file for [entry] is on disk and current; returns its path.
  ///
  /// [libraryVersion] is `tinyasr_version()`. Files newer than the library are
  /// never downloaded (see the version rule). A changed link means an update:
  /// the new file is downloaded alongside, then swapped in.
  Future<DownloadedModel> ensure(ModelEntry entry, int libraryVersion) async {
    if (entry.version > libraryVersion) {
      throw TinyAsrModelException(
        'Model ${entry.model} needs library version ≥ ${entry.version}, library is $libraryVersion',
      );
    }
    await directory;
    final state = await _readState();
    final key = entry.model;
    final fileName = p.basenameWithoutExtension(Uri.parse(entry.model).path); // strips .gz
    final path = p.join(_dir!.path, fileName);
    final current = state[key];

    if (current != null && current.url == entry.model && current.version <= libraryVersion &&
        await File(current.path).exists()) {
      return current;
    }
    // Download next to the old file, then swap.
    await _downloadAndUnpack(entry.model, path);
    final updated = DownloadedModel(path: path, version: entry.version, url: entry.model);
    state[key] = updated;
    await _writeState(state);
    return updated;
  }

  /// Returns the on-disk model for [code] if it is downloaded and current,
  /// otherwise null. Useful for showing download state in settings UIs.
  Future<DownloadedModel?> statusOf(String code, {required int libraryVersion}) async {
    final resolved = (await manifest()).resolve(libraryVersion);
    final entry = resolved[ModelsManifest.normalizeCode(code)];
    if (entry == null) return null;
    final state = await _readState();
    final current = state[entry.model];
    if (current == null ||
        current.url != entry.model ||
        current.version > libraryVersion ||
        !await File(current.path).exists()) {
      return null;
    }
    return current;
  }

  /// Helper for speech models: resolves [code], ensures the silero-vad helper too,
  /// and returns (speechModel, vadModel). Call tinyasr_load_file with both.
  Future<({DownloadedModel speech, DownloadedModel vad})> ensureSpeech(
    String code, {
    required int libraryVersion,
  }) async {
    final resolved = (await manifest()).resolve(libraryVersion);
    final normalized = ModelsManifest.normalizeCode(code);
    final speechEntry = resolved[normalized];
    if (speechEntry == null || speechEntry.isHelper) {
      throw TinyAsrModelException('No speech model resolves for "$normalized" (library v$libraryVersion)');
    }
    final vadEntry = resolved['silero-vad'];
    if (vadEntry == null) {
      throw TinyAsrModelException('No silero-vad helper model resolves (library v$libraryVersion)');
    }
    final speech = await ensure(speechEntry, libraryVersion);
    final vad = await ensure(vadEntry, libraryVersion);
    return (speech: speech, vad: vad);
  }

  /// Downloads (if needed) and returns the tinylid language-ID model.
  Future<DownloadedModel> ensureTinylid(int libraryVersion) async {
    final resolved = (await manifest()).resolve(libraryVersion);
    final entry = resolved['tinylid'];
    if (entry == null) {
      throw TinyAsrModelException('No tinylid helper model resolves (library v$libraryVersion)');
    }
    return ensure(entry, libraryVersion);
  }

  /// Downloads (if needed) and returns the optional tinypar paragraph model.
  Future<DownloadedModel> ensureTinyPar(int libraryVersion) async {
    final resolved = (await manifest()).resolve(libraryVersion);
    final entry = resolved['tinypar'];
    if (entry == null) {
      throw TinyAsrModelException('No tinypar helper model resolves (library v$libraryVersion)');
    }
    return ensure(entry, libraryVersion);
  }

  /// Deletes the speech pack resolved for [code] (e.g. `en-ru-uk.tzf`, shared by
  /// all languages of that pack) from disk and state. The silero-vad helper is
  /// kept. Returns bytes freed.
  Future<int> uninstall(String code, {required int libraryVersion}) async {
    final resolved = (await manifest()).resolve(libraryVersion);
    final entry = resolved[ModelsManifest.normalizeCode(code)];
    if (entry == null) return 0;
    final state = await _readState();
    var freed = 0;
    final current = state.remove(entry.model);
    if (current != null) {
      final file = File(current.path);
      if (await file.exists()) {
        freed += await file.length();
        await file.delete();
      }
    }
    await _writeState(state);
    return freed;
  }

  /// Deletes files no resolved code uses anymore. Returns bytes freed.
  Future<int> prune(int libraryVersion) async {
    final resolved = (await manifest()).resolve(libraryVersion);
    final keep = {for (final e in resolved.values) e.model};
    final state = await _readState();
    var freed = 0;
    final next = <String, DownloadedModel>{};
    for (final entry in state.entries) {
      if (keep.contains(entry.key) && await File(entry.value.path).exists()) {
        next[entry.key] = entry.value;
        continue;
      }
      final file = File(entry.value.path);
      if (await file.exists()) {
        freed += await file.length();
        await file.delete();
      }
    }
    await _writeState(next);
    return freed;
  }

  Future<void> dispose() async => _client.close();
}
