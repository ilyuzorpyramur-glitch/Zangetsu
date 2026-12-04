import 'dart:convert';

import 'package:dio/dio.dart';

/// Translation of a whole chapter, done on the Hataru server.
///
/// The phone never holds a key: the chapter goes to the VPS, Google Translate
/// turns it into Russian block by block and the result is cached in Postgres,
/// so the same chapter costs one request no matter how many people read it.
/// The answer is the finished chapter — the reader shows it at once instead of
/// waiting for paragraphs to trickle in.
class NovelTranslationResult {
  const NovelTranslationResult({
    required this.html,
    required this.blocks,
    required this.seconds,
    required this.model,
  });

  final String html;
  final int blocks;
  final double seconds;
  final String model;
}

class NovelTranslationException implements Exception {
  const NovelTranslationException(this.message);

  final String message;

  @override
  String toString() => 'NovelTranslationException($message)';
}

/// Text-style helpers shared by the reader and its settings.
class NovelTranslationLang {
  const NovelTranslationLang(this.code, this.label);

  final String code;
  final String label;
}

const List<NovelTranslationLang> novelTranslationTargets = [
  NovelTranslationLang('ru', 'Русский'),
  NovelTranslationLang('en', 'English'),
  NovelTranslationLang('uk', 'Українська'),
];

/// What a chapter can be translated from. 'auto' asks the server to look at
/// the text itself; the rest are the usual light-novel languages.
const List<NovelTranslationLang> novelTranslationSources = [
  NovelTranslationLang('auto', 'Авто'),
  NovelTranslationLang('en', 'English'),
  NovelTranslationLang('ja', '日本語'),
  NovelTranslationLang('ko', '한국어'),
  NovelTranslationLang('zh', '中文'),
];

class NovelTranslationClient {
  NovelTranslationClient({Dio? dio, String? baseUrl})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              baseUrl: baseUrl ?? defaultBaseUrl,
              connectTimeout: const Duration(seconds: 10),
              receiveTimeout: const Duration(minutes: 3),
              headers: {'Accept': 'application/json'},
            ),
          );

  /// Same public endpoint the catalogue uses.
  static const String defaultBaseUrl = 'https://82-22-53-78.sslip.io';

  final Dio _dio;

  Future<NovelTranslationResult> translate({
    required String html,
    required String targetLang,
    String sourceLang = 'auto',
  }) async {
    if (html.trim().isEmpty) {
      throw const NovelTranslationException('empty chapter');
    }
    try {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/ranobe/translate',
        data: {
          'html': html,
          'target_lang': targetLang,
          // 'auto' lets the server read the chapter's own letters: sending
          // English for a Japanese raw used to produce a translation of a
          // translation.
          'source_lang': sourceLang,
        },
      );
      final body = response.data ?? const <String, dynamic>{};
      final translated = (body['html'] as String?) ?? '';
      if (translated.trim().isEmpty) {
        throw const NovelTranslationException('empty answer');
      }
      final stats = (body['stats'] as Map?) ?? const {};
      return NovelTranslationResult(
        html: translated,
        blocks: (stats['blocks'] as num?)?.toInt() ?? 0,
        seconds: (stats['seconds'] as num?)?.toDouble() ?? 0,
        model: (stats['model'] as String?) ?? '',
      );
    } on DioException catch (error) {
      throw NovelTranslationException(
        'server ${error.response?.statusCode ?? error.type.name}',
      );
    } on NovelTranslationException {
      rethrow;
    } on Object catch (error) {
      throw NovelTranslationException(error.toString());
    }
  }

  /// Best guess of the chapter's language from its own letters — used when
  /// the reader is set to 'auto' so a Japanese raw is not sent as English.
  static String detect(String html) {
    final text = html.replaceAll(RegExp(r'<[^>]+>'), ' ');
    final letters = text.replaceAll(
      RegExp(r'[^A-Za-zА-Яа-яЁё\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]'),
      '',
    );
    if (letters.isEmpty) return 'en';
    double share(RegExp re) => re.allMatches(letters).length / letters.length;
    if (share(RegExp(r'[\u3040-\u30ff]')) > 0.1) return 'ja';
    if (share(RegExp(r'[\uac00-\ud7af]')) > 0.2) return 'ko';
    if (share(RegExp(r'[\u4e00-\u9fff]')) > 0.2) return 'zh';
    if (share(RegExp(r'[А-Яа-яЁё]')) > 0.4) return 'ru';
    return 'en';
  }

  /// Cheap language sniff used to decide whether a chapter needs the server
  /// at all: a chapter already in Russian is never sent anywhere.
  static bool looksLike(String html, String lang) {
    final text = html.replaceAll(RegExp(r'<[^>]+>'), ' ');
    if (text.trim().isEmpty) return true;
    final letters = text.replaceAll(RegExp(r'[^A-Za-zА-Яа-яЁё\u3040-\u30ff\u4e00-\u9fff\uac00-\ud7af]'), '');
    if (letters.isEmpty) return true;
    int count(RegExp re) => re.allMatches(letters).length;
    final total = letters.length;
    switch (lang) {
      case 'ru':
      case 'uk':
        return count(RegExp(r'[А-Яа-яЁё]')) / total > 0.6;
      case 'ja':
        return count(RegExp(r'[\u3040-\u30ff\u4e00-\u9fff]')) / total > 0.3;
      case 'ko':
        return count(RegExp(r'[\uac00-\ud7af]')) / total > 0.3;
      case 'zh':
        return count(RegExp(r'[\u4e00-\u9fff]')) / total > 0.3;
      case 'en':
        return count(RegExp(r'[A-Za-z]')) / total > 0.6;
      default:
        return false;
    }
  }
}

/// Small helper for logging without leaking chapter text.
String novelTranslationDebug(Object? value) => jsonEncode(value);
