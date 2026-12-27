import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekaido_pre/core/diagnostics/event_projection.dart';
import 'package:nekaido_pre/data/services/aniskip_service.dart';
import 'package:nekaido_pre/data/services/metadata_request.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/data/services/shikimori_service.dart';

Matcher failsWith(MetadataReason reason) =>
    throwsA(isA<MetadataFailure>().having((e) => e.reason, 'reason', reason));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const kind = MetadataKind.anime;

  test('rate limit accepts an HTTP date or uses a bounded default', () {
    for (final header in [
      'invalid',
      HttpDate.format(DateTime.now().toUtc().add(const Duration(minutes: 2))),
    ]) {
      expect(
        () => checkMetadataResponse(
          http.Response('', 429, headers: {'retry-after': header}),
        ),
        throwsA(
          isA<MetadataRateLimit>().having(
            (e) => e.delay.inSeconds,
            'seconds',
            header == 'invalid' ? equals(60) : inInclusiveRange(118, 120),
          ),
        ),
      );
    }
  });

  test(
    'verified empty, transport, HTTP and malformed success are distinct',
    () async {
      for (final (reply, reason) in [
        (http.Response('[]', 200), null),
        (const SocketException('private'), MetadataReason.offline),
        (http.Response('private', 429), MetadataReason.rateLimited),
        (http.Response('private', 503), MetadataReason.remoteFailure),
        (http.Response('{}', 200), MetadataReason.invalidResponse),
        (http.Response('[{}]', 200), MetadataReason.invalidResponse),
        (http.Response('{', 200), MetadataReason.invalidResponse),
      ]) {
        final source = ShikimoriService(
          client: MockClient((_) async {
            if (reply is http.Response) return reply;
            throw reply;
          }),
        );
        final search = MetadataRequest().search(source, kind, 'Show');
        if (reason == null) {
          expect(await search, isEmpty);
        } else {
          await expectLater(search, failsWith(reason));
        }
      }
    },
  );

  test('automatic binding requires exactly one exact title or alias', () async {
    var fetched = 0;
    for (final names in [
      <String>[],
      ['Show 2'],
      ['Show', 'SHOW'],
      ['Show 2', 'Show'],
    ]) {
      final source = ShikimoriService(
        client: MockClient((request) async {
          if (request.url.path == '/api/animes') {
            return http.Response(
              jsonEncode([
                for (final (index, name) in names.indexed)
                  {'id': index + 1, 'name': name, 'russian': 'Other'},
              ]),
              200,
            );
          }
          fetched++;
          return http.Response('{"id":2,"name":"Show"}', 200);
        }),
      );
      final lookup = source.fetchAnimeDetails('Show');
      if (names.isEmpty) {
        expect(await lookup, isNull);
      } else if (names.last == 'Show') {
        expect((await lookup)?.externalId, '2');
      } else {
        await expectLater(lookup, failsWith(MetadataReason.ambiguous));
      }
    }
    expect(fetched, 1);
  });

  test(
    'cancelled and expired jobs never dispatch, 429 gates the queue',
    () async {
      final gate = Completer<http.Response>();
      final started = Completer<void>();
      var calls = 0;
      final source = PacedMetadataSource(
        ShikimoriService(
          client: MockClient((_) {
            calls++;
            if (!started.isCompleted) started.complete();
            return gate.future;
          }),
        ),
        90,
      );
      final first = MetadataRequest().search(source, kind, 'first');
      await started.future;
      final cancelled = MetadataRequest();
      final abandoned = cancelled.search(source, kind, 'cancel');
      cancelled.cancel();
      await expectLater(abandoned, failsWith(MetadataReason.cancelled));
      final expired = MetadataRequest(budget: const Duration(milliseconds: 10));
      await expectLater(
        expired.search(source, kind, 'expired'),
        failsWith(MetadataReason.timeout),
      );
      final queued = MetadataRequest().search(source, kind, 'queued');
      final checks = Future.wait([
        for (final job in [first, queued])
          expectLater(job, failsWith(MetadataReason.rateLimited)),
      ]);
      gate.complete(http.Response('', 429, headers: {'retry-after': '90'}));
      await checks;
      await expectLater(
        MetadataRequest().search(source, kind, 'again'),
        failsWith(MetadataReason.rateLimited),
      );
      expect(calls, 1);
    },
  );

  test('AniSkip validates replies and coalesces misses without blocking other episodes', () async {
    var calls = 0;
    final service = AniSkipService(
      client: MockClient((request) async {
        calls++;
        return switch (request.url.pathSegments.last) {
          '1' => http.Response('{"found":false}', 404),
          '2' => http.Response(
            '{"found":true,"results":[{"skipType":"op","interval":{"startTime":5,"endTime":2}}]}',
            200,
          ),
          '3' => http.Response(
            '{"found":true,"results":[{"skipType":"op","interval":{"startTime":0,"endTime":90}}]}',
            200,
          ),
          _ => http.Response('', 429),
        };
      }),
    );
    for (var i = 0; i < 2; i++) {
      expect((await service.getSkipTimes(1, 1)).issue, MetadataReason.empty);
    }
    expect(
      (await service.getSkipTimes(1, 2)).issue,
      MetadataReason.invalidResponse,
    );
    expect((await service.getSkipTimes(1, 3)).intervals.single.endTime, 90);
    expect(
      (await service.getSkipTimes(1, 4)).issue,
      MetadataReason.rateLimited,
    );
    expect(
      (await service.getSkipTimes(2, 1)).issue,
      MetadataReason.rateLimited,
    );
    expect(calls, 4);
    final delayed = Completer<http.Response>();
    final slow = AniSkipService(
      client: MockClient((_) => delayed.future),
      timeout: const Duration(milliseconds: 5),
    );
    expect((await slow.getSkipTimes(1, 1)).issue, MetadataReason.timeout);
    delayed.complete(http.Response('{"found":false}', 200));
  });

  test(
    'metadata diagnostics expose only recognized provider, stage and reason',
    () {
      final projected = EventProjection().project([
        for (final data in [
          {
            'provider': 'anilist',
            'stage': 'search',
            'reason': 'rateLimited',
            'title': 'private',
          },
          {
            'provider': 'private',
            'stage': {'uri': 'private'},
            'reason': 'private',
          },
        ])
          {
            'schema': 1,
            'level': 'warning',
            'event': 'metadata.lookup.issue',
            'data': data,
          },
      ]);
      expect(projected.first['data'], {
        'provider': 'anilist',
        'stage': 'search',
        'reason': 'rateLimited',
      });
      expect(jsonEncode(projected), isNot(contains('private')));
    },
  );
}
