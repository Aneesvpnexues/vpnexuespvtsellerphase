import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import '../data/api_config.dart';
import '../data/api_error.dart';
import 'kyc_document.dart';

/// Uploads KYC documents to the **private** Supabase Storage bucket and
/// creates short-lived signed URLs for previews.
///
/// This is the app-side replacement for the Spring Boot KYC endpoint: the
/// seller API's bucket lives in another Supabase project, so documents picked
/// during signup were never really uploaded and the Profile -> Verification
/// (KYC) page could not upload at all. Everything here uses the same anon key
/// as the rest of the app; `027_kyc_documents_storage.sql` adds the Storage RLS
/// policies that make those requests legal.
///
/// The bucket is private — no public URL is ever returned or stored. Paths are
/// `{ownerId}/{slot}_{timestamp}_{random}.{ext}`; the owner id is the Firebase
/// UID (or the pre-OTP registration id) so a seller's files stay together.
class SupabaseKycStorage {
  SupabaseKycStorage({
    http.Client? client,
    String? supabaseUrl,
    String? anonKey,
    String? bucket,
  }) : _client = client ?? http.Client(),
       _supabaseUrl = _trimSlash(supabaseUrl ?? ApiConfig.supabaseUrl),
       _anonKey = (anonKey ?? ApiConfig.supabaseAnonKey).trim(),
       _bucket = (bucket ?? defaultBucket).trim();

  /// Private bucket created by `027_kyc_documents_storage.sql`.
  static const String defaultBucket = 'kyc-documents';

  /// Must stay in sync with the bucket's `file_size_limit` (10 MB).
  static const int maxBytes = 10485760;

  static const Duration _timeout = Duration(seconds: 60);

  final http.Client _client;
  final String _supabaseUrl;
  final String _anonKey;
  final String _bucket;

  static String _trimSlash(String value) =>
      value.replaceFirst(RegExp(r'/+$'), '');

  bool get isConfigured =>
      _supabaseUrl.isNotEmpty && _anonKey.isNotEmpty && _bucket.isNotEmpty;

