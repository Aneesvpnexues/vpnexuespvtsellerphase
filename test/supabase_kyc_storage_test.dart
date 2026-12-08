import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:seller_app/data/api_error.dart';
import 'package:seller_app/data/supabase_kyc_storage.dart';

SupabaseKycStorage storage(
  http.Client client, {
  String url = 'https://proj.supabase.co',
}) {
  return SupabaseKycStorage(
    client: client,
    supabaseUrl: url,
    anonKey: 'anon-key',
    bucket: 'kyc-documents',
  );
}

void main() {
  group('SupabaseKycStorage.signedUrl (BUG-020)', () {
    test(
      'builds a full URL from Supabase `signedURL` `/object/sign/...` '
      'WITH the /storage/v1 prefix (was 404)',
      () async {
        http.Request? seen;
        final MockClient client = MockClient((http.Request req) async {
          seen = req;
          return http.Response(
            jsonEncode(<String, dynamic>{
              'signedURL':
                  '/object/sign/kyc-documents/uid/aadhaar_1.jpg?token=tok',
            }),
            200,
          );
        });

        final String? url = await storage(client).signedUrl(
          'uid/aadhaar_1.jpg',
        );

        expect(
          url,
          'https://proj.supabase.co/storage/v1/object/sign/'
          'kyc-documents/uid/aadhaar_1.jpg?token=tok',
        );
        // Request itself targets the correct sign endpoint...
        expect(
          seen!.url.toString(),
          'https://proj.supabase.co/storage/v1/object/sign/'
          'kyc-documents/uid/aadhaar_1.jpg',
        );
        // ...with a short-lived expiry, not 1 hour.
        final Map<String, dynamic> body =
            jsonDecode(seen!.body) as Map<String, dynamic>;
        expect(body['expiresIn'], 300);
      },
    );

    test('does not double-prefix an already `/storage/v1` signedURL', () async {
      final MockClient client = MockClient(
        (http.Request req) async => http.Response(
          jsonEncode(<String, dynamic>{
            'signedURL': '/storage/v1/object/sign/kyc-documents/x.jpg?token=t',
          }),
          200,
        ),
      );
      final String? url = await storage(client).signedUrl('uid/x.jpg');
      expect(
        url,
        'https://proj.supabase.co/storage/v1/object/sign/'
        'kyc-documents/x.jpg?token=t',
      );
      expect(url, isNot(contains('storage/v1/storage/v1')));
    });

    test('passes through an absolute signed URL', () async {
      final MockClient client = MockClient(
        (http.Request req) async => http.Response(
          jsonEncode(<String, dynamic>{
            'signedUrl': 'https://cdn.example.com/signed?token=t',
          }),
          200,
        ),
      );
      expect(
        await storage(client).signedUrl('uid/x.jpg'),
        'https://cdn.example.com/signed?token=t',
      );
    });

    test('accepts signedURL / signedUrl / url keys', () async {
      for (final String key in <String>['signedURL', 'signedUrl', 'url']) {
        final MockClient client = MockClient(
          (http.Request req) async => http.Response(
            jsonEncode(<String, dynamic>{key: '/object/sign/b/x?token=t'}),
            200,
          ),
        );
        expect(
          await storage(client).signedUrl('uid/x'),
          contains('/storage/v1/object/sign/b/x?token=t'),
          reason: key,
        );
      }
    });

    test('URL-encodes each object segment', () async {
      http.Request? seen;
      final MockClient client = MockClient((http.Request req) async {
        seen = req;
        return http.Response(
          jsonEncode(<String, dynamic>{'signedURL': '/object/sign/b/x'}),
          200,
        );
      });
      await storage(client).signedUrl('uid with space/a b.jpg');
      expect(seen!.url.toString(), contains('uid%20with%20space'));
      expect(seen!.url.toString(), contains('a%20b.jpg'));
    });

    test('returns null on 404 (document missing)', () async {
      final MockClient client = MockClient(
        (http.Request req) async => http.Response('Not found', 404),
      );
      expect(await storage(client).signedUrl('uid/gone.jpg'), isNull);
    });

    test('returns null on empty body', () async {
      final MockClient client = MockClient(
        (http.Request req) async => http.Response('{}', 200),
      );
      expect(await storage(client).signedUrl('uid/x'), isNull);
    });

    test('throws on permission error (401/403), not a silent null', () async {
      for (final int code in <int>[401, 403]) {
        final MockClient client = MockClient(
          (http.Request req) async => http.Response('denied', code),
        );
        expect(
          () => storage(client).signedUrl('uid/x'),
          throwsA(isA<ApiException>()),
          reason: 'status $code',
        );
      }
    });

    test('throws on server error (500)', () async {
      final MockClient client = MockClient(
        (http.Request req) async => http.Response('boom', 500),
      );
      expect(
        () => storage(client).signedUrl('uid/x'),
        throwsA(isA<ApiException>()),
      );
    });

    test('throws when storage cannot be reached', () async {
      final MockClient client = MockClient(
        (http.Request req) async => throw http.ClientException('offline'),
      );
      expect(
        () => storage(client).signedUrl('uid/x'),
        throwsA(isA<ApiException>()),
      );
    });

    test('rejects unsafe object paths (traversal / absolute / URL / empty)',
        () async {
      final MockClient client = MockClient(
        (http.Request req) async => http.Response(
          jsonEncode(<String, dynamic>{'signedURL': '/object/sign/b/x'}),
          200,
        ),
      );
      final SupabaseKycStorage s = storage(client);
      expect(await s.signedUrl(''), isNull);
      expect(await s.signedUrl('   '), isNull);
      expect(await s.signedUrl('/etc/passwd'), isNull);
      expect(await s.signedUrl('uid/../other/x.jpg'), isNull);
      expect(await s.signedUrl('uid/..'), isNull);
      expect(await s.signedUrl('uid//x.jpg'), isNull);
      expect(await s.signedUrl('uid\\x.jpg'), isNull);
      expect(await s.signedUrl('https://evil.example/x.jpg'), isNull);
      // A stray query on a safe object key is stripped, then signed safely.
      expect(await s.signedUrl('uid/x.jpg?token=forge'), isNot(isNull));
    });

    test('not configured returns null', () async {
      final SupabaseKycStorage s = SupabaseKycStorage(
        client: MockClient((http.Request req) async => http.Response('', 200)),
        supabaseUrl: '',
        anonKey: '',
      );
      expect(await s.signedUrl('uid/x.jpg'), isNull);
    });
  });

  group('SupabaseKycStorage.findObject', () {
    test('returns the newest matching object in the owner folder', () async {
      http.Request? seen;
      final MockClient client = MockClient((http.Request req) async {
        seen = req;
        return http.Response(
          jsonEncode(<Object?>[
            <String, dynamic>{'name': 'pan_1700000000000_abc.jpg'},
            <String, dynamic>{'name': 'aadhaar_1700000000000_zzz.jpg'},
          ]),
          200,
        );
      });

      final String? path = await storage(client).findObject(
        ownerId: 'tnUqH',
        prefix: 'aadhaar_',
      );

      expect(path, 'tnUqH/aadhaar_1700000000000_zzz.jpg');
      expect(seen!.url.path, '/storage/v1/object/list/kyc-documents');
      final Map<String, dynamic> body =
          jsonDecode(seen!.body) as Map<String, dynamic>;
      expect(body['prefix'], 'tnUqH');
    });

    test('returns null when no object matches the slot prefix', () async {
      final MockClient client = MockClient(
        (http.Request req) async => http.Response(
          jsonEncode(<Object?>[
            <String, dynamic>{'name': 'pan_1.jpg'},
          ]),
          200,
        ),
      );
      expect(
        await storage(client).findObject(
          ownerId: 'tnUqH',
          prefix: 'aadhaar_',
        ),
        isNull,
      );
    });

    test('returns null when the list request fails', () async {
      final MockClient client = MockClient(
        (http.Request req) async => http.Response('nope', 500),
      );
      expect(
        await storage(client).findObject(
          ownerId: 'tnUqH',
          prefix: 'aadhaar_',
        ),
        isNull,
      );
    });
  });
}
