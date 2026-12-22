import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:financa/data/financa_store.dart';
import 'package:http/http.dart' as http;

/// Transporte com o Gemini. Mesmo esquema do Oráculo do RPG: várias chaves e
/// vários modelos, passando para o próximo quando um falha.
class GeminiClient {
  GeminiClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const defaultModels = [
    'gemini-4-hydrogen',
    'gemini-3.5-flash-lite',
    'gemini-3.1-flash-lite',
    'gemini-3.6-flash',
  ];

  Future<Map<String, dynamic>> generateJson({
    required List<String> keys,
    required List<String> models,
    required String system,
    required String context,
    required Map<String, dynamic> schema,
    Uint8List? media,
    String mimeType = '',
    int maxOutputTokens = 4096,
    Duration attemptTimeout = const Duration(seconds: 15),
    Duration totalTimeout = const Duration(seconds: 50),
  }) async {
    if (keys.isEmpty) {
      throw const FinancaException(
        'A leitura por IA ainda não tem chave. Cadastre uma em Casa, '
        'Leitura por IA.',
      );
    }
    final body = jsonEncode({
      'systemInstruction': {
        'parts': [
          {'text': system},
        ],
      },
      'contents': [
        {
          'role': 'user',
          'parts': [
            {'text': context},
            if (media != null)
              {
                'inlineData': {
                  'mimeType': mimeType,
                  'data': base64Encode(media),
                },
              },
          ],
        },
      ],
      'generationConfig': {
        'maxOutputTokens': maxOutputTokens,
        'responseMimeType': 'application/json',
        'responseJsonSchema': schema,
        'thinkingConfig': {'thinkingLevel': 'low'},
      },
    });

    final deadline = DateTime.now().add(totalTimeout);
    final usable = [...keys];
    var problem = _Problem.network;
    for (final model in models.isEmpty ? defaultModels : models) {
      for (final key in [...usable]) {
        if (DateTime.now().isAfter(deadline)) throw _failure(problem);
        final http.Response response;
        try {
          response = await _client
              .post(
                Uri.https(
                  'generativelanguage.googleapis.com',
                  '/v1beta/models/$model:generateContent',
                ),
                headers: {
                  'x-goog-api-key': key,
                  'Content-Type': 'application/json',
                },
                body: body,
              )
              .timeout(attemptTimeout);
        } on TimeoutException {
          // Modelo travado para uma chave costuma travar para todas.
          problem = _Problem.overloaded;
          break;
        } on http.ClientException {
          throw _failure(_Problem.network);
        }

        if (response.statusCode == 200) {
          final json = _read(response);
          if (json != null) return json;
          problem = _Problem.unreadable;
          break;
        }
        final invalidKey =
            response.statusCode == 401 ||
            response.statusCode == 403 ||
            response.body.contains('API_KEY_INVALID') ||
            response.body.contains('API_KEY_EXPIRED');
        if (invalidKey) {
          usable.remove(key);
          problem = _Problem.key;
        } else if (response.statusCode == 429) {
          problem = _Problem.quota;
        } else {
          problem = response.statusCode >= 500
              ? _Problem.overloaded
              : _Problem.unreadable;
          break;
        }
      }
    }
    throw _failure(problem);
  }

  static Map<String, dynamic>? _read(http.Response response) {
    try {
      final root = jsonDecode(utf8.decode(response.bodyBytes)) as Map;
      final candidate = (root['candidates'] as List).first as Map;
      final parts = (candidate['content'] as Map)['parts'] as List;
      final text = [
        for (final part in parts)
          if (part is Map && part['thought'] != true && part['text'] is String)
            part['text'] as String,
      ].join();
      return (jsonDecode(text) as Map).cast<String, dynamic>();
    } catch (_) {
      // Resposta bloqueada, cortada ou fora do formato: vale tentar outro
      // modelo, então não é erro ainda.
      return null;
    }
  }

  static FinancaException _failure(_Problem problem) =>
      FinancaException(switch (problem) {
        _Problem.network => 'Sem conexão com a IA. Confira sua internet.',
        _Problem.overloaded => 'A IA está demorando demais agora.',
        _Problem.quota => 'O limite gratuito da IA acabou por enquanto.',
        _Problem.key => 'As chaves de IA não estão mais válidas.',
        _Problem.unreadable => 'A IA não conseguiu entender desta vez.',
      });

  void close() => _client.close();
}

enum _Problem { network, overloaded, quota, key, unreadable }
