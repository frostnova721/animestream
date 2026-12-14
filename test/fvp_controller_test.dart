import 'package:animestream/ui/models/playerControllers/fvp.dart';
import 'package:animestream/ui/models/playerControllers/videoController.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player/video_player.dart';

void main() {
  testWidgets('a mounted player follows controller replacements without rebuilding Watch', (tester) async {
    final wrapper = FvpWrapper();
    await tester.pumpWidget(Player(wrapper));
    for (final id in [1, 2]) {
      final previous = wrapper.controller;
      final next = VideoPlayerController.networkUrl(Uri.parse('https://example.invalid/$id.m3u8'));
      wrapper.controller = next;
      await tester.pump();
      expect(tester.widget<VideoPlayer>(find.byType(VideoPlayer)).controller, same(next));
      await previous.dispose();
    }
    await tester.pumpWidget(const SizedBox());
    wrapper.dispose();
  });
}
