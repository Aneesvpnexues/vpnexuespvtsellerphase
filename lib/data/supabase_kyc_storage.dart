import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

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

  /// Creates a short-lived (1 hour) signed URL for a private object.
  ///
  /// Returns null when Supabase answers with an empty body so the caller can
  /// show its "preview not available" message instead of a broken link.
  Future<String?> signedUrl(String objectPath) async {
    final String path = objectPath.trim();
    if (!isConfigured || path.isEmpty) return null;

    final Uri uri = Uri.parse(
      '$_supabaseUrl/storage/v1/object/sign/$_bucket/$path',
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
            body: '{"expiresIn":3600}',
          )
          .timeout(_timeout);
    } catch (_) {
      return null;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      debugPrint(
        '[SupabaseKycStorage] sign failed: '
        '${response.statusCode} ${response.body}',
      );
      return null;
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
    if (signed.startsWith('https://')) return signed;
    if (signed.startsWith('/')) return '$_supabaseUrl$signed';
    return null;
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
