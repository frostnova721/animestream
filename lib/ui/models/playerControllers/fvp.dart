import 'dart:io';

import 'package:animestream/core/app/logging.dart';
import 'package:animestream/core/app/values.dart';
import 'package:animestream/core/commons/hlsParser/audioStream.dart';
import 'package:animestream/core/commons/hlsParser/qualityStream.dart';
import 'package:animestream/ui/models/playerControllers/videoController.dart';
import 'package:fvp/fvp.dart';
import 'package:video_player/video_player.dart';
import 'package:flutter/material.dart';

class FvpWrapper implements VideoController {
  // Watch caches its Player widget, but each source gets a new controller.
  final _source = ValueNotifier<VideoPlayerController>(VideoPlayerController.networkUrl(Uri.parse("")));
  VideoPlayerController get controller => _source.value;
  set controller(VideoPlayerController value) => _source.value = value;

  bool controllerInitialized = false;
  bool _starting = false;

  final List<VoidCallback> listeners = [];

  @override
  String? get activeMediaUrl => controller.dataSource;

  @override
  int? get buffered => controller.value.buffered.lastOrNull?.end.inMilliseconds;

  @override
  void dispose() async {
    final current = controller;
    _source.dispose();
    await current.dispose();
  }

  @override
  int? get duration => controller.value.duration.inMilliseconds;

  @override
  Widget getWidget() {
    return AspectRatio(
      aspectRatio: 16 / 9,
      child: ValueListenableBuilder<VideoPlayerController>(
        valueListenable: _source,
        builder: (_, current, _) => VideoPlayer(current, key: ObjectKey(current)),
      ),
    );
  }

  @override
  Future<void> initiateVideo(String url, {Map<String, String>? headers = null, bool offline = false}) async {
    final vol = controllerInitialized ? controller.value.volume : 0.8;

    await controller.dispose();
    controllerInitialized = false;

    controller = offline
        ? VideoPlayerController.file(File(url))
        : VideoPlayerController.networkUrl(
            Uri.parse(url),
            httpHeaders: {
              'User-Agent': AppValues.defaultClientUserAgent,
              ...(headers ?? const {})
              },
          );

    controllerInitialized = true;

    await controller.initialize();
    _starting = true;
    if (!offline) controller.setBufferRange(min: 350, max: 4000);
    try {
      // disable the native default subtitles rendering
      controller.setSubtitleTracks([]);
    } catch (_) {}

    for (int i = 0; i < listeners.length; i++) {
      controller.addListener(listeners[i]);
    }
    await controller.setVolume(vol);
    // PlayerProvider applies the resume position and tracks before calling play.
  }

  @override
  bool? get isBuffering => controller.value.isBuffering;

  @override
  bool? get isInitialized => controller.value.isInitialized;

  @override
  bool? get isPlaying => controller.value.isPlaying;

  @override
  Future<void> pause() {
    return controller.pause();
  }

  @override
  Future<void> play() {
    final current = controller;
    if (_starting) {
      _starting = false;
      final timer = Stopwatch()..start();
      final start = current.value.position;
      void onProgress() {
        final value = current.value;
        if (!value.hasError && (value.position <= start || value.isBuffering)) return;
        current.removeListener(onProgress);
        Logs.player.log('[Startup] ${value.hasError ? "Error" : "Position advanced"} '
            '${timer.elapsedMilliseconds}ms after play, position=${value.position.inMilliseconds}ms');
      }
      current.addListener(onProgress);
    }
    return current.play();
  }

  @override
  int? get position => controller.value.position.inMilliseconds;

  @override
  void addListener(VoidCallback cb) {
    controller.addListener(cb);
    listeners.add(cb);
  }

  @override
  void removeListener(VoidCallback cb) {
    controller.removeListener(cb);
    listeners.remove(cb);
  }

  @override
  Future<void> seekTo(Duration duration) {
    return controller.seekTo(duration);
  }

