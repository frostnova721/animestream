// some of them here are just for names lol
enum DownloadStatus { downloading, queued, paused, completed, cancelled, failed }

class DownloadStats {
  // Null for direct responses without a known length.
  final int? progress;
  final int receivedBytes;
  final int? totalBytes;
  final double bytesPerSecond;

  const DownloadStats({this.progress = 0, this.receivedBytes = 0, this.totalBytes, this.bytesPerSecond = 0});

  int? get secondsRemaining {
    final total = totalBytes;
    if (total == null || total <= receivedBytes || bytesPerSecond <= 0) return null;
    return ((total - receivedBytes) / bytesPerSecond).ceil();
  }
}

class DownloadMessage {
  final DownloadStats? stats;
  final String status;
  final int id;
  final String? message;
  final List<Object> extras; // ik, not a good way to do it! might refactor later, lazy rn
  final bool silent;

  DownloadMessage({
    required this.status,
    required this.id,
    this.message,
    this.stats,
    this.extras = const [],
    this.silent = false,
  });
}