  /// Uploads [bytes] and returns the Storage object path to save in
  /// `seller_verify_your_details.{slot}_storage_path`.
  Future<String> upload({
    required String ownerId,
    required KycDocumentSlot slot,
    required String filename,
    required Uint8List bytes,
    String? contentType,
  }) async {
    if (!isConfigured) {
      throw const ApiException('Document storage is not configured.');
    }
    final String owner = _pathSegment(ownerId.trim());
    if (owner.isEmpty) {
      throw const ApiException(
        'Please sign in again before uploading documents.',
        statusCode: 401,
      );
    }
    if (bytes.isEmpty) {
      throw const ApiException('That document is empty. Please pick another.');
    }
    if (bytes.length > maxBytes) {
      throw const ApiException(
        'That document is larger than 10 MB. Please pick a smaller file.',
      );
    }

    final String extension = _extensionFor(contentType, filename);
    final String objectPath =
        '$owner/${slot.apiValue.toLowerCase()}_'
        '${DateTime.now().microsecondsSinceEpoch}_${_randomToken()}$extension';
    final Uri uri = Uri.parse(
      '$_supabaseUrl/storage/v1/object/$_bucket/$objectPath',
    );

    http.Response response;
    try {
      response = await _client
          .put(
            uri,
            headers: <String, String>{
              'apikey': _anonKey,
              'Authorization': 'Bearer $_anonKey',
              'Content-Type': contentType?.trim().isNotEmpty == true
                  ? contentType!.trim()
                  : 'application/octet-stream',
              // A re-upload replaces the object at the same logical slot.
              'x-upsert': 'true',
              'cache-control': '3600',
            },
            body: bytes,
          )
          .timeout(_timeout);
    } catch (_) {
      throw const ApiException(
        'Could not upload the document. Check your connection and try again.',
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException(
        _storageError(response),
        statusCode: response.statusCode,
      );
    }
    return objectPath;
  }

  /// Finds the newest object in [ownerId]'s folder whose filename starts with
  /// [prefix] (for example `aadhaar_`). Used to recover legacy rows that saved
  /// a filename but never stored the object path. Returns null when the bucket
  /// has no matching object.
  Future<String?> findObject({
    required String ownerId,
    required String prefix,
  }) async {
    final String owner = _pathSegment(ownerId.trim());
    if (!isConfigured || owner.isEmpty) return null;

    final Uri uri = Uri.parse(
      '$_supabaseUrl$_storagePrefix/object/list/$_bucket',
    );
    http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: <String, String>{
              'apikey': _anonKey,
              'Authorization': 'Bearer $_anonKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, dynamic>{
              'prefix': owner,
              'limit': 100,
              'offset': 0,
              'sortBy': <String, String>{
                'column': 'created_at',
                'order': 'desc',
              },
            }),
          )
          .timeout(_timeout);
    } catch (_) {
      return null;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) return null;

    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      return null;
    }
    if (decoded is! List) return null;
    for (final Object? raw in decoded) {
      if (raw is! Map) continue;
      final String name = (raw['name'] ?? '').toString().trim();
      if (name.toLowerCase().startsWith(prefix.toLowerCase())) {
        return '$owner/$name';
      }
    }
    return null;
  }

  /// Storage API mount point. Supabase returns `signedURL` as `/object/sign/…`
  /// (relative to `<supabaseUrl>/storage/v1`); the full download URL is
  /// `<supabaseUrl>/storage/v1/object/sign/…`. Omitting `/storage/v1` produced
  /// a 404 so View Document could never open the uploaded document (BUG-020).
  static const String _storagePrefix = '/storage/v1';

  /// Creates a short-lived signed URL for a private object.
  ///
  /// [expiresInSeconds] defaults to 5 minutes — just long enough for a secure
  /// in-app viewer to fetch the bytes; never persist or log the returned URL.
  ///
  /// Returns `null` when the object no longer exists (404) or Supabase answers
  /// with an empty body so the caller can show "document not available".
  /// Throws [ApiException] for inaccessible (401/403) or other failed signing
  /// so a real permission problem is not masked as "missing document", and for
  /// a timed-out or unreachable storage API. Object paths are sanitized to
  /// prevent path traversal / injection.
  Future<String?> signedUrl(
    String objectPath, {
    int expiresInSeconds = 300,
  }) async {
    final String? safePath = _safeObjectPath(objectPath);
    if (!isConfigured || safePath == null) return null;

    // safePath is already per-segment URL-encoded; bucket is a plain name.
    final Uri uri = Uri.parse(
      '$_supabaseUrl$_storagePrefix/object/sign/$_bucket/$safePath',
    );
    http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: <String, String>{
              'apikey': _anonKey,
              'Authorization': 'Bearer $_anonKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(<String, dynamic>{
              'expiresIn': expiresInSeconds < 1 ? 1 : expiresInSeconds,
            }),
          )
          .timeout(_timeout);
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException(
        'Could not reach document storage. Check your connection and try again.',
      );
    }

    if (response.statusCode == 404) {
      // The object is gone from the private bucket.
      return null;
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw ApiException(
        'You do not have permission to view this document.',
        statusCode: response.statusCode,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint(
        '[SupabaseKycStorage] sign failed: '
        '${response.statusCode} (body length ${response.body.length})',
      );
      throw ApiException(
        _storageError(response),
        statusCode: response.statusCode,
      );
    }

    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      return null;
    }
    if (decoded is! Map<String, dynamic>) return null;
    final Object? raw =
        decoded['signedURL'] ?? decoded['signedUrl'] ?? decoded['url'];
    final String signed = (raw ?? '').toString().trim();
    if (signed.isEmpty) return null;
    return _fullSignedUrl(signed);
  }

  /// Normalizes Supabase's `signedURL` to an absolute download URL.
  String _fullSignedUrl(String signed) {
    // Already absolute (some Supabase versions / proxies return full URLs).
    if (signed.startsWith('https://') || signed.startsWith('http://')) {
      return signed;
    }
    // `/storage/v1/object/sign/…` — project root relative.
    if (signed.startsWith('$_storagePrefix/')) return '$_supabaseUrl$signed';
    // `/object/sign/…` — what Supabase Storage actually returns; it is
    // relative to `<supabaseUrl>/storage/v1`, so the prefix must be added.
    if (signed.startsWith('/')) return '$_supabaseUrl$_storagePrefix$signed';
    // Bare `object/sign/…`.
    return '$_supabaseUrl$_storagePrefix/$signed';
  }

  /// Trims and validates a Storage object path; rejects traversal, absolute
  /// paths, URLs and empty segments; URL-encodes each segment. Returns null
  /// when the path cannot name a safe object inside [_bucket].
  static String? _safeObjectPath(String raw) {
    var path = raw.trim();
    if (path.isEmpty) return null;
    // Strip an accidental query string / fragment.
    final int q = path.indexOf('?');
    if (q >= 0) path = path.substring(0, q);
    final int f = path.indexOf('#');
    if (f >= 0) path = path.substring(0, f);
    if (path.isEmpty) return null;
    // Reject absolute paths, Windows separators and any URL.
    if (path.startsWith('/') ||
        path.contains('\\') ||
        path.contains('://') ||
        path.contains('\u0000')) {
      return null;
    }
    final List<String> segments = path.split('/');
    for (final String segment in segments) {
      if (segment.isEmpty || segment == '.' || segment == '..') return null;
    }
    return segments.map(Uri.encodeComponent).join('/');
  }

  /// Uploads a KYC document to Cloudinary (unsigned preset) and returns the
  /// secure URL. This avoids Supabase Storage bucket setup on new projects.
  Future<String> uploadToCloudinary({
    required KycDocumentSlot slot,
    required String filename,
    required Uint8List bytes,
    String? contentType,
  }) async {
    if (bytes.isEmpty) {
      throw const ApiException('That document is empty. Please pick another.');
    }
    if (bytes.length > maxBytes) {
      throw const ApiException(
        'That document is larger than 10 MB. Please pick a smaller file.',
      );
    }
    final String cloudName = ApiConfig.cloudinaryCloudName.trim();
    final String preset = ApiConfig.cloudinaryUploadPreset.trim();
    if (cloudName.isEmpty || preset.isEmpty) {
      throw const ApiException('Cloudinary is not configured.');
    }
    final String folder = ApiConfig.cloudinaryFolder.trim();
    final Uri uri =
        Uri.parse('https://api.cloudinary.com/v1_1/$cloudName/auto/upload');

    final http.MultipartRequest request = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = preset;
    if (folder.isNotEmpty) {
      request.fields['folder'] = '$folder/kyc';
    }
    final String mime = (contentType ?? '').trim().isNotEmpty
        ? contentType!.trim()
        : _mimeFromName(filename);
    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: filename,
        contentType: _mediaType(mime),
      ),
    );

    http.Response response;
    try {
      final http.StreamedResponse streamed =
          await _client.send(request).timeout(_timeout);
      response = await http.Response.fromStream(streamed);
    } catch (_) {
      throw const ApiException(
        'Could not upload the document. Check your connection and try again.',
      );
    }

    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      decoded = null;
    }
    final Map<String, dynamic> map = decoded is Map
        ? Map<String, dynamic>.from(decoded)
        : <String, dynamic>{};

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final Object? error = map['error'];
      final String message = error is Map
          ? (error['message'] ?? '').toString().trim()
          : (map['message'] ?? '').toString().trim();
      throw ApiException(
        message.isNotEmpty
            ? message
            : 'Could not upload the document. Please try again.',
        statusCode: response.statusCode,
      );
    }

    final String url =
        (map['secure_url'] ?? map['url'] ?? '').toString().trim();
    if (url.isEmpty) {
      throw const ApiException(
        'The image service returned an invalid response.',
      );
    }
    return url;
  }

  static String _mimeFromName(String filename) {
    final String ext = filename.split('.').last.toLowerCase();
    return switch (ext) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      'heic' || 'heif' => 'image/heic',
      'pdf' => 'application/pdf',
      _ => 'image/jpeg',
    };
  }

  static MediaType _mediaType(String mime) {
    final parts = mime.split('/');
    if (parts.length == 2 && parts[0].isNotEmpty && parts[1].isNotEmpty) {
      return MediaType(parts[0], parts[1]);
    }
    return MediaType('application', 'octet-stream');
  }

  void close() => _client.close();

  static String _pathSegment(String value) =>
      value.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

  static String _extensionFor(String? contentType, String filename) {
    final String mime = (contentType ?? '').trim().toLowerCase();
    switch (mime) {
      case 'image/png':
        return '.png';
      case 'image/webp':
        return '.webp';
      case 'image/heic':
      case 'image/heif':
        return '.heic';
      case 'application/pdf':
        return '.pdf';
    }
    final String ext = filename.split('.').last.toLowerCase();
    return switch (ext) {
      'png' => '.png',
      'webp' => '.webp',
      'heic' || 'heif' => '.heic',
      'pdf' => '.pdf',
      _ => '.jpg',
    };
  }

  static String _randomToken() {
    const String alphabet = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final Random random = Random.secure();
    return List<String>.generate(
      8,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

  static String _storageError(http.Response response) {
    Object? decoded;
    try {
      decoded = jsonDecode(response.body);
    } catch (_) {
      decoded = null;
    }
    String message = '';
    if (decoded is Map<String, dynamic>) {
      for (final String key in <String>['message', 'error', 'statusCode']) {
        final Object? value = decoded[key];
        if (value is String && value.trim().isNotEmpty) {
          message = value.trim();
          break;
        }
      }
    }
    if (response.statusCode == 404 ||
        response.statusCode == 400 ||
        message.toLowerCase().contains('bucket not found') ||
        response.body.contains('NoSuchBucket')) {
      return 'Document storage is not set up yet. Run '
          '027_kyc_documents_storage.sql in Supabase, then try again.';
    }
    if (message == 'new row violates row-level security policy' ||
        message.contains('row-level security')) {
      return 'Document storage permissions are missing. Run '
          '027_kyc_documents_storage.sql in Supabase, then try again.';
    }
    return message.isEmpty
        ? 'Could not upload the document. Please try again.'
        : message;
  }
}
