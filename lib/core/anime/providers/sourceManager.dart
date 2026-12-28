import 'package:animestream/core/anime/providers/anikoto.dart';
import 'package:animestream/core/anime/providers/animegg.dart';
import 'package:animestream/core/anime/providers/animeonsen.dart';
import 'package:animestream/core/anime/providers/animepahe.dart';
import 'package:animestream/core/anime/providers/anizone.dart';
import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/anime/providers/providerManager.dart';
import 'package:animestream/core/anime/providers/providerPlugin.dart';
import 'package:animestream/core/anime/providers/models.dart';
import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/ui/models/widgets/cloudflare_verification.dart';
import 'package:flutter/material.dart';

/// This Singleton manages all the sources/providers
/// Contains the list of sources and methods to interact with them
class SourceManager {
  SourceManager._();

  static final SourceManager instance = SourceManager._();

  static final _undownloadableSources = [
    //uses mpd which needs ffmpeg to download (makes the app bulky :< )
    // "animeonsen",
  ];

  final List<ProviderDetails> inbuiltSources = [
    "AnimeOnsen",
    "AniZone",
    "Anikoto",
    "Animegg",
    "AnimePahe",
  ]
      .map((e) => ProviderDetails(
          name: e,
          identifier: e.toLowerCase() + "_inbuilt",
          version: "0.0.0.0",
          supportDownloads: !_undownloadableSources.contains(e.toLowerCase())))
      .toList();

  final List<ProviderDetails> _sources = [];
  final _plugins = <String, Future<ProviderPlugin>>{};
  final _manager = ProviderManager();

  List<ProviderDetails> get sources => _sources;

  void _unload(String identifier) {
    _plugins.remove(identifier)?.then((plugin) => plugin.dispose(), onError: (Object _) {});
  }

  Future<void> loadProviders() async {
    final providers = await _manager.getSavedProviders();
    for (final id in _plugins.keys.toList()) {
      _unload(id);
    }
    _sources
      ..clear()
      ..addAll(inbuiltSources)
      ..addAll(providers);
  }

  Future<void> installProvider(String identifier, String source, {ProviderDetails? listing}) async {
    ProviderManager.validateIdentifier(identifier);
    if (listing != null && listing.identifier != identifier) {
      throw const FormatException('Provider ID does not match its catalog entry.');
    }
    final issue = listing?.compatibilityIssue;
    if (issue != null) throw FormatException(issue);
    final plugin = await ProviderPlugin.load(source);
    final details = listing?.copyWith(code: source) ?? ProviderDetails(
      name: plugin.providerName,
      identifier: identifier,
      version: 'local',
      code: source,
      supportDownloads: true,
    );
    try {
      await _manager.saveProvider(details);
    } catch (_) {
      plugin.dispose();
      rethrow;
    }
    _unload(identifier);
    _plugins[identifier] = Future.value(plugin);
    _sources.removeWhere((item) => item.identifier == identifier);
    _sources.add(details);
  }

  Future<void> uninstallProvider(ProviderDetails provider) async {
    await _manager.removeProvider(provider);
    _unload(provider.identifier);
    _sources.removeWhere((item) => item.identifier == provider.identifier);
  }

  Future<List<Map<String, String?>>> searchInSource(String source, String query) async {
    if (query.isEmpty) throw new Exception("ERR_EMPTY_QUERY");
    final searchResults = await (await _getProvider(source)).search(query);
    return searchResults;
  }

  Future<List<EpisodeDetails>> getAnimeEpisodes(String source, String link, {bool dub = false}) async {
    final info = await (await _getProvider(source)).getAnimeEpisodeLink(link, dub: dub);

    /// should be list of map corresponding to values of [EpisodeList]
    return info.map((e) => EpisodeDetails.fromMap(e)).toList();
  }

  Future<void> getDownloadSources(String source, String episodeUrl, Function(List<VideoStream>, bool) updateFunction,
      {bool dub = false, String? metadata}) async {
    await (await _getProvider(source)).getDownloadSources(episodeUrl, updateFunction, dub: dub, metadata: metadata);
  }

  Future<void> getStreams(String source, String episodeId, void Function(List<VideoStream>, bool) updateFunction,
      {bool dub = false, String? metadata}) async {
    await (await _getProvider(source)).getStreams(episodeId, updateFunction, dub: dub, metadata: metadata);
  }

  Future<AnimeProvider> _getProvider(String identifier) async {
    if (identifier.endsWith('_inbuilt')) return getClass(identifier);
    final source = _sources.where((item) => item.identifier == identifier).firstOrNull?.code;
    if (source == null) return getClass(identifier);
    final pending = _plugins.putIfAbsent(identifier, () => ProviderPlugin.load(source));
    try {
      return await pending;
    } catch (_) {
      if (identical(_plugins[identifier], pending)) _plugins.remove(identifier);
      rethrow;
    }
  }
}

final Map<String, AnimeProvider> sources = {
  "animepahe": AnimePahe(promptVerification: promptCloudflareVerification),
  "animeonsen": AnimeOnsen(),
  "anizone": AniZone(),
  "animegg": Animegg(),
  "anikoto": Anikoto(),
};

AnimeProvider getClass(String source) {
  final match = sources[source.replaceAll("_inbuilt", "")]; // for ignoring _inbuilt suffix
  if (match == null) {
    throw Exception("Invalid Source!");
  }

  return match;
}

List<DropdownMenuEntry> getSourceDropdownList() {
  List<DropdownMenuEntry> widget = [];
  final sources = SourceManager.instance.sources;
  int count = 0;
  for (final source in sources) {
    widget.add(
      DropdownMenuEntry(
        value: source,
        label: "${source.name}${source.version == "0.0.0.0" ? "" : " [Plugin]"}",
        trailingIcon:
            source.identifier == currentUserSettings?.preferredProvider ? Icon(Icons.star_border_rounded) : null,
        style: ButtonStyle(
          foregroundColor: WidgetStatePropertyAll(appTheme.textMainColor),
          textStyle: WidgetStatePropertyAll(
            TextStyle(
              color: appTheme.textMainColor,
              fontFamily: "Rubik",
              fontSize: 18,
            ),
          ),
        ),
      ),
    );
    count = count++;
  }
  return widget;
}
