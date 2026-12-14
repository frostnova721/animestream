import 'package:animestream/core/app/logging.dart';
import 'package:animestream/core/commons/hlsParser/audioStream.dart';
import 'package:animestream/core/commons/hlsParser/qualityStream.dart';
import 'package:animestream/ui/models/playerControllers/videoController.dart';
import 'package:animestream/ui/models/widgets/player/playerUtils.dart';
import 'package:better_player/better_player.dart';
import 'package:collection/collection.dart';
import 'package:flutter/material.dart';

class BetterPlayerWrapper implements VideoController {
  late BetterPlayerController controller = BetterPlayerController(_config);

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
    return BetterPlayer(controller: controller, key: key);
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

  @override
  Future<void> setQuality(QualityStream qs) async {
    final track = _qsToAsmsTrack(qs);
    if (track == null) {
      return print("[ERROR] No matching track found for '${qs.resolution}', cannot set quality.");
    }

    print("Found matching track: $track");
    return controller.setTrack(track);
  }

  BetterPlayerAsmsTrack? _qsToAsmsTrack(QualityStream qs) {
    try {
      return controller.betterPlayerAsmsTracks.firstWhere((element) {
        final resMatch = element.height == (int.tryParse(qs.resolution.split("x").last) ?? 0);
        // final bwMatch = element.bitrate == (qs.bandwidth ?? 0);
        return resMatch;
      }, orElse: () {
        print("[ERROR] No matching track found for '${qs.resolution}', defaulting to first track.");
        return controller.betterPlayerAsmsTracks.first;
      });
    } catch (err) {
      return null;
    }
    // return BetterPlayerAsmsTrack('', int.tryParse(qs.resolution.split("x").first) ?? 0,
    //     int.tryParse(qs.resolution.split("x").last) ?? 0, qs.bandwidth ?? 0, 0, '', '');
  }
}
