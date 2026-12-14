import 'package:animestream/core/anime/providers/providerDetails.dart';
import 'package:animestream/core/commons/enums/hiveEnums.dart';
import 'package:hive/hive.dart';

class ProvidersPreferences {
  final _boxKey = HiveBox.animeProviders.boxName;

  Future<ProviderDetails?> getProvider(String identifier) async {
    final box = await Hive.openBox(_boxKey);
    final provider = box.get(identifier) as Map?;
    return provider == null ? null : ProviderDetails.fromMap(provider.cast<String, dynamic>());
  }

  Future<List<ProviderDetails>> listAllProviders() async {
    final box = await Hive.openBox(_boxKey);
    final List<dynamic> providers = box.values.toList();
    final List<Map<String, dynamic>> mappedList = providers.map((it) => Map.from(it as Map).cast<String, dynamic>()).toList();
    return mappedList.map((e) => ProviderDetails.fromMap(e)).toList();
  }

  Future<void> saveProvider(ProviderDetails provider) async {
    final box = await Hive.openBox(_boxKey);
    await box.put(provider.identifier, provider.toMap());
  }

  Future<void> removeProvider(String identifier) async {
    final box = await Hive.openBox(_boxKey);
    await box.delete(identifier);
  }
}
