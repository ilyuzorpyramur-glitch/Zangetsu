import 'package:dio/dio.dart';

import '../playback/watch_history.dart';
import '../zmode/remote_catalogue.dart';

/// One comment as the server returns it.
class Comment {
  Comment({
    required this.id,
    required this.titleKey,
    required this.episodeKey,
    required this.parentId,
    required this.author,
    required this.body,
    required this.deleted,
    required this.mine,
    required this.likes,
    required this.myVote,
    required this.createdAt,
    this.replies = const [],
  });

  final int id;
  final String titleKey;
  final String? episodeKey;
  final int? parentId;
  final String author;
  final String body;
  final bool deleted;
  final bool mine;
  final int likes;
  final int myVote;
  final DateTime? createdAt;
  final List<Comment> replies;

  factory Comment.fromJson(Map<String, dynamic> j) => Comment(
        id: (j['id'] as num).toInt(),
        titleKey: '${j['title_key'] ?? ''}',
        episodeKey: j['episode_key'] as String?,
        parentId: (j['parent_id'] as num?)?.toInt(),
        author: '${j['author'] ?? 'Гость'}',
        body: '${j['body'] ?? ''}',
        deleted: j['deleted'] == true,
        mine: j['mine'] == true,
        likes: (j['likes'] as num?)?.toInt() ?? 0,
        myVote: (j['my_vote'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.tryParse('${j['created_at'] ?? ''}'),
        replies: [
          for (final r in (j['replies'] as List? ?? const []))
            Comment.fromJson((r as Map).cast<String, dynamic>()),
        ],
      );
}

/// The app's own server: comments and cross-device watch progress.
///
/// Nothing here is cached on purpose — comments are small and always leave
/// with a fresh read, and a stale thread is worse than a spinner.
class SocialApi {
  SocialApi({Dio? dio, required this.token})
      : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: RemoteCatalogue.defaultBaseUrl,
              connectTimeout: const Duration(seconds: 15),
              receiveTimeout: const Duration(seconds: 25),
            ));

  final Dio _dio;

  /// Bearer token of the signed-in account; null for a guest (reads still work).
  final String? token;

  Options get _opts => Options(
        headers: {if (token != null) 'Authorization': 'Bearer $token'},
      );

  bool get canWrite => token != null;

  Future<List<Comment>> list(String titleKey, {String? episodeKey}) async {
    final res = await _dio.get('/api/v1/comments', queryParameters: {
      'title_key': titleKey,
      if (episodeKey != null) 'episode_key': episodeKey,
      'limit': 100,
    }, options: _opts);
    final items = (res.data as Map)['items'] as List? ?? const [];
    return [for (final c in items) Comment.fromJson((c as Map).cast<String, dynamic>())];
  }

  Future<int> count(String titleKey) async {
    final res = await _dio
        .get('/api/v1/comments/count', queryParameters: {'title_key': titleKey});
    return ((res.data as Map)['count'] as num?)?.toInt() ?? 0;
  }

  Future<Comment> post(String titleKey,
      {String? episodeKey, int? parentId, required String body}) async {
    final res = await _dio.post('/api/v1/comments', data: {
      'title_key': titleKey,
      if (episodeKey != null) 'episode_key': episodeKey,
      if (parentId != null) 'parent_id': parentId,
      'body': body,
    }, options: _opts);
    return Comment.fromJson((res.data as Map).cast<String, dynamic>());
  }

  Future<void> delete(int id) => _dio.delete('/api/v1/comments/$id', options: _opts);

  Future<({int likes, int myVote})> vote(int id, int value) async {
    final res = await _dio.post('/api/v1/comments/$id/like',
        data: {'value': value}, options: _opts);
    final m = (res.data as Map);
    return (
      likes: (m['likes'] as num?)?.toInt() ?? 0,
      myVote: (m['my_vote'] as num?)?.toInt() ?? 0,
    );
  }

  Future<void> report(int id) =>
      _dio.post('/api/v1/comments/$id/report', data: {}, options: _opts);

  // ── progress ───────────────────────────────────────────────────────────────

  /// Push the local history. The server keeps the newer row per show, so this
  /// may be called as often as convenient.
  Future<int> pushProgress(List<HistoryEntry> entries, {String profileId = ''}) async {
    if (token == null || entries.isEmpty) return 0;
    final items = [
      for (final e in entries)
        {
          'profile_id': profileId,
          'source_id': e.sourceId,
          'show_id': e.showId,
          'show_title': e.showTitle,
          'cover': e.cover,
          'show_url': e.showUrl,
          'category': e.category,
          'episode_id': e.episodeId,
          'episode_number': e.episodeNumber,
          'episode_url': e.episodeUrl,
          'position_ms': e.position.inMilliseconds,
          'duration_ms': e.duration.inMilliseconds,
          'updated_at': e.updatedAt,
        },
    ];
    final res = await _dio.put('/api/v1/me/progress',
        data: {'items': items}, options: _opts);
    return ((res.data as Map)['written'] as num?)?.toInt() ?? 0;
  }

  /// Rows from the account, newest first. The caller merges them locally by
  /// `updated_at` so a fresh device pulls the progress it never had.
  Future<List<Map<String, dynamic>>> pullProgress({String profileId = ''}) async {
    if (token == null) return const [];
    final res = await _dio.get('/api/v1/me/progress',
        queryParameters: {'profile_id': profileId}, options: _opts);
    final items = (res.data as Map)['items'] as List? ?? const [];
    return [for (final r in items) (r as Map).cast<String, dynamic>()];
  }
}
