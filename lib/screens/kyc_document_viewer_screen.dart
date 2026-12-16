import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:pdfx/pdfx.dart' as pdfx;

import '../data/api_error.dart' as api_error;
import '../l10n/app_strings.dart';
import '../services/backend_service.dart' as backend;
import '../services/kyc_repository.dart';
import '../theme/app_colors.dart';
import '../theme/app_text_styles.dart';

/// What went wrong while opening a KYC document.
enum KycDocumentErrorKind {
  /// No document id / no bytes — nothing on record to show.
  missing,

  /// The document exists but could not be retrieved (auth / permission /
  /// storage error / network).
  inaccessible,

  /// The object was reached but the bytes are not a readable document.
  unreadable,

  /// Reached + readable container, but not a supported PDF / image type.
  unsupported,

  /// Timed out.
  timeout,
}

class KycDocumentException implements Exception {
  const KycDocumentException(this.kind, this.message);

  final KycDocumentErrorKind kind;
  final String message;

  @override
  String toString() => message;
}

enum _KycDocKind { pdf, image }

/// Secure, in-app document viewer for KYC documents (Profile -> Verification
/// (KYC) -> View Document). Supports PDF and common image formats.
///
/// Security properties:
///  * Bytes are fetched in memory only — nothing is written to disk, cached
///    on disk, shared, or logged; signed URLs are never persisted or shown.
///  * The document is loaded through the app's [KycRepository], which returns
///    a short-lived signed URL for a private bucket (authenticated, ownership-
///    checked server side); only `https` URLs are fetched.
///  * No external application is launched; no public URL is ever produced.
///  * Loading, missing/inaccessible, unreadable and unsupported states are
///    all surfaced with a Retry action instead of failing silently.
class KycDocumentViewerScreen extends StatefulWidget {
  const KycDocumentViewerScreen({
    super.key,
    required this.title,
    this.filename,
    this.documentId,
    this.localBytes,
    this.repository,
    this.signedUrl,
    this.timeout = const Duration(seconds: 30),
    this.httpClient,
  });

  /// Header title, e.g. 'Aadhaar Card'.
  final String title;

  /// Original uploaded file name (display + type sniffing). Never a full id.
  final String? filename;

  /// KYC document id — for Supabase KYC this is the private Storage object
  /// path. Required unless [localBytes] or [signedUrl] is provided.
  final String? documentId;

  /// In-memory bytes for a just-uploaded document; rendered without any
  /// network call. Never persisted.
  final Uint8List? localBytes;

  /// Source of the short-lived signed URL when [signedUrl] is not supplied.
  final KycRepository? repository;

  /// Pre-resolved short-lived signed `https` URL. Optional; normally the
  /// viewer asks [repository]. Never logged or persisted.
  final String? signedUrl;

  final Duration timeout;

  final http.Client? httpClient;

  @override
  State<KycDocumentViewerScreen> createState() =>
      _KycDocumentViewerScreenState();
}

class _KycDocumentViewerScreenState extends State<KycDocumentViewerScreen> {
  bool _loading = true;
  KycDocumentException? _error;

  _KycDocKind? _kind;
  Uint8List? _bytes;

  // PDF
  pdfx.PdfController? _pdfController;
  pdfx.PdfDocument? _pdfDocument;
  int _pdfPages = 0;
  int _pdfPage = 1;

