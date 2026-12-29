import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:animestream/core/downloader/downloadManager.dart';
import 'package:animestream/core/downloader/models.dart';
import 'package:animestream/core/anime/providers/models.dart';
import 'package:animestream/core/app/runtimeDatas.dart';
import 'package:animestream/core/commons/extensions.dart';
import 'package:animestream/core/data/downloadHistory.dart';
import 'package:animestream/ui/models/playerControllers/betterPlayer.dart';
import 'package:animestream/ui/models/playerControllers/fvp.dart';
import 'package:animestream/ui/models/providers/playerDataProvider.dart';
import 'package:animestream/ui/models/providers/playerProvider.dart';
import 'package:animestream/ui/models/snackBar.dart';
import 'package:animestream/ui/models/widgets/fileExplorer.dart';
import 'package:animestream/ui/pages/settingPages/logs.dart';
import 'package:animestream/ui/pages/watch.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

class DownloadsPage extends StatefulWidget {
  const DownloadsPage({super.key});

  @override
  State<DownloadsPage> createState() => _DownloadsPageState();
}

class _DownloadsPageState extends State<DownloadsPage> with TickerProviderStateMixin {
  @override
  initState() {
    _tabController = TabController(length: 3, vsync: this);
    super.initState();
  }

  late final TabController _tabController;
  // int dc = 0;

  final DownloadManager _dm = DownloadManager();

  final _boxListenable = DownloadHistory.listenable;

  Future<void> _deleteDownload(String filePath, int? id) async {
    if (id != null) await DownloadHistory.removeItem(id);
    final file = File(filePath);
    if (await file.exists()) {
      await file.delete();
    }
  }

