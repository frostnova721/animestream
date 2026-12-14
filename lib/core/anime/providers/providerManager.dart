import 'dart:convert';

import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/data/providers.dart';
import 'package:animestream/core/network/network.dart';

class ProviderManager {
  ProviderManager({Uri? repository})
    : baseUri = repository ?? defaultRepository;

  static final defaultRepository = Uri.parse(
    'https://raw.githubusercontent.com/frostnova721/provins/main/',
  );

  final Uri baseUri;

  Uri providerUrl(String identifier) {
    validateIdentifier(identifier);
    return baseUri.resolve('providers/$identifier.eira');
  }

  /// Accept an HTTPS directory, a direct index.json URL, or a GitHub repository.
  static Uri parseRepository(String input) {
    var url = Uri.tryParse(input.trim());
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        url.hasQuery ||
        url.hasFragment) {
      throw const FormatException(
        'Enter an HTTPS URL without credentials, query or fragment.',
      );
    }
    final segments = url.pathSegments.toList();
    if (segments.isNotEmpty && segments.last.isEmpty) segments.removeLast();
    if (url.host == 'github.com') {
      if (segments.length == 2) {
        segments.add('main');
      } else if (segments.length >= 4 &&
          (segments[2] == 'tree' || segments[2] == 'blob')) {
        segments.removeAt(2);
      } else {
        throw const FormatException(
          'Use a GitHub repository, branch or index.json link.',
        );
      }
      if (segments[1].endsWith('.git')) {
        segments[1] = segments[1].substring(0, segments[1].length - 4);
      }
      url = Uri.https('raw.githubusercontent.com', segments.join('/'));
    }
    if (segments.isNotEmpty && segments.last == 'index.json') {
      return url.resolve('.');
    }
    return url.path.endsWith('/') ? url : url.replace(path: '${url.path}/');
  }

  static void validateIdentifier(String id) {
    if (!RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) || id.endsWith('_inbuilt')) {
      throw const FormatException(
        'Use letters, numbers, underscores or hyphens in the provider filename. The _inbuilt suffix is reserved.',
      );
    }
  }

  final _providersPreferences = ProvidersPreferences();

  /// Get the saved(Installed) provider's code.
  Future<String?> getSavedProviderCode(String providerIdentifier) async {
    return (await _providersPreferences.getProvider(providerIdentifier))?.code;
  }

  /// Get the list of all saved providers.
  Future<List<ProviderDetails>> getSavedProviders() async {
    return await _providersPreferences.listAllProviders();
  }

  /// Save/Install a provider.
  Future<void> saveProvider(ProviderDetails provider) async {
    return await _providersPreferences.saveProvider(provider);
  }

  /// Remove/Uninstall a provider.
  Future<void> removeProvider(ProviderDetails provider) async {
    return await _providersPreferences.removeProvider(provider.identifier);
  }

  /// Fetch the code for the provider from the repo.
  Future<String?> fetchProviderCode(String providerIdentifier) async {
    final res = await get(providerUrl(providerIdentifier));
    return res.statusCode == 200 ? res.body : null;
  }

  Future<List<ProviderDetails>> fetchProvidersRepo() async {
    final response = await get(baseUri.resolve('index.json'));
    if (response.statusCode != 200) {
      throw Exception('Provider catalog returned HTTP ${response.statusCode}.');
    }
    final rows = jsonDecode(response.body);
    if (rows is! List) throw const FormatException('Invalid provider catalog.');
    final ids = <String>{};
    return rows.map((row) {
      if (row is! Map<String, dynamic>) {
        throw const FormatException('Invalid provider entry.');
      }
      final item = ProviderDetails.fromMap({...row, 'code': null});
      validateIdentifier(item.identifier);
      if (!ids.add(item.identifier)) {
        throw FormatException('Duplicate provider ID: ${item.identifier}');
      }
      return item;
    }).toList();
  }
}
