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
import 'package:flutter/material.dart';

class PluginPage extends StatefulWidget {
  const PluginPage({super.key, this.repository});

  final ProviderManager? repository;

  @override
  State<PluginPage> createState() => _PluginPageState();
}

class _PluginPageState extends State<PluginPage> with SingleTickerProviderStateMixin {
  final _manager = SourceManager.instance;
  late ProviderManager _repository;
  List<ProviderDetails>? _catalog;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    final saved = currentUserSettings?.providerRepository;
    _tabController = TabController(length: 2, vsync: this);
    _repository =
        widget.repository ?? ProviderManager(repository: saved == null ? null : ProviderManager.parseRepository(saved));
    if (_repository.baseUri != null) {
      _loading = true;
      _refresh();
    }
  }

  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _editRepository() async {
    final form = GlobalKey<FormState>();
    var input = _repository.baseUri?.toString() ?? '';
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
              const Text('Use a GitHub repository (main branch), an HTTPS folder or its index.json link.'),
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
                'Only install providers you trust. Their scripts run in animestream and can make network requests.',
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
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
    final List<ProviderDetails> catalog;
    try {
      catalog = await next.fetchProvidersRepo().timeout(const Duration(seconds: 15));
    } catch (_) {
      throw const FormatException('Could not load a valid index.json. Your repository was not changed.');
    }
    if (!mounted) return;
    await Settings().writeSettings(SettingsModel(providerRepository: selected.toString()));
    if (!mounted) return;
    setState(() {
      _repository = next;
      _catalog = catalog;
      _loading = false;
    });
  }

  Future<bool> _confirm(String action, String name, {String? message}) async {
    return await showDialog<bool>(
          context: context,
          useRootNavigator: false,
          builder: (context) => AlertDialog(
            title: Text('$action $name?'),
            scrollable: true,
            content: message == null ? null : Text(message),
            actions: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
              FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
            ],
          ),
        ) ??
        false;
  }

  String _version(String value) => value == 'local'
      ? 'Local'
      : value.startsWith('v')
      ? value
      : 'v$value';

  String _releaseInfo(ProviderDetails item, ProviderDetails? current) {
    final notes = item.changelog;
    return [
      if (current != null) '${_version(current.version)} → ${_version(item.version)}',
      if (current != null && current.repositoryUrl == null)
        'The original repository is unknown. Verify the URL before updating.',
      'AnimeStream will run code from this URL.\n${_repository.providerUrl(item.identifier)}',
      if (notes != null && notes.isNotEmpty) 'What’s new\n$notes',
    ].join('\n\n');
  }

  Future<void> _install(ProviderDetails item, {ProviderDetails? current}) async {
    if (!await _confirm(
      current == null ? 'Install' : 'Update',
      current?.name ?? item.name,
      message: _releaseInfo(item, current),
    ))
      return;
    await _downloadAndInstall(item);
  }

  Future<void> _updateAll(List<ProviderDetails> installed, Map<String, ProviderDetails> updates) async {
    final summary = [
      for (final current in installed)
        if (updates[current.identifier] case final next?)
          '${current.name}\n${_releaseInfo(next, current)}',
    ].join('\n\n');
    if (!await _confirm('Update', 'all compatible providers', message: summary)) return;
    for (final item in updates.values) {
      await _downloadAndInstall(item);
    }
  }

  Future<void> _downloadAndInstall(ProviderDetails item) async {
    final issue = item.compatibilityIssue;
    if (issue != null) throw FormatException(issue);
    final repository = _repository;
    final source = await repository.fetchProviderCode(item.identifier).timeout(const Duration(seconds: 15));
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
    final existing = _manager.sources.where((item) => item.identifier == id).firstOrNull;
    if (existing != null && !await _confirm('Replace', existing.name)) return;
    final source = utf8.decode(await file.readAsBytes());
    await _manager.installProvider(id, source);
  }

  Future<void> _remove(ProviderDetails item) async {
    if (!await _confirm('Remove', item.name)) return;
    await _manager.uninstallProvider(item);
    if (currentUserSettings?.preferredProvider == item.identifier) {
      await Settings().writeSettings(SettingsModel(preferredProvider: _manager.inbuiltSources.first.identifier));
    }
  }

  late final TabController _tabController;

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Widget _providerTabs() {
    Widget tab(IconData icon, String label) => Tab(
      height: 48,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          // Icon(icon, size: 19),
          // const SizedBox(width: 8),
          Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
        ],
      ),
    );

    return Container(
      constraints: const BoxConstraints(maxWidth: 440),
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(color: appTheme.backgroundSubColor, shape: const StadiumBorder()),
      child: TabBar(
        controller: _tabController,
        dividerHeight: 0,
        labelPadding: const EdgeInsets.symmetric(horizontal: 6),
        labelStyle: const TextStyle(fontFamily: 'Rubik', fontSize: 15, fontWeight: FontWeight.bold),
        labelColor: appTheme.onAccent,
        unselectedLabelColor: appTheme.textSubColor,
        indicatorSize: TabBarIndicatorSize.tab,
        indicator: ShapeDecoration(color: appTheme.accentColor, shape: const StadiumBorder()),
        splashBorderRadius: BorderRadius.circular(24),
        tabs: [tab(Icons.extension_rounded, 'Installed'), tab(Icons.explore_outlined, 'Available')],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final installed = _manager.sources.where((item) => !item.identifier.endsWith('_inbuilt')).toList();
    final ids = installed.map((item) => item.identifier).toSet();
    return Scaffold(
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
                        style: TextStyle(fontFamily: 'Rubik', fontWeight: FontWeight.bold, fontSize: 20),
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Import .eira provider',
                    onPressed: _busy ? null : () => _run(_import),
                    icon: Icon(Icons.science_sharp, size: 25, color: appTheme.textMainColor),
                  ),
                ],
              ),
            ),
            _providerTabs(),
            if (_busy) LinearProgressIndicator(color: appTheme.accentColor),
            Expanded(
              child: TabBarView(controller: _tabController, children: [_installed(installed), _available(ids)]),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _refresh() async {
    if (!_loading) setState(() => _loading = true);
    final repository = _repository;
    List<ProviderDetails>? result;
    try {
      result = await repository.fetchProvidersRepo().timeout(const Duration(seconds: 15));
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

  Widget _installed(List<ProviderDetails> items) {
    if (items.isEmpty) return const Center(child: Text('No providers installed.'));
    if (_repository.baseUri == null) return _list(items, installed: true);
    final updates = _repository.availableUpdates(items, _catalog ?? const []);
    final compatible = Map.of(updates)..removeWhere((_, item) => item.compatibilityIssue != null);
    return Column(
      children: [
        Container(
          margin: EdgeInsets.symmetric(horizontal: 12),
          padding: EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: appTheme.backgroundSubColor.withAlpha(150),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Row(
            children: [
              Expanded(child: Text(
                _loading
                    ? 'Checking for updates…'
                    : _catalog == null
                    ? 'Could not check for updates.'
                    : updates.isEmpty
                    ? 'No updates found in this repository.'
                    : compatible.isEmpty
                    ? 'No compatible updates.'
                    : 'Updates available: ${compatible.length}',
                style: TextStyle(fontFamily: "Rubik"),
              )),
              IconButton(
                tooltip: 'Check for updates',
                onPressed: _loading || _busy ? null : _refresh,
                icon: const Icon(Icons.refresh),
              ),
              SizedBox(width: 4,),
              if(compatible.isNotEmpty)
              TextButton(
                onPressed: _busy || _loading ? null : () => _run(() => _updateAll(items, compatible)),
                child: const Text("Update All"),
                style: TextButton.styleFrom(
                  backgroundColor: appTheme.accentColor,
                  foregroundColor: appTheme.onAccent,
                  textStyle: TextStyle(fontFamily: "Rubik"),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: _list(items, installed: true, updates: updates)),
      ],
    );
  }

  Widget _available(Set<String> ids) {
    final url = _repository.baseUri;
    if (url == null) {
      return Center(
        child: FilledButton.icon(
          onPressed: _busy ? null : () => _run(_editRepository),
          icon: const Icon(Icons.add_link),
          label: const Text('Add repository'),
        ),
      );
    }
    return Column(
      children: [
        ListTile(
          leading: const Icon(Icons.link),
          title: const Text('Provider repository'),
          subtitle: Text(url.toString(), maxLines: 2, overflow: TextOverflow.ellipsis),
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
            TextButton(onPressed: _busy ? null : _refresh, child: const Text('Retry')),
          ],
        ),
      );
    }
    final available = _catalog!.where((item) => !ids.contains(item.identifier)).toList();
    return _list(available, installed: false);
  }

  Widget _list(
    List<ProviderDetails> items, {
    required bool installed,
    Map<String, ProviderDetails> updates = const {},
  }) {
    if (items.isEmpty) {
      return const Center(child: Text('No more providers available.'));
    }
    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        final update = updates[item.identifier];
        final issue = installed ? update?.compatibilityIssue : item.compatibilityIssue;
        final placeholder = Icon(Icons.extension_outlined, color: appTheme.textSubColor);
        return Container(
          margin: const EdgeInsets.only(bottom: 10),
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(20), color: appTheme.backgroundSubColor),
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
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                      ),
                      Text(
                        update == null
                            ? _version(item.version)
                            : '${_version(item.version)} → ${_version(update.version)}',
                      ),
                      if (issue != null) Text(issue, style: TextStyle(color: appTheme.textSubColor)),
                    ],
                  ),
                ),
              ),
              if (update != null)
                IconButton(
                  tooltip: 'Remove ${item.name}',
                  onPressed: _busy ? null : () => _run(() => _remove(item)),
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              Padding(
                padding: const EdgeInsets.only(right: 16),
                child: IconButton(
                  style: TextButton.styleFrom(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13)),
                    backgroundColor: appTheme.accentColor,
                    foregroundColor: appTheme.onAccent,
                  ),
                  onPressed: _busy || issue != null || (update != null && _loading)
                      ? null
                      : () => _run(() {
                          if (update != null) return _install(update, current: item);
                          return installed ? _remove(item) : _install(item);
                        }),
                  icon: Icon(
                    update != null
                        ? Icons.downloading_outlined
                        : installed
                        ? Icons.delete_outline_rounded
                        : Icons.download_rounded,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
