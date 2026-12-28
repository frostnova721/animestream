import 'package:desktop_webview_window/desktop_webview_window.dart';

Future<bool> openDesktopWindow(Uri page) async {
  if (!await WebviewWindow.isWebviewAvailable()) return false;
  final window = await WebviewWindow.create();
  try {
    await window.launch(page.toString());
    return true;
  } catch (_) {
    await window.close();
    rethrow;
  }
}
