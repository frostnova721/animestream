import 'package:animestream/core/network/http_client.dart' as http;
import 'package:animestream/core/network/http_response.dart';
import 'package:eira_dart/eira_dart.dart';

/// Register before starting each provider runtime. Provider declarations:
///
/// ```eira
/// forge sign Response { statusCode: Num, body: Text, headers: Vault<Text, Text> }
/// ethereal spell get(url: Text, headers: Vault<Text, Text>):: Promise<Response>;
/// ethereal spell post(url: Text, headers: Vault<Text, Text>, body: Text):: Promise<Response>;
/// ```
/// POST also accepts a Vault<Text, Text> body for form fields.
class HttpRegisters {
  static void register(EiraRuntime runtime) {
    runtime.registerSync(
      'provins.network.encodeQuery',
      (args) => Uri.encodeQueryComponent(args.single as String),
    );
    runtime.registerSync(
      'provins.network.resolveUrl',
      (args) =>
          Uri.parse(args.first as String).resolve(args[1] as String).toString(),
    );

    void registerSpell(
      String name,
      Future<Object?> Function(List<Object?>) handler,
    ) {
      runtime.registerDeferred('provins.network.$name', handler);
      runtime.registerDeferred(name, handler);
    }

    registerSpell('get', (args) async {
      if (args case [String url, Map headers]) {
        return _response(
          await http.get(url, headers: Map<String, String>.from(headers)),
        );
      }
      throw ArgumentError('get expects a URL and a vault of text headers.');
    });

    registerSpell('post', (args) async {
      if (args case [String url, Map headers, final body]) {
        final payload = switch (body) {
          String text => text,
          Map fields => Map<String, String>.from(fields),
          _ => throw ArgumentError(
            'post body must be text or a vault of text fields.',
          ),
        };
        return _response(
          await http.post(
            url,
            headers: Map<String, String>.from(headers),
            body: payload,
          ),
        );
      }
      throw ArgumentError(
        'post expects a URL, a vault of text headers, and a body.',
      );
    });
  }

  static Map<String, Object> _response(HttpResponse response) => {
    'statusCode': response.statusCode,
    'body': response.body,
    'headers': response.headers,
  };
}
