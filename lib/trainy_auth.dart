import 'dart:io';

import 'package:http/http.dart' as http;

import 'api.dart';
import 'config.dart';

class TrainyAuth {
  TrainyAuth._(this._refreshToken, this._tokenFile);

  String _refreshToken;
  final File _tokenFile;

  static TrainyAuth load() {
    final tokenFile = File(
      '${Platform.environment['HOME'] ?? Platform.environment['USERPROFILE']}/.trainy-rich-presence',
    );
    final refreshToken = tokenFile.existsSync()
        ? tokenFile.readAsLinesSync().last
        : _promptHidden('Trainy refresh token: ');

    return TrainyAuth._(refreshToken, tokenFile);
  }

  Future<String> accessToken(http.Client client) async {
    final body = {
      'grant_type': 'refresh_token',
      'refresh_token': _refreshToken,
    };
    final response = await getJson(
      client.post(Uri.parse('$trainyUrl/auth/token'), body: body),
    );
    _refreshToken = response['refreshToken'] as String;
    _tokenFile.writeAsStringSync(_refreshToken);

    if (Platform.isLinux || Platform.isMacOS) {
      Process.runSync('chmod', ['600', _tokenFile.path]);
    }

    return response['accessToken'] as String;
  }

  static String _promptHidden(String label) {
    stdout.write(label);
    stdin.echoMode = false;

    final input = stdin.readLineSync() ?? '';
    stdin.echoMode = true;
    stdout.writeln();

    return input.trim();
  }
}
