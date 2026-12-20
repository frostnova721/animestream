import 'dart:async';

import 'package:animestream/core/app/logging.dart';
import 'package:eira_dart/eira_dart.dart';
import 'package:flutter/services.dart';

import 'models.dart';
import 'provinsSdk.dart';
import 'registers/html.dart';
import 'registers/http.dart';
import 'registers/json.dart';

class ProviderPlugin implements AnimeProvider {
  ProviderPlugin._(
    this._runtime,
    this.providerName,
    this._source,
    this._output,
  );

  final String _source;
  final _StreamOutput _output;
  final _overlaps = <ProviderPlugin>{};
  bool _disposed = false;

  final EiraRuntime _runtime;

  @override
  final String providerName;

  static final _modules = _loadModules();

  static Future<Map<String, String>> _loadModules() async => {
    for (final name in provinsModules)
      'provins.$name': await rootBundle.loadString(
        'lib/assets/provins/$name.eira',
      ),
  };

  static Future<ProviderPlugin> load(String source) async {
     Logs.app.log("[PROVINS] Loading provider...");
    final runtime = Eira.load(source, modules: await _modules);
    try {
       Logs.app.log("[PROVINS] Registering provins modules..");
      final output = _StreamOutput();
      runtime.registerSync('provins.models.emitStreams', output.emit);
      HttpRegisters.register(runtime);
      HtmlRegisters.register(runtime);
      JsonRegisters.register(runtime);
      if (runtime.start() != EiraStatus.done) {
        throw FormatException('Provider startup must finish synchronously.');
      }
      final name = runtime.cast('providerName');
      if (name is! String || name.trim().isEmpty) {
        throw FormatException('providerName() must return a nonempty Text.');
      }
      Logs.app.log("[PROVINS] Completed registering provins modules.");
      return ProviderPlugin._(runtime, name.trim(), source, output);
    } catch (_) {
      Logs.app.log("[PROVINS] Error registering provins modules.");
      runtime.dispose();
      rethrow;
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _output.clear();
    for (final plugin in _overlaps) {
      plugin.dispose();
    }
    _overlaps.clear();
    _runtime.dispose();
  }

  Future<List<Map<String, dynamic>>> _rows(
    String spell,
    List<Object?> args,
  ) async {
    final result = await _runtime.castAsync(spell, args);
    if (result is! List) {
      throw FormatException('$providerName.$spell must return a deck.');
    }
    return [for (final row in result) Map<String, dynamic>.from(row as Map)];
  }

  @override
  Future<List<Map<String, String?>>> search(String query) async {
    final results = await _rows('search', [query]);
    return [
      for (final result in results)
        {
          'name': result['name'] as String,
          'alias': result['alias'] as String,
          'imageUrl': result['imageUrl'] as String?,
        },
    ];
  }

  @override
  Future<List<Map<String, dynamic>>> getAnimeEpisodeLink(
    String aliasId, {
    bool dub = false,
  }) async {
    final episodes = await _rows('getAnimeEpisodeLink', [aliasId, dub]);
    for (final episode in episodes) {
      final number = episode['episodeNumber'];
      if (number is! num || !number.isFinite || number != number.truncate()) {
        throw FormatException(
          'Expected a whole episode number from $providerName.',
        );
      }
      episode['episodeNumber'] = number.toInt();
    }
    return episodes;
  }

  Future<void> _streams(
    String spell,
    String id,
    bool dub,
    String? metadata,
    Function(List<VideoStream>, bool) update,
  ) async {
    // Host callbacks carry no cast ID. Only simultaneous extractions need
    // another runtime, so an ongoing preload never blocks the selected episode.
    if (_output.update != null) {
      final other = await ProviderPlugin.load(_source);
      try {
        if (_disposed) throw StateError('Provider disposed');
        _overlaps.add(other);
        await other._streams(spell, id, dub, metadata, update);
      } finally {
        _overlaps.remove(other);
        other.dispose();
      }
      return;
    }

    _output.update = update;
    try {
      final rows = await _rows(spell, [id, dub, metadata]);
      _output.checkError();
      if (!_disposed) update(_StreamOutput.decode(rows), true);
    } finally {
      _output.clear();
    }
  }

  @override
  Future<void> getStreams(
    String episodeId,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) => _streams('getStreams', episodeId, dub, metadata, update);

  @override
  Future<void> getDownloadSources(
    String episodeUrl,
    Function(List<VideoStream>, bool) update, {
    bool dub = false,
    String? metadata,
  }) => _streams('getDownloadSources', episodeUrl, dub, metadata, update);
}

class _StreamOutput {
  void Function(List<VideoStream>, bool)? update;

  AsyncError? _error;

  void clear() {
    update = null;
    _error = null;
  }

  void checkError() {
    final error = _error;
    if (error != null) Error.throwWithStackTrace(error.error, error.stackTrace);
  }

  static List<VideoStream> decode(List rows) {
    return rows.map((raw) {
      final row = Map<String, dynamic>.from(raw as Map);
      final headers = row['customHeaders'];
      if (headers != null) {
        row['customHeaders'] = Map<String, String>.from(headers as Map);
      }
      return VideoStream.fromMap(row);
    }).toList();
  }

  Object? emit(List<Object?> args) {
    final callback = update;
    if (callback == null) {
      throw StateError('emitStreams requires an active stream request.');
    }
    final batch = decode(args.single as List);
    // Leave the native sync callback before invoking application code.
    if (batch.isEmpty) return null;
    scheduleMicrotask(() {
      if (update != callback || _error != null) return;
      try {
        callback(batch, false);
      } catch (error, stack) {
        // Surface listener failures through the request's Future.
        _error = AsyncError(error, stack);
      }
    });
    return null;
  }
}
