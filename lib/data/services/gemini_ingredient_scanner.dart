import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;

import 'ingredient_catalog.dart';

/// Shared interface so real and mock scanners can be swapped cleanly.
abstract class IngredientScanner {
  Future<List<DetectedIngredient>> scanPhoto(Uint8List? imageBytes);
  Future<List<DetectedIngredient>> scanReceipt(Uint8List? imageBytes);
}

/// Real Vision / OCR scanner powered by Gemini.
class GeminiIngredientScanner implements IngredientScanner {
  const GeminiIngredientScanner({
    required this.apiKey,
    this.catalog = const IngredientCatalog(),
  });

  final String apiKey;
  final IngredientCatalog catalog;

  @override
  Future<List<DetectedIngredient>> scanPhoto(Uint8List? imageBytes) {
    if (imageBytes == null) return Future.value(const []);
    return _analyzeImage(
      imageBytes: imageBytes,
      prompt: 'Identify all visible food ingredients in this fridge or grocery '
          'photo. Return ONLY a JSON array of objects with keys "name" '
          '(short English ingredient name, e.g. "Tomato", "Milk") and '
          '"confident" (boolean). Ignore non-food items.',
    );
  }

  @override
  Future<List<DetectedIngredient>> scanReceipt(Uint8List? imageBytes) {
    if (imageBytes == null) return Future.value(const []);
    return _analyzeImage(
      imageBytes: imageBytes,
      prompt: 'Read this grocery receipt (may be in Turkish or English) and '
          'extract ONLY food/grocery ingredients. Translate product names to '
          'short, clean English ingredient names (e.g. "SÜT 1L" -> "Milk", '
          '"DOMATES" -> "Tomato"). Ignore store info, prices, bags, and '
          'non-food items. Return ONLY a JSON array of objects with keys '
          '"name" (string) and "confident" (boolean).',
    );
  }

  Future<List<DetectedIngredient>> _analyzeImage({
    required Uint8List imageBytes,
    required String prompt,
  }) async {
    const models = [
      'gemini-3.5-flash-lite',
      'gemini-4-hydrogen',
      'gemini-3.8-flash',
    ];
    String lastError = 'Unknown error';

    for (final model in models) {
      final uri = Uri.parse(
        'https://generativelanguage.googleapis.com/v1beta/models/'
            '$model:generateContent?key=$apiKey',
      );

      try {
        final response = await http
            .post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt},
                  {
                    'inline_data': {
                      'mime_type': 'image/jpeg',
                      'data': base64Encode(imageBytes),
                    },
                  },
                ],
              },
            ],
            'generationConfig': {'responseMimeType': 'application/json'},
          }),
        )
            .timeout(const Duration(seconds: 15));

        if (response.statusCode == 200) {
          final decoded = jsonDecode(response.body) as Map<String, dynamic>;
          final text =
          decoded['candidates'][0]['content']['parts'][0]['text'] as String;
          final list = jsonDecode(text) as List<dynamic>;

          return list
              .map((item) {
            final map = item as Map<String, dynamic>;
            final name =
            catalog.canonicalName(map['name'] as String? ?? '');
            return DetectedIngredient(
              name: name,
              shelf: catalog.shelfFor(name),
              confident: map['confident'] as bool? ?? true,
            );
          })
              .where((d) => d.name.isNotEmpty)
              .toList();
        }

        lastError = '$model (${response.statusCode}): ${response.body}';
        if (response.statusCode != 503 && response.statusCode != 404) {
          break;
        }
      } on TimeoutException {
        lastError = '$model timed out after 15 seconds';
      }
    }

    throw Exception('Scan failed: $lastError');
  }
}