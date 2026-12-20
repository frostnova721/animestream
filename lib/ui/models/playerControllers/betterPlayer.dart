import 'package:animestream/core/app/logging.dart';
import 'package:animestream/core/commons/hlsParser/audioStream.dart';
import 'package:animestream/core/commons/hlsParser/qualityStream.dart';
import 'package:animestream/ui/models/playerControllers/videoController.dart';
import 'package:animestream/ui/models/widgets/player/playerUtils.dart';
import 'package:better_player/better_player.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

class NativeVideoQuality extends QualityStream {
  final int group;
  final int index;

  NativeVideoQuality(String url, Map<dynamic, dynamic> track)
      : group = track['group'] as int,
        index = track['index'] as int,
        super(
          url: url,
          resolution: "${track['width']}x${track['height']}",
          quality: "${track['height']}p",
          bandwidth: track['bitrate'] as int,
        );
}

class BetterPlayerWrapper implements VideoController {
  late BetterPlayerController controller = BetterPlayerController(_config, loadManifest: null);

  final List<VoidCallback?> listeners = [];

  final key = GlobalKey();

  static final _config = BetterPlayerConfiguration(
    aspectRatio: 16 / 9,
    fit: BoxFit.contain,
    expandToFill: true,
    autoPlay: true,
    errorBuilder: (context, errorMessage) {
      return Center(
          child: Text(
        "Whoops! Ran into some errors playing this video!\nDetails:\n$errorMessage",
        style: TextStyle(fontSize: 20),
      ));
    },
    eventListener: (ev) {
      if (ev.betterPlayerEventType == BetterPlayerEventType.exception) {
        Logs.player.log("[PLAYER] Oooooooh! We've got some issues!!! \n${ev.parameters}");
      }
    },
    autoDispose: true,
    controlsConfiguration: BetterPlayerControlsConfiguration(
      showControls: false,
    ),
  );

  @override
  Future<void> initiateVideo(String url, {Map<String, String>? headers, bool offline = false}) async {
    final ds = offline
        ? BetterPlayerDataSource.file(url)
        : await dataSourceConfig(url, headers: headers);
    await controller.setupDataSource(ds);
  }

  @override
  bool? get isBuffering => controller.isBuffering();

  @override
  bool? get isPlaying => controller.isPlaying();

  @override
  int? get position => controller.videoPlayerController?.value.position.inMilliseconds;

  @override
  int? get duration => controller.videoPlayerController?.value.duration?.inMilliseconds;

  @override
  int? get buffered => controller.videoPlayerController?.value.buffered.lastOrNull?.end.inMilliseconds;

  @override
  double? get volume => controller.videoPlayerController?.value.volume;

  @override
  String? get activeMediaUrl => controller.betterPlayerDataSource?.url;

  @override
  bool? get isInitialized => controller.isVideoInitialized();

  @override
  Future<void> pause() {
    return controller.pause();
  }

  @override
  Future<void> play() async {
    await controller.play();
    // better_player ignores play() while the app isn't resumed (eg: in PiP)
    if (!(controller.isPlaying() ?? false)) {
      await controller.videoPlayerController?.play();
    }
  }

  @override
  Future<void> seekTo(Duration duration) {
    return controller.seekTo(duration);
  }

  @override
  Future<void> setSpeed(double speed) async {
    controller.setSpeed(speed);
  }

  @override
  void dispose() {
    return controller.dispose();
  }

  @override
  Widget getWidget() {
    return BetterPlayer(controller: controller, key: key, controlsBuilder: null, subtitlesBuilder: null);
  }

  @override
  void addListener(VoidCallback cb) {
    listeners.add(cb);
    controller.videoPlayerController?.addListener(cb);
  }

  @override
  void setFit(BoxFit fit) {
    return controller.setOverriddenFit(fit);
  }

  @override
  Future<void> setVolume(double volume) {
    return controller.setVolume(volume);
  }

  @override
  void removeListener(VoidCallback cb) {
    return controller.videoPlayerController?.removeListener(cb);
  }

  @override
  Future<void> setPip(bool value) async {
    if (value)
      controller.enablePictureInPicture(key);
    else
      controller.disablePictureInPicture();
  }

  @override
  Future<List<AudioStream>> getAudioTracks() async {
    try {
      final tracks = await controller.getAudioTracks();
      return tracks.map((t) {
        return AudioStream(
          groupId: (t.id ?? 0).toString(),
          name: t.label ?? t.language ?? "Track ${t.id}",
          url: "${controller.betterPlayerDataSource?.url}#track_${t.id}",
          language: t.language ?? "und",
          channels: "stereo",
        );
      }).toList();
    } catch (e) {
      Logs.player.log("Failed to get audio tracks in BetterPlayerWrapper: $e");
      return [];
    }
  }

  @override
  Future<void> setAudioTrack(AudioStream aud) async {
    final asmsTracks = await controller.getAudioTracks();
    if (asmsTracks.isEmpty) return;

    final track = asmsTracks.firstWhereOrNull(
      (element) =>
          (element.id != null && element.id.toString() == aud.groupId) ||
          (element.label != null && element.label == aud.name && element.language == aud.language),
    ) ?? asmsTracks.firstWhereOrNull(
      (element) => element.language == aud.language,
    ) ?? asmsTracks.firstWhereOrNull(
      (element) => element.id != null && element.id.toString() == aud.groupId,
    ) ?? asmsTracks.first;

    print("Setting audio track to ${track.label} (${track.language}, id=${track.id})");
    return controller.setAudioTrack(track);
  }

  Future<List<QualityStream>> getQualities(String url, String fallback) async {
    final tracks = await controller.getVideoTracks();
    if (tracks.length < 2) {
      final label = tracks.isEmpty ? fallback : "${tracks.first['height']}p";
      return [QualityStream(url: url, resolution: 'default', quality: label)];
    }
    // The quality menu has one entry per height. Prefer the highest bitrate
    // when the source contains several supported encodings at that height.
    final byHeight = <int, NativeVideoQuality>{};
    for (final track in tracks) {
      final height = track['height'] as int;
      final quality = NativeVideoQuality(url, track);
      if (!byHeight.containsKey(height) || quality.bandwidth! > byHeight[height]!.bandwidth!) {
        byHeight[height] = quality;
      }
    }
    return [
      QualityStream(url: url, resolution: 'auto', quality: 'Auto'),
      for (final height in byHeight.keys.sorted((a, b) => b.compareTo(a))) byHeight[height]!,
    ];
  }

  @override
  Future<void> setQuality(QualityStream qs) async {
    if (qs.resolution == 'default') return;
    if (qs is NativeVideoQuality) {
      await controller.selectVideoTrack(group: qs.group, index: qs.index);
    } else if (qs.resolution == 'auto') {
      await controller.selectVideoTrack();
    } else {
      throw StateError('Unknown video track: ${qs.quality}');
    }
  }
}
