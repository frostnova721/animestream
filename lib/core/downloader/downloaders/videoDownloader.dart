import 'dart:async';
import 'dart:io';

import 'package:animestream/core/downloader/downloaders/baseDownloader.dart';
import 'package:animestream/core/downloader/models.dart';
import 'package:http/http.dart';

class VideoDownloader extends BaseDownloader {
  VideoDownloader(DownloadTaskIsolate task) : super(task);

  late IOSink sink;

  @override
  Future<void> download() async {
    await setUpPorts(task);

    // Guess/Extract extension from link, otherwise give null and download as an mp4
    String? extensionGuess = helper.extractExtension(task.url);
    extensionGuess = ['mp4', 'mkv', 'avi', 'webm', 'flv'].contains(extensionGuess) ? extensionGuess : null;

    final filepath = await helper.makeDirectory(
      fileName: task.fileName,
      fileExtension: extensionGuess,
      downloadPath: task.downloadPath,
    );

    //we considering the file as mp4
    final req = Request("GET", Uri.parse(task.url));
    // add the headers
    req.headers.addAll(task.customHeaders);
    if (task.resumeFrom != 0) {
      final doesServerSupportRangeHeader = await helper.checkRangeSupport(Uri.parse(task.url));
      if (doesServerSupportRangeHeader) {
        req.headers.addAll({'Range': 'bytes=${task.resumeFrom}-'});
      } else {
        print("Server doesnt support ranges. Retrying download...");
        // start the download again
        task.sendPort?.send(DownloadMessage(status: 'retry', id: task.id));
        return;
      }
    }

    final file = File(filepath);

    sink = file.openWrite(mode: task.resumeFrom == 0 ? FileMode.write : FileMode.append);

    // just to catch any OS errors like file access
    try {
      final res = await req.send();
      if (!(res.statusCode >= 200 && res.statusCode < 300)) {
        throw Exception("Received response with status code ${res.statusCode}");
      }
      if (task.resumeFrom > 0 && res.statusCode != HttpStatus.partialContent) {
        await res.stream.listen(null).cancel();
        await sink.close();
        task.sendPort?.send(DownloadMessage(status: 'retry', id: task.id));
        return;
      }
      // Content-Length on a range response only covers the remaining bytes.
      final length = res.contentLength;
      final totalSize = length == null || length <= 0 ? null : task.resumeFrom + length;
      startProgress(filepath, received: task.resumeFrom, total: totalSize, progress: null);

      StreamSubscription<List<int>>? subscription;

      final completer = Completer<void>();

      subscription = res.stream.listen(
          (chunk) async {
            // First, check if download is cancelled. if yes, flush the stuff
            if (status == DownloadStatus.cancelled) {
              await subscription?.cancel();
              await sink.close();
              file.deleteSync();

              completer.complete();

              setCancelledStatus();
              return;
            }
            // Write the data since its already fetched!
            sink.add(chunk);
            recordBytes(chunk.length);

            // on pause command
            if (status == DownloadStatus.paused) {
              subscription?.pause();

              setPausedStatus(receivedBytes, filepath);

              super.completer = Completer();
              try {
                timer = Timer(Duration(minutes: 1), () => super.completer?.completeError(Exception("Timeout!")));
                await super.completer!.future;
                subscription?.resume();
                super.completer = null;
                timer?.cancel();
                timer = null;
              } catch (err) {
                print("Isolate Timeout! Error: ${err.toString()}");
                print("Self destructing isolate...");
                super.completer = null;
                timer?.cancel();
                timer = null;
                subscription?.cancel();
                task.sendPort?.send(DownloadMessage(status: 'isolate_timeout', id: task.id));
              }
            }
          },
          onDone: () async {
            await sink.close();
            print("[DOWNLOADER] succesfully written the file to disk");
            completer.complete();
            return setCompletedStatus(filepath, silent: false);
          },
          onError: (err) async {
            print(err);
            print("From media url: ${task.url}");
            completer.completeError(err);
            await sink.close();
            await file.delete();
            return setFailedStatus(err.toString());
          });

      return await completer.future;
    } catch (err) {
      // same stuff as on error
      print(err);
      print("From media url: ${task.url}");
      await sink.close();
      await file.delete();
      setFailedStatus(err.toString());
    }
  }

  @override
  Future<void> onCancel() async {
    await sink.close();
    return;
  }
}
