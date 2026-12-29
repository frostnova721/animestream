import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:animestream/core/downloader/downloaderHelper.dart';
import 'package:animestream/core/downloader/models.dart';
import 'package:flutter/foundation.dart';

abstract class BaseDownloader {
  final DownloadTaskIsolate task;

  BaseDownloader(this.task);

  Future<void> download();

  Future<void> onCancel();

  /// If the item is in this class, it's default state is definitely downloading
  DownloadStatus _status = DownloadStatus.downloading;

  /// The current download state
  @nonVirtual
  DownloadStatus get status => _status;

  // @nonVirtual
  // set status(DownloadStatus newStatus) {
  //   this._status = newStatus;
  // }

  // The download helper instance ofcourse
  DownloaderHelper helper = DownloaderHelper();

  Completer? _completer;

  @nonVirtual
  Completer? get completer => _completer;

  @nonVirtual
  set completer(Completer? c) {
    _completer = c;
  }

  // Timer to kill the Isolate after pausing for n duration
  Timer? _timer;

  @nonVirtual
  Timer? get timer => _timer;

  @nonVirtual
  set timer(Timer? t) {
    _timer = t;
  }

  final _cancelSignal = Completer<void>();

  @nonVirtual
  Future<void> get cancelSignal => _cancelSignal.future;

  Timer? _statsTimer;
  final _clock = Stopwatch();
  final _samples = <({int bytes, int micros})>[];
  int _received = 0;
  int _previousBytes = 0;
  int? _total;
  int? _progress = 0;
  String? _path;

  void startProgress(String path, {int received = 0, int? total, int? progress = 0}) {
    _path = path;
    _received = received;
    _total = total;
    _progress = progress;
    _startTimer();
  }

  void recordBytes(int count) => _received += count;

  int get receivedBytes => _received;

  void updateProgress(int progress) => _progress = progress.clamp(0, 100);

  DownloadStats _snapshot([double speed = 0]) {
    final total = _total;
    final percent = total == null || status == DownloadStatus.completed
        ? _progress
        : (_received * 100 ~/ total).clamp(0, 100);
    return DownloadStats(progress: percent, receivedBytes: _received, totalBytes: total, bytesPerSecond: speed);
  }

  void _stopTimer() {
    _statsTimer?.cancel();
    _statsTimer = null;
    _clock.stop();
    _samples.clear();
  }

  void _startTimer() {
    if (_path == null || _statsTimer != null || status != DownloadStatus.downloading) return;
    _previousBytes = _received;
    _clock
      ..reset()
      ..start();
    _statsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final elapsed = _clock.elapsedMicroseconds;
      _clock.reset();
      final bytes = _received - _previousBytes;
      _previousBytes = _received;
      // Smooth active transfers, but show a stall on the first idle tick.
      if (bytes == 0) {
        _samples.clear();
      } else {
        _samples.add((bytes: bytes, micros: elapsed));
        if (_samples.length > 3) _samples.removeAt(0);
      }
      var sum = 0;
      var micros = 0;
      for (final sample in _samples) {
        sum += sample.bytes;
        micros += sample.micros;
      }
      final speed = micros > 0 ? sum * Duration.microsecondsPerSecond / micros : 0.0;
      task.sendPort?.send(DownloadMessage(
        status: 'progress', id: task.id, stats: _snapshot(speed), extras: [task.fileName, _path!],
      ));
    });
  }

  @nonVirtual
  void setPausedStatus(int resumeFrom, String filepath) {
    _stopTimer();
    _status = DownloadStatus.paused;
    task.sendPort?.send(
      DownloadMessage(
        status: 'paused',
        stats: _snapshot(),
        id: task.id,
        extras: [resumeFrom, filepath], // Just pass which segment index it should resume from!
      ),
    );
  }

  @nonVirtual
  void setCancelledStatus() {
    _stopTimer();
    _status = DownloadStatus.cancelled;
    task.sendPort?.send(DownloadMessage(status: 'cancel', id: task.id, stats: _snapshot()));
  }

  @nonVirtual
  void setCompletedStatus(String finalPath, {bool silent = false}) {
    _stopTimer();
    _progress = 100;
    _status = DownloadStatus.completed;
    task.sendPort?.send(
      DownloadMessage(
        status: 'complete',
        stats: _snapshot(),
        id: task.id,
        extras: [task.fileName, finalPath],
        message: "Download complete.",
        silent: false,
      ),
    );
  }

  @nonVirtual
  void setFailedStatus(String message) {
    _stopTimer();
    _status = DownloadStatus.failed;
    task.sendPort?.send(DownloadMessage(status: 'fail', id: task.id, message: message, stats: _snapshot()));
  }

  /// Sends a line to the main isolate's downloader log (isolates can't write the log files themselves).
  @nonVirtual
  void log(String message) {
    // print("[DOWNLOADER]<${task.id}> $message");
    task.sendPort?.send(DownloadMessage(status: 'log', id: task.id, message: message));
  }

  /// Set up the isolate ports for communicating with main thread.
  /// This method also sets up the listeners for commands from the [Downloader]
  /// and performs necessary changes to downloading states
  @nonVirtual
  Future<void> setUpPorts(DownloadTaskIsolate task) async {
    final rp = ReceivePort();
    task.sendPort?.send(DownloadMessage(status: 'port', id: task.id, extras: [rp.sendPort]));
    task.sendPort?.send(DownloadMessage(status: 'downloading', id: task.id)); // set as downloading!

    rp.listen((msg) async {
      if (msg is String) {
        switch (msg) {
          case 'cancel':
            {
              _stopTimer();
              onCancel();
              if (!_cancelSignal.isCompleted) _cancelSignal.complete();
              if (_status == DownloadStatus.paused) {
                final file = File(await helper.makeDirectory(fileName: task.fileName, downloadPath: task.downloadPath));
                if (await file.exists()) await file.delete();
                print("[ISOLATE] Download Cancelled, Exiting Isolate");
                Isolate.exit(task.sendPort, DownloadMessage(status: "cancel", id: task.id));
              }
              _status = DownloadStatus.cancelled;
              break;
            }
          case 'pause':
            {
              _status = DownloadStatus.paused;
              break;
            }
          case 'resume':
            {
              _status = DownloadStatus.downloading;
              _startTimer();
              task.sendPort?.send(DownloadMessage(status: 'downloading', id: task.id));
              if (_completer != null && !_completer!.isCompleted) {
                _completer!.complete();
              }
            }
          default:
            {
              print("Recieved undefined command $msg for isolate ${task.id}. Ignoring...");
              return;
            }
        }
        // leave print msg here to avoid code duplication, cus now, this listener only
        // deals with altering the download states!
        print("Set download status of ${task.id} to ${_status.name}.");
      }
    });
  }
}
