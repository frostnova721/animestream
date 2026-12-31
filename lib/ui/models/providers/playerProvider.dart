import 'dart:io';

import 'package:animestream/core/anime/providers/models.dart';
import 'package:animestream/core/app/logging.dart';
import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/core/commons/hlsParser/qualityStream.dart';
import 'package:animestream/ui/models/providers/playerDataProvider.dart';
import 'package:animestream/ui/models/providers/appProvider.dart';
import 'package:animestream/ui/models/widgets/appWrapper.dart';
import 'package:flutter/material.dart';
import 'package:collection/collection.dart';

import 'package:animestream/core/commons/enums.dart';
import 'package:animestream/ui/models/playerControllers/videoController.dart';
import 'package:animestream/ui/models/playerControllers/fvp.dart';
import 'package:animestream/ui/models/playerControllers/betterPlayer.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:window_manager/window_manager.dart';

/// Handle the core player stuff
class PlayerProvider extends ChangeNotifier {
  final VideoController _controller;

  final bool _isOffline;

  PlayerProviderState _state;

  PlayerProvider(this._controller, this._isOffline)
    : _state = PlayerProviderState(
        playerState: PlayerState.paused,
        showSubs: false,
        speed: 1,
        volume: 1,
        controlsVisible: true,
        wakelockEnabled: false,
        currentViewMode: ViewMode.fit,
        pip: false,
        speedingUp: false,
      ) {
    if (Platform.isAndroid) _initPip();
  }

  bool _disposed = false;

  final _channel = MethodChannel('animestream.app/utils');

  @override
  void dispose() {
    _disposed = true;

    if (Platform.isAndroid) {
      _channel.setMethodCallHandler(null);
      setAutoPip(false);
    }
    super.dispose();
  }

  @override
  void notifyListeners() {
    if (!_disposed) {
      super.notifyListeners();
    }
  }

  VideoController get controller => _controller;

  PlayerProviderState get state => _state;

  bool get isOffline => _isOffline;

  /// Available playback speeds. This list is sorted!
  List<double> get playbackSpeeds => [
    0.25,
    0.5,
    0.75,
    1,
    1.25,
    1.5,
    1.75,
    2,
    if ((currentUserSettings?.enableSuperSpeeds ?? false) &&
        !Platform.isWindows) ...[
      4,
      5,
      8,
      10,
    ],
  ];

  int _request = 0;
  String? _openError;
  String? get openError => _openError;

  /// Play a media
  Future<void> playVideo({
    required VideoStream stream,
    required PlayerDataProvider dataProvider,
    bool offline = false,
    bool preserveProgress = false,
    int? episodeIndex,
    double? startFromPercent,
  }) async {
    final request = ++_request;
    _openError = null;
    notifyListeners();
    try {
      await _startPlayback(
        request: request,
        stream: stream,
        dataProvider: dataProvider,
        offline: offline,
        preserveProgress: preserveProgress,
        episodeIndex: episodeIndex,
        startFromPercent: startFromPercent,
      );
    } catch (error) {
      if (_disposed || request != _request) return;
      Logs.player.log('Playback failed (${error.runtimeType})');
      Logs.player.log(error.toString());
      _openError = offline
          ? 'Unable to open this file.'
          : 'Unable to play this video. Try another source.';
      notifyListeners();
    }
  }

