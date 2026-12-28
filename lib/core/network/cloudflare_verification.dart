import 'http_response.dart';

class VerificationRequired implements Exception {
  @override
  String toString() => 'Cloudflare verification is still required. Continue in the browser or choose another source.';
}

class CloudflareVerification {
  CloudflareVerification(this.prompt);

  final Future<bool> Function(Uri page) prompt;
  Future<bool>? _pending;

  static bool isChallenge(HttpResponse response) {
    if (response.headers['cf-mitigated']?.toLowerCase() == 'challenge') return true;
    // Cached responses can lose the original headers and status.
    final body = response.body.trimLeft();
    return body.startsWith('<') &&
        (body.contains('window._cf_chl_opt') ||
            (body.contains('/cdn-cgi/challenge-platform/') && body.contains('Just a moment...')));
  }

  // One instance per provider. Concurrent requests share the user's decision.
  Future<HttpResponse> request(Uri page, Future<HttpResponse> Function(bool retry) send) async {
    final response = await send(false);
    if (!isChallenge(response)) return response;

    final decision = _pending ??= prompt(page).whenComplete(() => _pending = null);
    if (await decision) {
      final retry = await send(true);
      if (!isChallenge(retry)) return retry;
    }
    throw VerificationRequired();
  }
}
