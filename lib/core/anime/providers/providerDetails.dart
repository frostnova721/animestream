// ignore_for_file: public_member_api_docs, sort_constructors_first
import 'dart:convert';

import 'provinsSdk.dart';

class ProviderDetails {
  final String name;
  final String identifier;
  final String version;
  final int minApiVersion;
  final String? changelog;

  String? get compatibilityIssue {
    if (minApiVersion < 1) return 'Invalid Provins API requirement.';
    if (minApiVersion > provinsApiVersion) {
      return 'Requires Provins API $minApiVersion. Update AnimeStream to use this version.';
    }
    return null;
  }
  final String? repositoryUrl;
  final String? icon;
  final String? code;
  final bool supportDownloads;

  ProviderDetails({
    required this.name,
    required this.identifier,
    required this.version,
    this.minApiVersion = 1,
    this.changelog,
    this.repositoryUrl,
    this.icon,
    this.code,
    this.supportDownloads = false,
  });

  ProviderDetails copyWith({
    String? name,
    String? identifier,
    String? version,
    int? minApiVersion,
    String? changelog,
    String? repositoryUrl,
    String? icon,
    String? code,
    bool? supportDownloads,
  }) {
    return ProviderDetails(
      name: name ?? this.name,
      identifier: identifier ?? this.identifier,
      version: version ?? this.version,
      minApiVersion: minApiVersion ?? this.minApiVersion,
      changelog: changelog ?? this.changelog,
      repositoryUrl: repositoryUrl ?? this.repositoryUrl,
      icon: icon ?? this.icon,
      code: code ?? this.code,
      supportDownloads: supportDownloads ?? this.supportDownloads,
    );
  }

  Map<String, dynamic> toMap() {
    return <String, dynamic>{
      'name': name,
      'identifier': identifier,
      'version': version,
      'minApiVersion': minApiVersion,
      'changelog': changelog,
      'repositoryUrl': repositoryUrl,
      'icon': icon,
      'code': code,
      'supportDownloads': supportDownloads,
    };
  }

  factory ProviderDetails.fromMap(Map<String, dynamic> map) {
    final minimum = map['minApiVersion'] ?? 1;
    final notes = map['changelog'];
    return ProviderDetails(
      name: map['name'] as String,
      identifier: map['identifier'] as String,
      version: map['version'] as String,
      minApiVersion: minimum is int ? minimum : 0,
      changelog: notes is String ? notes.trim() : null,
      repositoryUrl: map['repositoryUrl'] as String?,
      icon: map['icon'] != null ? map['icon'] as String : null,
      code: map['code'] != null ? map['code'] as String : null,
      supportDownloads: (map['supportDownloads'] ?? false) as bool,
    );
  }

  String toJson() => json.encode(toMap());

  factory ProviderDetails.fromJson(String source) => ProviderDetails.fromMap(json.decode(source) as Map<String, dynamic>);

  @override
  String toString() {
    return 'ProviderDetails(name: $name, identifier: $identifier, version: $version, icon: $icon, code: $code, supportDownloads: $supportDownloads)';
  }

  @override
  int get hashCode {
    return name.hashCode ^
      identifier.hashCode ^
      version.hashCode ^
      minApiVersion.hashCode ^
      changelog.hashCode ^
      repositoryUrl.hashCode ^
      icon.hashCode ^
      code.hashCode ^
      supportDownloads.hashCode;
  }

  @override
  bool operator ==(covariant ProviderDetails other) {
    if (identical(this, other)) return true;
  
    return 
      other.name == name &&
      other.identifier == identifier &&
      other.version == version &&
      other.minApiVersion == minApiVersion &&
      other.changelog == changelog &&
      other.repositoryUrl == repositoryUrl &&
      other.icon == icon &&
      other.code == code &&
      other.supportDownloads == supportDownloads;
  }
}