  Future<void> _startPlayback({
    required int request,
    required VideoStream stream,
    required PlayerDataProvider dataProvider,
    required bool offline,
    required bool preserveProgress,
    int? episodeIndex,
    double? startFromPercent,
  }) async {
    bool stale() => _disposed || request != _request;
    int? seekTime;
    if (preserveProgress) {
      seekTime = _controller.position ?? 0;
      await _controller.pause();
      if (stale()) return;
    }

    final targetEpIndex = episodeIndex ?? dataProvider.state.currentEpIndex;

    dataProvider.update(
      dataProvider.state.copyWith(
        currentEpIndex: targetEpIndex,
        currentStream: stream,
        qualities: const [],
        audioTracks: const [],
        currentQuality: QualityStream.paceholder(),
        preloadStarted: false,
        preloadedSources: [],
        sliderValue: seekTime != null ? seekTime : 0,
      ),
    );

    final startup = Stopwatch()..start();
    Future<void> preparePlayer() async {
      await _controller.initiateVideo(
        stream.url,
        headers: stream.customHeaders,
        offline: offline,
      );
      Logs.player.log(
        '[Startup] Player initialized at ${startup.elapsedMilliseconds}ms',
      );
    }

    if (offline) {
      dataProvider.update(
        dataProvider.state.copyWith(
          qualities: [
            QualityStream(
              url: stream.url,
              resolution: "default",
              quality: stream.quality,
            ),
          ],
        ),
      );
      await preparePlayer();
    } else if (_controller is BetterPlayerWrapper) {
      await preparePlayer();
      if (stale()) return;
      final qualities = await _controller.getQualities(
        stream.url,
        stream.quality,
      );
      if (stale()) return;
      dataProvider.update(dataProvider.state.copyWith(qualities: qualities));
    } else if (_controller is FvpWrapper) {
      // FVP can prepare the master URL while we parse the quality menu.
      await Future.wait([
        preparePlayer(),
        dataProvider.extractCurrentStreamQualities().then((_) {
          Logs.player.log(
            '[Startup] Qualities ready at ${startup.elapsedMilliseconds}ms',
          );
        }),
      ]);
    } else {
      await dataProvider.extractCurrentStreamQualities();
      await preparePlayer();
    }

    if (stale()) return;
    final q = dataProvider.getPreferredQualityStreamFromQualities();
    await _controller.setQuality(q);
    if (stale()) return;
    dataProvider.updateCurrentQuality(q);

    final totalMs = _controller.duration ?? 0;
    if (startFromPercent != null && totalMs > 0) {
      seekTime = (startFromPercent.clamp(0, 100) / 100 * totalMs).toInt();
    }

    // get aniskip timestamps
    if (!offline)
      dataProvider.getSkipTimesForCurrentEpisode(
        videoDuration: (controller.duration ?? 0).toDouble(),
      );

    final audioTracks = await _controller.getAudioTracks();
    if (stale()) return;
    dataProvider.updateAudioTracks(audioTracks);
    if (audioTracks.isNotEmpty) {
      // apply dub if possible
      final dubTrack = stream.dub || dataProvider.preferDubs
          ? audioTracks.firstWhereOrNull((t) => t.isEnglish)
          : null;
      final prevAudioTrack = dataProvider.state.currentAudioTrack;
      final preferred = audioTracks.firstWhereOrNull(
        (it) => it.language == prevAudioTrack.language,
      );
      final selected = dubTrack ?? preferred ?? audioTracks.first;
      if (audioTracks.length > 1 || Platform.isAndroid)
        await _controller.setAudioTrack(selected);
      if (stale()) return;
      dataProvider.updateCurrentAudioTrack(selected);
    }
    if (seekTime != null && seekTime > 0)
      await _controller.seekTo(Duration(milliseconds: seekTime));
    if (stale()) return;

    if (!(_controller.isPlaying ?? false)) {
      await _controller.play();
    }

    // Auto show subs if available
    toggleSubs(action: stream.subtitle != null);
    handleWakelock();
  }

  /// Fast forward / Seek n seconds
  Future<void> fastForward(int seekDuration) async {
    final currentPosition = (_controller.position ?? 0) ~/ 1000;
    final duration = (_controller.duration ?? 0) ~/ 1000;

    if (currentPosition + seekDuration <= 0) {
      await _controller.seekTo(Duration.zero);
    } else if (currentPosition + seekDuration >= duration) {
      await _controller.seekTo(
        Duration(milliseconds: _controller.duration! - 500),
      );
    } else {
      await _controller.seekTo(
        Duration(seconds: currentPosition + seekDuration),
      );
    }
  }

  /// It just manages the state of wakelock according to video play status
  void handleWakelock() async {
    if ((_controller.isPlaying ?? false) && !_state.wakelockEnabled) {
      await WakelockPlus.enable();
      _state = _state.copyWith(wakelockEnabled: true);
      debugPrint("wakelock enabled");
    } else if (!(_controller.isPlaying ?? false) && _state.wakelockEnabled) {
      await WakelockPlus.disable();
      _state = _state.copyWith(wakelockEnabled: false);
      debugPrint("wakelock disabled");
    }
  }

  /// tweak the video volume
  void updateVolume(double vol) {
    _state = _state.copyWith(volume: vol);
    _controller.setVolume(vol);
    notifyListeners();
  }

  void updatePlayState(PlayerState playState) {
    if (_state.playerState == playState) return;
    _state = _state.copyWith(playerState: playState);
    handleWakelock();
    if (Platform.isAndroid) _syncPipPlayState();
    notifyListeners();
  }

  /// Toggle visibility of controls
  void toggleControlsVisibility({bool? action = null}) {
    final next = action ?? !_state.controlsVisible;
    if (_state.controlsVisible == next) return;
    _state = _state.copyWith(controlsVisible: next);
    notifyListeners();
  }

