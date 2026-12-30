import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekaido_pre/data/services/metadata_source.dart';
import 'package:nekaido_pre/data/services/metadata_sources.dart';
import 'package:nekaido_pre/data/services/shikimori_service.dart';

http.Response _json(Object body) =>
    http.Response.bytes(utf8.encode(jsonEncode(body)), 200);

void main() {
  test('unknown preference falls back but saved IDs never change site', () {
    final registry = builtInMetadataSources(
      MockClient((_) async => fail('unexpected request')),
    );
    expect(registry.sources.map((s) => s.id), [
      'shikimori',
      'anilist',
      'jikan',
    ]);
    expect(registry.resolve('unknown').id, 'shikimori');
    expect(registry.byId('unknown'), isNull);
    expect(registry.resolve('jikan'), same(registry.byId('jikan')));
    expect(
      () => MetadataRegistry(registry.fallback, [registry.fallback]),
      throwsArgumentError,
    );
  });

  for (final kind in MetadataKind.values) {
    test(
      'AniList ${kind.name}: variables, external ID and optional MAL ID',
      () async {
        const query = 'Ночь "月" & Day';
        final item = {
          'id': 112,
          'idMal': kind == MetadataKind.anime ? null : 12,
          'title': {'romaji': 'Night', 'native': '月'},
          'genres': [' Drama ', 'Drama', 'Action'],
          'description': '[b]Night[/b] &amp; Day',
          'averageScore': 81,
        };
        final source = AniListSource(
          MockClient((request) async {
            expect(request.method, 'POST');
            expect(request.url.host, 'graphql.anilist.co');
            final body = jsonDecode(request.body);
            final variables = body['variables'];
            expect(variables['type'], kind.name.toUpperCase());
            expect(body['query'], isNot(contains(query)));
            if (variables['search'] != null) {
              expect(variables['search'], query);
              return _json({
                'data': {
                  'Page': {
                    'media': [item],
                  },
                },
              });
            }
            expect(variables['id'], 112);
            return _json({
              'data': {'Media': item},
            });
          }),
        );
        final result = (await source.search(kind, query)).single;
        expect(result.alternativeTitles, ['月']);
        final details = (await source.fetchDetails(kind, result.externalId))!;
        expect(details.externalId, '112');
        expect(details.malId, item['idMal']);
        expect(details.description, 'Night & Day');
        expect(details.genres, ['Drama', 'Action']);
        expect(details.score, 8.1);
      },
    );

    test(
      'Jikan ${kind.name}: v4 routes, UTF-8 titles and raw genres',
      () async {
        final item = {
          'mal_id': 9,
          'title': '夜',
          'title_english': 'Night',
          'genres': [
            {'name': 'Sci-Fi'},
          ],
          'authors': [
            {'name': 'Author'},
          ],
          'published': {
            'prop': {
              'from': {'year': 2001},
            },
          },
        };
        final source = JikanSource(
          MockClient((request) async {
            expect(request.method, 'GET');
            expect(request.url.host, 'api.jikan.moe');
            if (request.url.path == '/v4/${kind.name}') {
              expect(request.url.queryParameters['q'], '夜 & Day');
              return _json({
                'data': [item],
              });
            }
            expect(request.url.path, '/v4/${kind.name}/9');
            return _json({'data': item});
          }),
        );
        final result = (await source.search(kind, '夜 & Day')).single;
        final details = (await source.fetchDetails(kind, result.externalId))!;
        expect(details.malId, 9);
        expect(details.source, 'jikan');
        expect(details.title, '夜');
        expect(details.year, 2001);
        expect(details.author, 'Author');
        expect(details.genres, ['Sci-Fi']);
      },
    );

    test('Shikimori ${kind.name}: source and MAL IDs match', () async {
      final item = {
        'id': 22,
        'name': 'Series',
        'genres': [
          {'name': 'Adventure'},
        ],
      };
      final source = ShikimoriService(
        client: MockClient((request) async {
          if (request.url.path == '/api/${kind.name}s') return _json([item]);
          expect(request.url.path, '/api/${kind.name}s/22');
          return _json(item);
        }),
      );
      final candidate = (await source.search(kind, 'Series')).single;
      final details = (await source.fetchDetails(kind, candidate.externalId))!;
      expect(details.malId, 22);
      expect(details.genres, ['Adventure']);
    });
  }

  test(
    'never bind a mismatched response or an incomplete GraphQL result',
    () async {
      final jikan = JikanSource(
        MockClient(
          (_) async => _json({
            'data': {'mal_id': 43, 'title': 'Other', 'genres': []},
          }),
        ),
      );
      expect(await jikan.fetchDetails(MetadataKind.anime, '42'), isNull);
      final anilist = AniListSource(
        MockClient(
          (_) async => _json({
            'errors': [{}],
            'data': {},
          }),
        ),
      );
      await expectLater(
        anilist.search(MetadataKind.manga, 'Test'),
        throwsFormatException,
      );
    },
  );

  test('HTTP rate limit preserves retry delay', () async {
    final client = MockClient(
      (_) async => http.Response('', 429, headers: {'retry-after': '13'}),
    );
    for (final source in <MetadataSource>[
      ShikimoriService(client: client),
      AniListSource(client),
      JikanSource(client),
    ]) {
      await expectLater(
        source.search(MetadataKind.anime, 'Test'),
        throwsA(
          isA<MetadataRateLimit>().having(
            (e) => e.delay,
            'delay',
            const Duration(seconds: 13),
          ),
        ),
      );
    }
  });
}