  http.Client? _ownedClient;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _loadGeneration++;
    _teardownPdf();
    _ownedClient?.close();
    _ownedClient = null;
    // Drop in-memory document data.
    _bytes = null;
    super.dispose();
  }

  void _teardownPdf() {
    _pdfController?.dispose();
    _pdfController = null;
    final pdfx.PdfDocument? doc = _pdfDocument;
    _pdfDocument = null;
    // Best-effort close; ignore races with an in-flight open.
    unawaited(doc?.close().catchError((_) {}));
  }

  http.Client get _client {
    final http.Client? injected = widget.httpClient;
    if (injected != null) return injected;
    return _ownedClient ??= http.Client();
  }

  String get _displayName {
    final String? name = widget.filename?.trim();
    if (name != null && name.isNotEmpty) return name;
    return widget.title;
  }

  Future<void> _load() async {
    final int generation = ++_loadGeneration;
    _teardownPdf();
    setState(() {
      _loading = true;
      _error = null;
      _kind = null;
      _bytes = null;
      _pdfPages = 0;
      _pdfPage = 1;
    });

    try {
      final Uint8List bytes = await _obtainBytes();
      if (!mounted || generation != _loadGeneration) return;

      final _KycDocKind kind = _detectKind(bytes);

      if (kind == _KycDocKind.pdf) {
        try {
          await _openPdf(bytes, generation);
        } catch (_) {
          throw const KycDocumentException(
            KycDocumentErrorKind.unreadable,
            'This document could not be displayed.',
          );
        }
        if (!mounted || generation != _loadGeneration) return;
      }

      setState(() {
        _bytes = bytes;
        _kind = kind;
        _loading = false;
      });
    } on KycDocumentException catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = error;
        _kind = null;
        _bytes = null;
      });
    } on api_error.ApiException catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = KycDocumentException(
          KycDocumentErrorKind.inaccessible,
          error.message.isNotEmpty
              ? error.message
              : _tr('Could not open the document.'),
        );
        _kind = null;
        _bytes = null;
      });
    } on backend.ApiException catch (error) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = KycDocumentException(
          KycDocumentErrorKind.inaccessible,
          error.message.isNotEmpty
              ? error.message
              : _tr('Could not open the document.'),
        );
        _kind = null;
        _bytes = null;
      });
    } on TimeoutException {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = KycDocumentException(
          KycDocumentErrorKind.timeout,
          _tr('Timed out loading the document. Please try again.'),
        );
        _kind = null;
        _bytes = null;
      });
    } catch (_) {
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _loading = false;
        _error = KycDocumentException(
          KycDocumentErrorKind.inaccessible,
          _tr('Could not open the document. Please try again.'),
        );
        _kind = null;
        _bytes = null;
      });
    }
  }

  /// Resolves and downloads the raw document bytes entirely in memory.
  Future<Uint8List> _obtainBytes() async {
    final Uint8List? local = widget.localBytes;
    if (local != null && local.isNotEmpty) return Uint8List.fromList(local);

    // Resolve a short-lived signed URL for the private document.
    String? url = widget.signedUrl?.trim();
    if (url == null || url.isEmpty) {
      final String? id = widget.documentId?.trim();
      final KycRepository? repository = widget.repository;
      if (id == null || id.isEmpty) {
        throw const KycDocumentException(
          KycDocumentErrorKind.missing,
          'Document file is missing from storage. Please contact support or re-upload.',
        );
      }
      if (repository == null) {
        throw const KycDocumentException(
          KycDocumentErrorKind.inaccessible,
          'Could not open the document. Please try again.',
        );
      }
      try {
        url = (await repository.viewUrl(id))?.trim();
      } on api_error.ApiException catch (e) {
        final msg = e.message.trim();
        final lower = msg.toLowerCase();
        final bool missing = lower.contains('missing') || lower.contains('not found');
        throw KycDocumentException(
          missing ? KycDocumentErrorKind.missing : KycDocumentErrorKind.inaccessible,
          msg.isEmpty ? 'Could not open the document. Please try again.' : msg,
        );
      }
    }
    if (url == null || url.isEmpty) {
      throw const KycDocumentException(
        KycDocumentErrorKind.missing,
        'Document file is missing from storage. Please contact support or re-upload.',
      );
    }

    final Uri uri = _secureUri(url);
    final http.Response response;
    try {
      response = await _client
          .get(uri, headers: const <String, String>{'Accept': '*/*'})
          .timeout(widget.timeout);
    } on TimeoutException {
      rethrow;
    } catch (_) {
      throw const KycDocumentException(
        KycDocumentErrorKind.inaccessible,
        'Unable to load image. Please check your internet connection.',
      );
    }

    if (response.statusCode == 404) {
      throw const KycDocumentException(
        KycDocumentErrorKind.missing,
        'Document file is missing from storage. Please contact support or re-upload.',
      );
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw const KycDocumentException(
        KycDocumentErrorKind.inaccessible,
        'You do not have permission to view this document.',
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw KycDocumentException(
        KycDocumentErrorKind.inaccessible,
        'Could not open the document (HTTP ${response.statusCode}).',
      );
    }
    if (response.bodyBytes.isEmpty) {
      throw const KycDocumentException(
        KycDocumentErrorKind.missing,
        'This document is empty.',
      );
    }
    return Uint8List.fromList(response.bodyBytes);
  }

  /// Only `https` URLs are fetched (plus `http` loopback for local dev).
  Uri _secureUri(String url) {
    final Uri? uri = Uri.tryParse(url);
    if (uri == null || !uri.hasScheme || !uri.hasAuthority) {
      throw const KycDocumentException(
        KycDocumentErrorKind.inaccessible,
        'Could not open the document.',
      );
    }
    final bool https = uri.scheme == 'https';
    final bool localHttp =
        uri.scheme == 'http' &&
        (uri.host == 'localhost' || uri.host == '127.0.0.1');
    if (!https && !localHttp) {
      throw const KycDocumentException(
        KycDocumentErrorKind.inaccessible,
        'Could not open the document.',
      );
    }
    return uri;
  }

  Future<void> _openPdf(Uint8List bytes, int generation) async {
    // Open first so a corrupt PDF is routed to the error state, not a blank
    // page; the controller reuses an already-opened document.
    final pdfx.PdfDocument document = await pdfx.PdfDocument.openData(
      Uint8List.fromList(bytes),
    );
    if (!mounted || generation != _loadGeneration) {
      unawaited(document.close().catchError((_) {}));
      return;
    }
    _teardownPdf();
    _pdfDocument = document;
    _pdfPages = document.pagesCount;
    _pdfController = pdfx.PdfController(
      document: Future<pdfx.PdfDocument>.value(document),
    );
  }

  _KycDocKind _detectKind(Uint8List bytes) {
    if (_isPdf(bytes)) return _KycDocKind.pdf;
    return _KycDocKind.image;
  }

  bool _isPdf(Uint8List bytes) {
    final String name = _displayName.toLowerCase();
    if (name.endsWith('.pdf')) return true;
    // %PDF- magic header.
    if (bytes.length >= 4 &&
        bytes[0] == 0x25 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x44 &&
        bytes[3] == 0x46) {
      return true;
    }
    return false;
  }

  String _tr(String key) => AppStrings.trOf(context, key);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        automaticallyImplyLeading: false,
        title: Text(
          AppStrings.trOf(context, widget.title),
          style: AppTextStyles.title.copyWith(color: Colors.white),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: <Widget>[
          IconButton(
            tooltip: AppStrings.trOf(context, 'Close'),
            icon: const Icon(Icons.close),
            onPressed: () => Navigator.of(context).maybePop(),
          ),
        ],
      ),
      body: SafeArea(child: _body(context)),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const CircularProgressIndicator(color: Colors.white),
            const SizedBox(height: 16),
            Text(
              AppStrings.trOf(context, 'Loading document…'),
              style: const TextStyle(color: Colors.white70),
            ),
          ],
        ),
      );
    }

    final KycDocumentException? error = _error;
    if (error != null) {
      return _errorView(context, error);
    }

    final Uint8List? bytes = _bytes;
    if (bytes == null || _kind == null) {
      return _errorView(
        context,
        const KycDocumentException(
          KycDocumentErrorKind.inaccessible,
          'Unable to load document. Please try again.',
        ),
      );
    }

    final Widget content = _kind == _KycDocKind.pdf
        ? _pdfView(context)
        : _imageView(context, bytes);

    return Column(
      children: <Widget>[
        Expanded(child: content),
        if (_kind == _KycDocKind.pdf && _pdfPages > 0)
          _pdfFooter(context),
        _secureFooter(context),
      ],
    );
  }

  Widget _pdfView(BuildContext context) {
    final pdfx.PdfController? controller = _pdfController;
    if (controller == null) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    return pdfx.PdfView(
      controller: controller,
      backgroundDecoration: const BoxDecoration(color: Colors.black),
      onPageChanged: (int page) {
        if (mounted) setState(() => _pdfPage = page);
      },
      onDocumentError: (Object error) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = const KycDocumentException(
            KycDocumentErrorKind.unreadable,
            'This document could not be displayed.',
          );
          _kind = null;
        });
      },
    );
  }

  Widget _imageView(BuildContext context, Uint8List bytes) {
    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 5,
      child: Center(
        child: Image.memory(
          bytes,
          fit: BoxFit.contain,
          gaplessPlayback: true,
          errorBuilder: (BuildContext context, Object error, StackTrace? st) {
            return const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'This image could not be displayed.',
                style: TextStyle(color: Colors.white70),
                textAlign: TextAlign.center,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _pdfFooter(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        '$_pdfPage / $_pdfPages',
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      ),
    );
  }

  Widget _secureFooter(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          const Icon(Icons.lock_outline, size: 14, color: Colors.white54),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              _displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorView(BuildContext context, KycDocumentException error) {
    final ({IconData icon, Color color}) look = switch (error.kind) {
      KycDocumentErrorKind.missing => (
        icon: Icons.description_outlined,
        color: Colors.white70,
      ),
      KycDocumentErrorKind.inaccessible => (
        icon: Icons.lock_outline,
        color: AppColors.attentionRed,
      ),
      KycDocumentErrorKind.timeout => (
        icon: Icons.timer_off_outlined,
        color: AppColors.attentionRed,
      ),
      KycDocumentErrorKind.unreadable => (
        icon: Icons.broken_image_outlined,
        color: AppColors.attentionRed,
      ),
      KycDocumentErrorKind.unsupported => (
        icon: Icons.file_present_outlined,
        color: AppColors.attentionRed,
      ),
    };
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(look.icon, size: 48, color: look.color),
            const SizedBox(height: 16),
            Text(
              AppStrings.trOf(context, error.message),
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
            const SizedBox(height: 20),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                OutlinedButton.icon(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close, color: Colors.white),
                  label: Text(
                    AppStrings.trOf(context, 'Close'),
                    style: const TextStyle(color: Colors.white),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton.icon(
                  onPressed: _load,
                  icon: const Icon(Icons.refresh),
                  label: Text(AppStrings.trOf(context, 'Retry')),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