  /// Toggle subtitle visibility
  void toggleSubs({bool? action = null}) {
    final next = action ?? !_state.showSubs;
    if (_state.showSubs == next) return;
    _state = _state.copyWith(showSubs: next);
    notifyListeners();
  }

  /// Index for keeping track of view mode
  int viewModeIndex = 0;

  /// Cycle between view modes
  void cycleViewMode() {
    viewModeIndex = (viewModeIndex + 1) % viewModes.length;
    _state = _state.copyWith(currentViewMode: (viewModes[viewModeIndex]));
    _controller.setFit(_state.currentViewMode.value);
    notifyListeners();
  }

  /// Set pip mode
  Future<void> setPip(bool val) async {
    // to kill any accedental speedups
    stopSpeedUp();
    if (!Platform.isAndroid && !Platform.isWindows && !Platform.isLinux) {
      Logs.player.log("PiP not supported on this platform.");
    }
    ;

    Logs.player.log("set pip: $val");
    _state = _state.copyWith(pip: val);

    if (Platform.isWindows) {
      val ? _enablePip() : _disablePip();
    } else if (Platform.isAndroid) {
      _channel.invokeMethod("enterPip");
    } else {
      await controller.setPip(true); // doesnt really matter for android since disabling is done by the system
    }
    notifyListeners();
  }

  void setAutoPip(bool val) {
    if (!Platform.isAndroid) return;
    _channel.invokeMethod("setAutoPip", {
      "enabled": val && (currentUserSettings?.enablePipOnMinimize ?? false),
    });
  }

  void _initPip() {
    setAutoPip(true);
    _channel.setMethodCallHandler((call) async {
      if (_disposed) return;

      final skip = currentUserSettings?.skipDuration ?? 10;
      switch (call.method) {
        case "onPipChanged":
          _onPipChanged(call.arguments == true);
        case "pipAction":
          switch (call.arguments) {
            case "playPause":
              (_controller.isPlaying ?? false)
                  ? controller.pause()
                  : controller.play();
            case "forward":
              fastForward(skip);
            case "rewind":
              fastForward(-skip);
          }
      }
    });
  }

  void _onPipChanged(bool val) {
    updatePipState(val);
    if (val) {
      toggleControlsVisibility(action: false);
      return;
    }

    Future.delayed(Duration(milliseconds: 250), () {
      if (_disposed) return;
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      handleWakelock();
    });
  }

  bool _wasPlaying = true;

  /// Synchronize the play state of the PiP window
  void _syncPipPlayState() {
    final playing = controller.isPlaying ?? false;
    if (playing == _wasPlaying) return;
    _wasPlaying = playing;
    _channel.invokeMethod("setPipPlaying", {"playing": playing});
  }

  /// Sync pip state when the system enters/exits PiP on its own (android auto PiP / closing the window)
  void updatePipState(bool val) {
    if (_state.pip == val) return;
    _state = _state.copyWith(pip: val);
    notifyListeners();
  }

  /// Set playback speed
  void setSpeed(double val) {
    _state = _state.copyWith(speed: val);
    _controller.setSpeed(val);
    notifyListeners();
  }

  void resetSpeed() {
    _state = _state.copyWith(speed: 1);
    _controller.setSpeed(1);
    notifyListeners();
  }

  Future<void> setQuality(QualityStream qs) => _controller.setQuality(qs);

  /// Plays an episode from preloaded episode from the data provider
  void playPreloadedEpisode(PlayerDataProvider dataProvider) async {
    //just return if episode ended and next video is being loaded or the episode is the last one
    if (dataProvider.state.currentEpIndex + 1 >=
        dataProvider.epLinks.length /* add autonext */ ) {
      return;
    }
    // calledAutoNext = true;
    if (dataProvider.state.preloadedSources.isNotEmpty) {
      //try to get the preferred source otherwise use the first source from the list
      List<VideoStream> preferredServerLink = dataProvider
          .state
          .preloadedSources
          .where(
            (source) =>
                source.server == dataProvider.state.currentStream.server,
          )
          .toList();

      // print("${preferredServerLink}");

      final sizeRegex = RegExp(r'\[(.*?)\]');

      final src = preferredServerLink.isNotEmpty
          ? (preferredServerLink.firstWhereOrNull(
                  (e) =>
                      e.quality.replaceAll(sizeRegex, "").trim() ==
                      dataProvider.state.currentStream.quality
                          .replaceAll(sizeRegex, "")
                          .trim(),
                ) ??
                preferredServerLink[0]) // pick the most matching one as previous one
          : dataProvider.state.preloadedSources[0];

      final newEpIndex = dataProvider.state.currentEpIndex + 1;

      dataProvider.update(
        dataProvider.state.copyWith(
          streams: dataProvider.state.preloadedSources,
          currentStream: src,
          currentEpIndex: newEpIndex,
          preloadStarted: false,
          preloadedSources: [],
        ),
      );

      await playVideo(
        stream: src,
        dataProvider: dataProvider,
        episodeIndex: newEpIndex,
        preserveProgress: false,
      );
    } else {
      Logs.player.log("No preloaded sources found!");
    }
  }

