import 'dart:convert';

import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/anime/providers/sourceManager.dart';
import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/core/data/settings.dart';
import 'package:animestream/core/data/models/settingsModel.dart';
import 'package:animestream/core/anime/providers/providerManager.dart';
import 'package:animestream/ui/models/widgets/loader.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class PluginPage extends StatefulWidget {
  const PluginPage({super.key, this.repository});

  final ProviderManager? repository;

  @override
  State<PluginPage> createState() => _PluginPageState();
}

class _PluginPageState extends State<PluginPage> {
  final _manager = SourceManager.instance;
  late ProviderManager _repository;
  List<ProviderDetails>? _catalog;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (kReleaseMode) return;
    final saved = currentUserSettings?.providerRepository;
    _repository =
        widget.repository ??
        ProviderManager(
          repository: saved == null
              ? null
              : ProviderManager.parseRepository(saved),
        );
    _refresh();
  }

  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editRepository() async {
    final form = GlobalKey<FormState>();
    var input = _repository.baseUri.toString();
    final selected = await showDialog<Uri>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Provider repository'),
        scrollable: true,
        content: Form(
          key: form,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Use a GitHub repository (main branch), an HTTPS folder or its index.json link.',
              ),
              const SizedBox(height: 16),
              TextFormField(
                initialValue: input,
                keyboardType: TextInputType.url,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Repository URL',
                  hintText: 'https://github.com/owner/repo',
                  errorMaxLines: 3,
                  border: OutlineInputBorder(),
                ),
                onChanged: (value) => input = value,
                validator: (value) {
                  try {
                    ProviderManager.parseRepository(value ?? '');
                    return null;
                  } on FormatException catch (error) {
                    return error.message;
                  }
                },
              ),
              const SizedBox(height: 12),
              const Text(
                'Only install providers you trust. Their scripts run in AnimeStream and can make network requests.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () =>
                Navigator.pop(context, ProviderManager.defaultRepository),
            child: const Text('Use Provins'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (form.currentState!.validate()) {
                Navigator.pop(context, ProviderManager.parseRepository(input));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (!mounted || selected == null || selected == _repository.baseUri) {
      return;
    }
    final next = ProviderManager(repository: selected);
    List<ProviderDetails>? catalog;
    if (selected != ProviderManager.defaultRepository) {
      try {
        catalog = await next.fetchProvidersRepo().timeout(
          const Duration(seconds: 15),
        );
      } catch (_) {
        throw const FormatException(
          'Could not load a valid index.json. Your repository was not changed.',
        );
      }
    }
    if (!mounted) return;
    await Settings().writeSettings(
      SettingsModel(providerRepository: selected.toString()),
    );
    if (!mounted) return;
    setState(() {
      _repository = next;
      _catalog = catalog;
      _loading = catalog == null;
    });
    if (catalog == null) await _refresh();
  }

  Future<bool> _confirm(String action, String name, {String? message}) async {
    return await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('$action $name?'),
            scrollable: true,
            content: message == null ? null : Text(message),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> _install(ProviderDetails item) async {
    final repository = _repository;
    if (!await _confirm(
      'Install',
      item.name,
      message:
          'AnimeStream will run code from this URL.\n\n${repository.providerUrl(item.identifier)}',
    ))
      return;
    final source = await repository.fetchProviderCode(item.identifier);
    if (source == null) throw Exception('Could not download ${item.name}.');
    await _manager.installProvider(item.identifier, source, listing: item);
  }

  Future<void> _import() async {
    final file = await FilePicker.pickFile();
    if (file == null || !mounted) return;
    if (!file.name.toLowerCase().endsWith('.eira')) {
      throw const FormatException('Select a .eira provider file.');
    }
    final id = file.name.substring(0, file.name.length - 5);
    ProviderManager.validateIdentifier(id);
    final existing = _manager.sources
        .where((item) => item.identifier == id)
        .firstOrNull;
    if (existing != null && !await _confirm('Replace', existing.name)) return;
    final source = utf8.decode(await file.readAsBytes());
    await _manager.installProvider(id, source);
  }

  Future<void> _remove(ProviderDetails item) async {
    if (!await _confirm('Remove', item.name)) return;
    await _manager.uninstallProvider(item);
    if (currentUserSettings?.preferredProvider == item.identifier) {
      await Settings().writeSettings(
        SettingsModel(
          preferredProvider: _manager.inbuiltSources.first.identifier,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final installed = _manager.sources
        .where((item) => !item.identifier.endsWith('_inbuilt'))
        .toList();
    final ids = installed.map((item) => item.identifier).toSet();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    BackButton(color: appTheme.textMainColor),
                    const Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(left: 10),
                        child: Text(
                          'Manage Providers [Beta]',
                          style: TextStyle(
                            fontFamily: 'Rubik',
                            fontWeight: FontWeight.bold,
                            fontSize: 20,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Import .eira provider',
                      onPressed: _busy ? null : () => _run(_import),
                      icon: Icon(
                        Icons.science_sharp,
                        size: 25,
                        color: appTheme.textMainColor,
                      ),
                    ),
                  ],
                ),
              ),
              TabBar(
                labelColor: appTheme.accentColor,
                indicatorColor: appTheme.accentColor,
                unselectedLabelColor: appTheme.textSubColor,
                labelStyle: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: 'NotoSans',
                  fontSize: 17,
                ),
                tabs: const [
                  Tab(text: 'Installed'),
                  Tab(text: 'Available'),
                ],
              ),
              if (_busy) LinearProgressIndicator(color: appTheme.accentColor),
              Expanded(
                child: TabBarView(
                  children: [
                    _list(installed, installed: true),
                    _available(ids),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _refresh() async {
    if (!_loading) setState(() => _loading = true);
    final repository = _repository;
    List<ProviderDetails>? result;
    try {
      result = await repository.fetchProvidersRepo().timeout(
        const Duration(seconds: 15),
      );
    } catch (_) {
      // The installed list and local imports stay usable offline.
      result = null;
    }
    if (!mounted || !identical(repository, _repository)) return;
    setState(() {
      _catalog = result;
      _loading = false;
    });
  }

  Widget _available(Set<String> ids) {
    final url = _repository.baseUri;
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.link),
          title: Text(
            url == ProviderManager.defaultRepository
                ? 'Provins'
                : 'Custom repository',
          ),
          subtitle: Text(
            url.toString(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: _busy ? null : () => _run(_editRepository),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                tooltip: 'Change repository',
                icon: const Icon(Icons.edit_outlined),
                onPressed: _busy ? null : () => _run(_editRepository),
              ),
              IconButton(
                tooltip: 'Refresh catalog',
                icon: const Icon(Icons.refresh),
                onPressed: _loading || _busy ? null : _refresh,
              ),
            ],
          ),
        ),
        Expanded(child: _catalogList(ids)),
      ],
    );
  }

  Widget _catalogList(Set<String> ids) {
    if (_loading) {
      return Center(child: AnimeStreamLoading(color: appTheme.accentColor));
    }
    if (_catalog == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Could not load the provider catalog.'),
            TextButton(
              onPressed: _busy ? null : _refresh,
              child: const Text('Retry'),
            ),
          ],
        ),
      );
    }
    final available = _catalog!
        .where((item) => !ids.contains(item.identifier))
        .toList();
    return _list(available, installed: false);
  }

  Widget _list(List<ProviderDetails> items, {required bool installed}) {
    if (items.isEmpty) {
      return Center(
        child: Text(
          installed
              ? 'No providers installed.'
              : 'No more providers available.',
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final placeholder = Icon(
          Icons.extension_outlined,
          color: appTheme.textSubColor,
        );
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(20),
            color: appTheme.backgroundSubColor,
          ),
          clipBehavior: Clip.hardEdge,
          child: Row(
            children: [
              SizedBox.square(
                dimension: 75,
                child: item.icon == null
                    ? placeholder
                    : ClipRRect(
                        borderRadius: BorderRadius.circular(15),
                        child: CachedNetworkImage(
                          imageUrl: item.icon!,
                          fit: BoxFit.cover,
                          errorWidget: (_, __, ___) => placeholder,
                        ),
                      ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        item.version == 'local' ? 'Local' : 'v${item.version}',
                      ),
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 10),
                child: TextButton(
                  style: TextButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(13),
                    ),
                    backgroundColor: appTheme.accentColor,
                    foregroundColor: appTheme.onAccent,
                  ),
                  onPressed: _busy
                      ? null
                      : () => _run(
                          () => installed ? _remove(item) : _install(item),
                        ),
                  child: Text(installed ? 'Remove' : 'Install'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
