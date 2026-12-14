import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'config.dart';

Future<dynamic> getJson(Future<http.Response> request) async {
  final response = await request;
  if (response.statusCode >= 400) {
    throw HttpException(
      'HTTP ${response.statusCode}',
      uri: response.request?.url,
    );
  }

  if (response.statusCode == HttpStatus.noContent) {
    return null;
  }

  return jsonDecode(utf8.decode(response.bodyBytes));
}

Future<http.Response> utd2(
  http.Client client,
  String path, [
  Map<String, String>? query,
]) {
  final url = Uri.parse('$utd2Url/$path').replace(queryParameters: query);
  return client.get(
    url,
    headers: {'DB-Client-Id': utd2ClientId, 'DB-Api-Key': utd2ApiKey},
  );
}