  // Cache the window size before entering pip
  Size _windowSizeBefore = Size(1280, 720);
  bool _wasMaximized = false;
  Offset _positionBefore = Offset(0, 0);

  void _disablePip() async {
    windowManager.setAlwaysOnTop(false);
    await windowManager.setSize(_windowSizeBefore);
    windowManager.setPosition(_positionBefore);
    windowManager.setResizable(true);
    if (_wasMaximized) {
      await windowManager.maximize();
    }
    Provider.of<AppProvider>(
      AppWrapper.navKey.currentContext!,
      listen: false,
    ).showTitleBar = false;
  }

  void _enablePip() async {
    if (_wasMaximized = await windowManager.isMaximized()) {
      await windowManager.unmaximize();
    }
    await windowManager.setAlwaysOnTop(true);
    _windowSizeBefore = await windowManager.getSize();
    _positionBefore = await windowManager.getPosition();
    windowManager.setSize(Size(500, 300));
    windowManager.setResizable(false);
    windowManager.setAlignment(Alignment.bottomRight);
    Provider.of<AppProvider>(
      AppWrapper.navKey.currentContext!,
      listen: false,
    ).showTitleBar = true;
  }

  double _speedBeforeBoost = 1;

  bool startSpeedUp({required bool locked}) {
    if (_state.speedingUp || locked || !_state.playerState.isPlaying)
      return false;
    _speedBeforeBoost = _state.speed;
    final spedUp = (_state.speed * 2)
        .clamp(2.0, playbackSpeeds.last)
        .toDouble();
    _state = _state.copyWith(speedingUp: true, speed: spedUp);
    _controller.setSpeed(spedUp);
    notifyListeners();
    return true;
  }

  void stepSpeedBoost(bool increase) {
    if (!_state.speedingUp) return;
    final speeds = playbackSpeeds.where((s) => s >= 2).toList();
    final curr = _state.speed;
    final next = increase
        ? speeds.firstWhereOrNull((s) => s > curr) ?? speeds.last
        : speeds.lastWhereOrNull((s) => s < curr) ?? speeds.first;
    if (next == curr) return;
    setSpeed(next);
  }

  void stopSpeedUp() {
    if (!_state.speedingUp) return;
    _state = _state.copyWith(speedingUp: false, speed: _speedBeforeBoost);
    _controller.setSpeed(_speedBeforeBoost);
    notifyListeners();
  }
}

class PlayerProviderState {
  final PlayerState playerState;
  final bool showSubs;
  final double speed;
  final double volume;
  final bool controlsVisible;
  final bool wakelockEnabled;
  final ViewMode currentViewMode;
  final bool pip;
  final bool speedingUp;

  PlayerProviderState({
    required this.playerState,
    required this.showSubs,
    required this.speed,
    required this.volume,
    required this.controlsVisible,
    required this.wakelockEnabled,
    required this.currentViewMode,
    required this.pip,
    required this.speedingUp,
  });

  PlayerProviderState copyWith({
    PlayerState? playerState,
    bool? showSubs,
    double? speed,
    double? volume,
    bool? controlsVisible,
    bool? wakelockEnabled,
    ViewMode? currentViewMode,
    bool? pip,
    bool? speedingUp,
  }) {
    return PlayerProviderState(
      playerState: playerState ?? this.playerState,
      showSubs: showSubs ?? this.showSubs,
      speed: speed ?? this.speed,
      volume: volume ?? this.volume,
      controlsVisible: controlsVisible ?? this.controlsVisible,
      wakelockEnabled: wakelockEnabled ?? this.wakelockEnabled,
      currentViewMode: currentViewMode ?? this.currentViewMode,
      pip: pip ?? this.pip,
      speedingUp: speedingUp ?? this.speedingUp,
    );
  }
}
