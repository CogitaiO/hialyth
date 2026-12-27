import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nekaido_pre/data/services/metadata_sanitizer.dart';
import 'package:nekaido_pre/data/services/shikimori_service.dart';

void main() {
  group('MetadataSanitizer.cleanDescription', () {
    test('removes wiki and template links while keeping their prose', () {
      expect(
        MetadataSanitizer.cleanDescription('Автор: [[Миямото]].'),
        'Автор: Миямото.',
      );
      expect(
        MetadataSanitizer.cleanDescription(
          '[[https://example.com|Подробнее]] и [[target|метка]]',
        ),
        'Подробнее и метка',
      );
      expect(
        MetadataSanitizer.cleanDescription('[[outer [[inner]] text]]'),
        'outer inner text',
      );
      expect(
        MetadataSanitizer.cleanDescription('[[файл:cover.jpg|обложка]]'),
        'обложка',
      );
    });

    test('strips paired and nested BBCode without touching punctuation', () {
      expect(
        MetadataSanitizer.cleanDescription(
          '[b]Жирный[/b] [i]курсив[/i] '
          '[url=https://example.com][b]ссылка[/b][/url].',
        ),
        'Жирный курсив ссылка.',
      );
      expect(
        MetadataSanitizer.cleanDescription(
          '[url=https://a.example]внешняя '
          '[url=https://b.example]внутренняя[/url][/url]',
        ),
        'внешняя внутренняя',
      );
      expect(
        MetadataSanitizer.cleanDescription(
          'Цитата [1], сноска (2) — «кавычки»… [b]акцент![/b]',
        ),
        'Цитата [1], сноска (2) — «кавычки»… акцент!',
      );
    });

    test('preserves Cyrillic, Japanese, emoji and paragraphs', () {
      const text = 'Первый абзац.\n\n日本語の文章 🎉\nТретья строка.';
      expect(MetadataSanitizer.cleanDescription(text), text);
      expect(
        MetadataSanitizer.cleanDescription('  [b]A[/b]\r\n\r\nB  '),
        'A\n\nB',
      );
    });

    test('decodes common entities and numeric references', () {
      expect(
        MetadataSanitizer.cleanDescription(
          'A&nbsp;B &amp; C &quot;quoted&quot; &#39;x&#39; '
          '&lt;tag&gt; &#x41;',
        ),
        'A B & C "quoted" \'x\' <tag> A',
      );
    });

    test('strips HTML breaks and inline formatting tags idempotently', () {
      const raw = 'First paragraph.<br><br/><i>Italic</i> and <b>Bold</b>.';
      final once = MetadataSanitizer.cleanDescription(raw);
      expect(once, 'First paragraph.\n\nItalic and Bold.');
      expect(MetadataSanitizer.cleanDescription(once), once);
    });

    test('is idempotent and keeps empty descriptions empty', () {
      const raw =
          '[b]Описание[/b]\n[[Миямото]] &amp; друг\n\n[url=/x]ссылка[/url]';
      final once = MetadataSanitizer.cleanDescription(raw);
      final twice = MetadataSanitizer.cleanDescription(once);
      expect(once, 'Описание\nМиямото & друг\n\nссылка');
      expect(twice, once);
      expect(MetadataSanitizer.cleanDescription(''), '');
      expect(MetadataSanitizer.cleanDescription('   \n\t '), '');
      expect(
        MetadataSanitizer.cleanDescription('[[unpaired and ]] stray'),
        'unpaired and stray',
      );
      expect(MetadataSanitizer.cleanDescription('cut [[ stray'), 'cut  stray');
    });
  });

  test('ShikimoriService sanitizes imported descriptions', () async {
    final client = MockClient((request) async {
      if (request.url.path == '/api/animes') {
        return http.Response(
          jsonEncode([
            {'id': 42, 'name': 'Test'},
          ]),
          200,
        );
      }
      if (request.url.path == '/api/animes/42') {
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'id': 42,
              'name': 'Test',
              'image': {'original': '/images/42.jpg'},
              'description':
                  '[b]Описание[/b]\n[[Миямото]] &amp; 日本語 🎉\n'
                  '[url=https://example.com]ссылка[/url]',
            }),
          ),
          200,
        );
      }
      return http.Response('not found', 404);
    });

    final result = await ShikimoriService(client: client)
        .fetchAnimeDetails('Test');
    expect(result, isNotNull);
    expect(result!.description, 'Описание\nМиямото & 日本語 🎉\nссылка');
    expect(result.description, isNot(contains('[[')));
    expect(result.description, isNot(contains('[b]')));
    expect(result.coverUrl, 'https://shikimori.one/images/42.jpg');
    expect(result.malId, 42);
    expect(result.externalId, '42');
  });
}