  final _linkTfController = TextEditingController();
  final _headerTfController = TextEditingController();
  final _titleTfController = TextEditingController();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        floatingActionButton: kDebugMode
            ? FloatingActionButton(
                onPressed: () {
                  // final url =
                  //     "https://vault-14.kwikie.ru/stream/14/04/949408bf3775e6800948c22550842b1147995c801349d3de960e76760b81de14/uwu.m3u8";
                  // DownloadManager().addDownloadTask(url, "Down$dc");
                  final id = Random().nextInt(6969);
                  DownloadManager().addDownloadTask("", "mock_${id}", mock: true);
                  setState(() {});
                },
                child: Icon(Icons.download),
              )
            : null,
        appBar: AppBar(
          title: Text(
            "Downloads",
            style: TextStyle(fontFamily: "Rubik", fontWeight: FontWeight.bold, fontSize: 24),
          ),
          leading: IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            icon: Icon(
              Icons.arrow_back_rounded,
              size: 28,
              color: appTheme.textMainColor,
            ),
          ),
          actions: [
            if (kDebugMode)
              IconButton(
                  onPressed: () {
                    showDialog(
                        context: context,
                        builder: (context) {
                          return AlertDialog(
                            title: Text("Download"),
                            actions: [
                              TextButton(
                                onPressed: () {
                                  Navigator.pop(context);
                                },
                                child: Text("Cancel"),
                              ),
                              TextButton(
                                onPressed: () {
                                  DownloadManager().addDownloadTask(_linkTfController.text, _titleTfController.text,
                                      customHeaders: Map.castFrom(jsonDecode(_headerTfController.text)));
                                  Navigator.pop(context);
                                },
                                child: Text("Download"),
                              ),
                            ],
                            content: Container(
                              padding: EdgeInsets.all(16),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  TextField(
                                    controller: _titleTfController,
                                    decoration: InputDecoration(
                                      labelText: "File name",
                                    ),
                                  ),
                                  TextField(
                                    controller: _linkTfController,
                                    decoration: InputDecoration(
                                      labelText: "Link",
                                    ),
                                  ),
                                  TextField(
                                    controller: _headerTfController,
                                    decoration: InputDecoration(
                                      labelText: "Header",
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        });
                  },
                  icon: Icon(Icons.wash_rounded)),
            // if (kDebugMode)
            IconButton(
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(
                  builder: (context) => LogScreen(
                        initialTabBarIndex: 1,
                      ))),
              icon: Icon(
                Icons.book_rounded,
                size: 28,
                color: appTheme.textMainColor,
              ),
              tooltip: "Logs",
            ),
          ],
          surfaceTintColor: Colors.transparent,
          backgroundColor: appTheme.backgroundColor,
        ),
        body: Container(
          // padding: EdgeInsets.only(top: MediaQuery.paddingOf(context).top),
          child: Column(
            children: [
              TabBar(
                controller: _tabController,
                tabAlignment: TabAlignment.center,
                isScrollable: true,
                indicatorColor: appTheme.accentColor,
                overlayColor: WidgetStatePropertyAll(appTheme.accentColor.withValues(alpha: 0.3)),
                labelColor: appTheme.textMainColor,
                unselectedLabelColor: appTheme.textSubColor,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontFamily: "NotoSans",
                ),
                tabs: [_tabBarItem("Active"), _tabBarItem("History"), _tabBarItem("Downloads")],
              ),
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                      left: MediaQuery.paddingOf(context).left, right: MediaQuery.paddingOf(context).right),
                  child: TabBarView(controller: _tabController, children: [
                    _buildActive(),
                    _buildHistory(),
                    _buildDownloads(),
                  ]),
                ),
              ),
            ],
          ),
        ));
  }

  Widget _buildActive() {
    return ValueListenableBuilder(
      valueListenable: DownloadManager.downloadsCount,
      builder: (ctx, val, child) => (val == 0)
          ? Center(
              child: Text("Start a download!!"),
            )
          : ListView.builder(
              itemCount: DownloadManager.downloadsCount.value,
              // itemCount: dc,
              padding: EdgeInsets.only(top: 16),
              itemBuilder: (context, index) {
                // final it = DownloadItem(
                //     id: dc,
                //     url: "",
                //     status: DownloadStatus.downloading,
                //     fileName: "That Time I Got Reincarnated as a Slime EP ${"$dc".padLeft(2, '0')}");
                // return _downloadItem(it);
                return _downloadItem(DownloadManager.downloadingItems[index]);
              },
            ),
    );
  }

  Widget _buildHistory() {
    return ValueListenableBuilder(
        valueListenable: _boxListenable,
        builder: (context, box, child) {
          final values = DownloadHistory.getDownloadHistory(status: DownloadStatus.completed);
          return values.length == 0
              ? Center(
                  child: Text("Just like the search history!"),
                )
              : GridView.builder(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: (MediaQuery.of(context).size.width ~/ 350).clamp(1, 10),
                      mainAxisExtent: 170,
                      childAspectRatio: 3),
                  itemCount: values.length,
                  padding: EdgeInsets.only(top: 16),
                  itemBuilder: (context, index) {
                    return _downloadedItem(values[index]);
                  },
                );
        });
  }

  Widget _buildDownloads() {
    return FileExplorer(
      playVideo: _playVideo,
    );
  }

  Container _tabBarItem(String label) {
    return Container(
      alignment: Alignment.center,
      height: 50,
      child: Text(
        label,
        style: TextStyle(
          fontFamily: "NunitoSans",
          fontWeight: FontWeight.w700,
          fontSize: 17,
        ),
      ),
    );
  }

  Widget _downloadedItem(DownloadHistoryItem item) {
    return Container(
      decoration: BoxDecoration(color: appTheme.backgroundSubColor, borderRadius: BorderRadius.circular(12)),
      padding: EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      margin: EdgeInsets.all(8),
      child: Row(
        children: [
          Expanded(
            flex: 1,
            child: Container(
              child: Icon(
                Icons.play_arrow_rounded,
                size: 35,
              ),
              padding: EdgeInsets.all(16),
              margin: EdgeInsets.only(right: 15),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                color: appTheme.backgroundColor.withAlpha(130),
              ),
            ),
          ),
          Expanded(
              flex: 2,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.fileName,
                    style: _titleStyle(),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 5),
                    child: Text(
                      item.status.name + " • ${_toMegs(item.size)} MB",
                      style: TextStyle(fontFamily: "NotoSans", color: appTheme.textSubColor),
                    ),
                  ),
                  Container(
                    padding: EdgeInsets.only(right: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: IconButton.filled(
                              onPressed: () => _playVideo(item.filePath!),
                              icon: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.open_in_new),
                                  Text(
                                    "Open",
                                    style: TextStyle(
                                        fontFamily: "NotoSans", fontWeight: FontWeight.bold, color: appTheme.onAccent),
                                  )
                                ],
                              ),
                              style: _iconButtonStyle(),
                            ),
                          ),
                        ),
                        Expanded(
                          child: IconButton.filled(
                            onPressed: () => _deleteDialog(item.filePath!, item.id),
                            icon: Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(Icons.delete),
                                Text(
                                  "Delete",
                                  style: TextStyle(
                                      fontFamily: "NotoSans", fontWeight: FontWeight.bold, color: appTheme.onAccent),
                                ),
                              ],
                            ),
                            style: _iconButtonStyle(),
                          ),
                        ),
                      ],
                    ),
                  )
                ],
              )),
        ],
      ),
    );
  }

  void _deleteDialog(String filepath, int? id) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        title: Text("You Sure?"),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
            },
            child: Text("no"),
          ),
          TextButton(
            onPressed: () async {
              await _deleteDownload(filepath, id);
              Navigator.pop(context);
            },
            style: TextButton.styleFrom(
              backgroundColor: appTheme.accentColor,
              foregroundColor: appTheme.onAccent,
            ),
            child: Text("Yes"),
          ),
        ],
        content: Padding(
          padding: const EdgeInsets.all(5),
          child: Text('Are you sure to delete "${filepath.split("/").last}" from your device?'),
        ),
      ),
    );
  }

  void _playVideo(String filepath) {
    if (!File(filepath).existsSync()) {
      floatingSnackBar("File Not Found!");
      return;
    }
    final controller = Platform.isAndroid ? BetterPlayerWrapper() : FvpWrapper();
    final fullFilename = filepath.split(Platform.pathSeparator).last;
    final lastDotIndex = fullFilename.lastIndexOf('.');
    final filename = lastDotIndex != -1 ? fullFilename.substring(0, lastDotIndex) : fullFilename;
    final filenameSplit = filename.split(" EP ");
    String? subsPath;

    final targetSubPrefix = "$filename Subtitles.";

    final dir = File(filepath).parent;

    try {
      for (final f in dir.listSync()) {
        if (f is File) {
          final fName = f.path.split(Platform.pathSeparator).last;

          if (fName.startsWith(targetSubPrefix)) {
            subsPath = f.path;
            break;
          }
        }
      }
    } catch (e) {
      print("Error while scanning for subs: $e");
    }

    Navigator.of(context).push(
      Watch.route(
        builder: (context) => MultiProvider(
          providers: [
            ChangeNotifierProvider(
              create: (context) => PlayerDataProvider(
                initialStreams: [],
                initialStream: VideoStream(
                    quality: "default",
                    url: filepath,
                    server: "local",
                    backup: false,
                    subtitle: subsPath,
                    subtitleFormat: subsPath?.split(".").lastOrNull ?? "vtt"),
                epLinks: [], // doesnt matter
                showTitle: filenameSplit.first,
                showId: 0, // doesnt matter
                selectedSource: "default", //doesnt matter
                startIndex: ((int.tryParse(filenameSplit.last) ?? 0) - 1)
                    .clamp(0, 9999), // does matter! [change with episode number, need to fw download methods]
                altDatabases: [], // doesnt matter
                preferDubs: false, // doesnt matter
                lastWatchDuration: null, // does matter!
              ),
            ),
            ChangeNotifierProvider(
              create: (context) => PlayerProvider(controller, true),
            ),
          ],
          child: Watch(
            controller: controller,
            localSource: true,
          ),
        ),
      ),
    );
  }

  Widget _downloadItem(DownloadItem item) {
    return Container(
      decoration: BoxDecoration(color: appTheme.backgroundSubColor, borderRadius: BorderRadius.circular(12)),
      padding: EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      margin: EdgeInsets.all(8),
      child: ValueListenableBuilder(
        valueListenable: item.statusNotifier,
        builder: (context, status, child) => Row(
          children: [
            Expanded(
              flex: 1,
              child: Container(
                child: ValueListenableBuilder(
                  valueListenable: item.statsNotifier,
                  builder: (context, stats, child) => Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Center(
                          child: ProgressIndicatorTheme(
                            data: ProgressIndicatorThemeData(
                              year2023: false,
                            ),
                            child: CircularProgressIndicator(
                              value: stats.progress == null && status == DownloadStatus.downloading
                                  ? null
                                  : (stats.progress ?? 0) / 100,
                            ),
                          ),
                        ),
                      ),
                      Text(
                        stats.progress == null ? '—' : '${stats.progress}%',
                        style: TextStyle(fontFamily: "NotoSans", fontWeight: FontWeight.bold),
                      )
                    ],
                  ),
                ),
                padding: EdgeInsets.all(16),
                margin: EdgeInsets.only(right: 15),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  color: appTheme.backgroundColor.withAlpha(130),
                ),
              ),
            ),
            Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.fileName,
                      style: _titleStyle(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: ValueListenableBuilder(
                        valueListenable: item.statsNotifier,
                        builder: (context, stats, child) => Text(
                          _transferLabel(status, stats),
                          style: TextStyle(fontFamily: "Rubik", color: appTheme.textSubColor),
                        ),
                      ),
                    ),
                    Container(
                      padding: EdgeInsets.only(right: 6),
                      child: Row(
                        children: [
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: IconButton.filled(
                                onPressed: () {
                                  if (status.isFailed) {
                                    _dm.retryDownload(item.id);
                                  } else if (status.isPaused)
                                    _dm.resumeDownload(item.id);
                                  else
                                    _dm.pauseDownload(item.id);
                                },
                                icon: Icon(status.isFailed ? Icons.refresh_rounded : status.isPaused ? Icons.play_arrow_rounded : Icons.pause),
                                style: _iconButtonStyle(),
                              ),
                            ),
                          ),
                          Expanded(
                            child: IconButton.filled(
                              onPressed: () {
                                _dm.cancelDownload(item.id);
                              },
                              icon: Icon(Icons.close),
                              style: _iconButtonStyle(),
                            ),
                          ),
                        ],
                      ),
                    )
                  ],
                )),
          ],
        ),
      ),
    );
  }

  String _transferLabel(DownloadStatus status, DownloadStats stats) {
    if (status != DownloadStatus.downloading) return status.name;
    final speed = stats.bytesPerSecond;
    final rate = speed < 1024
        ? '${speed.round()} B/s'
        : speed < 1024 * 1024
            ? '${(speed / 1024).toStringAsFixed(1)} KB/s'
            : '${(speed / (1024 * 1024)).toStringAsFixed(2)} MB/s';
    final remaining = stats.secondsRemaining;
    final received = _toMegs(stats.receivedBytes);
    final size = stats.totalBytes == null
        ? '$received MB received'
        : '$received / ${_toMegs(stats.totalBytes!)} MB';
    final eta = remaining == null ? '' : ' • ${_timeLeft(remaining)} left';
    return 'Downloading • $rate\n$size$eta';
  }

  String _timeLeft(int seconds) {
    if (seconds < 60) return '${seconds}s';
    if (seconds < 3600) return '${seconds ~/ 60}m ${seconds % 60}s';
    return '${seconds ~/ 3600}h ${seconds ~/ 60 % 60}m';
  }

  String _toMegs(int sizeInBytes) => (sizeInBytes / (1024 * 1024)).toStringAsFixed(1);

  TextStyle _titleStyle() => TextStyle(fontFamily: "NunitoSans", fontWeight: FontWeight.bold, fontSize: 18);

  ButtonStyle _iconButtonStyle() => IconButton.styleFrom(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
        ),
        backgroundColor: appTheme.accentColor,
        foregroundColor: appTheme.onAccent,
      );
}