  @override
  Future<List<AudioStream>> getAudioTracks() async {
    try {
      final mediaInfo = controller.getMediaInfo();
      final audioTracks = mediaInfo?.audio;
      if (audioTracks == null || audioTracks.isEmpty) return [];
      // MDK selects tracks by position within each media type.
      return audioTracks.indexed.map((entry) {
        final (slot, info) = entry;
        final lang = info.metadata['language'] ?? info.metadata['LANGUAGE'] ?? 'und';
        final title = info.metadata['title'] ??
            info.metadata['TITLE'] ??
            info.metadata['comment'] ??
            info.metadata['COMMENT'] ??
            "Track ${info.index}";
        return AudioStream(
          groupId: slot.toString(),
          name: title,
          url: "${controller.dataSource}#track_${info.index}",
          language: lang,
          channels: info.codec.channels.toString(),
        );
      }).toList();
    } catch (e) {
      return [];
    }
  }

  @override
  Future<void> setAudioTrack(AudioStream aud) async {
    final idx = int.tryParse(aud.groupId);
    final count = controller.getMediaInfo()?.audio?.length ?? 0;
    if (count == 1) return;
    if (idx != null && idx >= 0 && idx < count) {
      controller.setAudioTracks([idx]);
      Logs.player.log('[FVP] Requested audio slot=$idx language=${aud.language}');
    } else {
      Logs.player
          .log("Failed to set audio track in FvpWrapper: No index found for track '${aud.name}' (${aud.language})");
    }
  }

  @override
  void setFit(BoxFit fit) {
    throw UnimplementedError("I couldnt find the method :)");
  }

  @override
  Future<void> setPip(bool value) {
    throw Exception("PiP isnt supported natively on desktop.");
  }

  @override
  Future<void> setQuality(QualityStream qs) async {
    final resolutionSplit = qs.resolution.split('x');
    final qualityHeight = resolutionSplit.length > 1 ? int.tryParse(resolutionSplit[1]) : null;

    if (qualityHeight == null) {
      Logs.player.log("Failed to set quality in FvpWrapper: Invalid resolution '${qs.resolution}'");
      return;
    }

    final media = controller.getMediaInfo();
    final videos = media?.video;
    final slot = videos?.indexWhere((t) => t.codec.height == qualityHeight) ?? -1;
    // Compare program membership with stream indices without logging signed URLs or headers.
    Logs.player.log([
      '[FVP] Requested ${qs.resolution} bandwidth=${qs.bandwidth} audioGroup=${qs.audioGroup}',
      'Programs=${media?.programs?.length ?? 0} video=${media?.video?.length ?? 0} audio=${media?.audio?.length ?? 0}',
      for (final (slot, program) in media?.programs?.indexed ?? const <Never>[])
        'Program[$slot] id=${program.id} streams=${program.stream} bitrate=${program.metadata["variant_bitrate"]}',
      for (final (slot, video) in media?.video?.indexed ?? const <Never>[])
        'Video[$slot] index=${video.index} ${video.codec.width}x${video.codec.height} bitrate=${video.codec.bitRate}',
      for (final (slot, audio) in media?.audio?.indexed ?? const <Never>[])
        'Audio[$slot] index=${audio.index} language=${audio.metadata["language"] ?? audio.metadata["LANGUAGE"]}',
      'Previous requests video=${controller.getActiveVideoTracks()} audio=${controller.getActiveAudioTracks()}',
    ].join('\n'));

    if (slot < 0) {
      Logs.player
          .log("Failed to set quality in FvpWrapper: No video track found for resolution '${qs.resolution}'");
      return;
    }

    if (videos?.length == 1) return;
    controller.setVideoTracks([slot]);
    Logs.player.log('[FVP] Requested video slot=$slot');
  }

  @override
  Future<void> setSpeed(double speed) {
    return controller.setPlaybackSpeed(speed);
  }

  @override
  Future<void> setVolume(double volume) {
    return controller.setVolume(volume);
  }

  @override
  double? get volume => controller.value.volume;
}
