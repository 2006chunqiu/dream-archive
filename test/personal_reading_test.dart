import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:dream_archive/ai/client.dart';
import 'package:dream_archive/ai/personal_reading.dart';
import 'package:dream_archive/ai/reading_archive.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/dream_repository.dart';
import 'package:dream_archive/data/kb_database.dart';
import 'package:dream_archive/data/kb_importer.dart';
import 'package:dream_archive/data/lin_yu.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DreamDb db;
  late KbDatabase kb;
  late ReadingArchive archive;
  const cfg = ServiceConfig(
    provider: 'openai-compatible',
    baseUrl: 'https://model.example.test/v1',
    chatModel: 'test',
    embeddingModel: '',
    asrModel: '',
  );
  setUpAll(() async {
    kb = await KbDatabase.openMemory();
    final imported = await KbImporter(kb)
        .importFromJson(File('assets/kb/kb_snapshot.json').readAsStringSync());
    expect(imported.ok, isTrue);
  });
  tearDownAll(() async => kb.close());
  setUp(() async {
    db = await DreamDb.openMemory();
    await LinYu.populate(
      dreams: DreamRepository(db),
      now: DateTime(2026, 12, 12, 10),
    );
    archive = ReadingArchive(db, kb);
  });
  tearDown(() async => db.close());

  test('同夜配对，按既往画像和共享意象检索，旧梦限不同夜晚', () async {
    final p = await archive.load(1);
    expect(p.anchor.name, '海上图书馆');
    expect(p.profileCount, 46);
    expect(p.nights, 46);
    expect(p.items['D0']!.log!.logDate, p.anchor.night);
    expect(p.items['A1']!.body, contains('46 场'));
    final r = ReadingRequest(p, p.recommended);
    expect(r.history.length, 3);
    expect(r.history.map((h) => p.items[h]!.dream!.night).toSet().length, 3);
    expect(r.sources.containsKey('D1'), isFalse);
    for (final h in r.history) {
      final e = p.items[h]!.dream!;
      expect(e.night.compareTo(p.anchor.night), lessThan(0));
      expect(p.items['D${h[1]}']!.log!.logDate, e.night);
    }
    expect(
      p.items.values.where(
        (v) => v.public && v.card!.evidenceState == 'category',
      ),
      isEmpty,
    );
    expect(r.cards.any((e) => e.promptOnly), isTrue);
    expect(r.lenses.any((e) => e.id == 'link'), isTrue);
    expect((await archive.load(1, days: 30)).profileCount, lessThan(46));
    expect((await archive.load(22)).profileCount, lessThan(46));
  });
  test('适配器发送的 JSON 只包含勾选材料，完整返回可追溯的多视角', () async {
    await db.run(
      "UPDATE dreams SET transcript_clean=transcript_clean||' 班长测试名 13800138000' WHERE id=1",
    );
    await db.run(
      "UPDATE people SET display_name='班长测试名' WHERE id=(SELECT min(id) FROM people)",
    );
    final p = await archive.load(1, pinned: 'verse_ocean');
    final req = ReadingRequest(p, {'P1', 'K1', 'A1', 'D0', 'H1', 'D1', 'B1'});
    expect(req.sources['K1']!.card!.id, 'verse_ocean');
    expect(req.prompt(), isNot(contains('班长测试名')));
    expect(req.prompt(), isNot(contains('13800138000')));
    expect(req.prompt(), isNot(contains(p.items['H2']!.dream!.text)));
    final calls = <Map>[];
    final client = AiClient(
      client: MockClient((request) async {
        final wire = jsonDecode(utf8.decode(request.bodyBytes)) as Map;
        calls.add(wire);
        final user = jsonDecode(wire['messages'][1]['content']) as Map;
        if (calls.length == 1) {
          expect(user.keys, unorderedEquals(['P1', 'A1', 'D0', 'H1', 'D1']));
        } else {
          expect((user['材料'] as Map).keys, unorderedEquals(req.sources.keys));
          expect(wire['max_tokens'], 1600);
        }
        return http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'content': calls.length == 1 ? '{"flag":"ok"}' : req.demo(),
                  },
                },
              ],
            }),
          ),
          200,
        );
      }),
    );
    final raw = await PersonalReading(
      archive,
      client,
    ).run(req, cfg: cfg, apiKey: 'test', demo: false, active: () => true);
    expect(calls.length, 2);
    expect(
      req.validate(raw).keys,
      containsAll([
        'story',
        'day',
        'past',
        'contrast',
        'pattern',
        'link',
        'view_K1',
        'ask_B1',
      ]),
    );
    final minimal = ReadingRequest(p, {'P1', 'D1'});
    expect(minimal.sources.keys, ['P1']);
    expect(minimal.prompt(), isNot(contains('图书馆找到一册')));
  });
  test('单场无打点时不塞入别的夜晚与样本，也不发送未经核对的目录', () async {
    await db.run(
      "DELETE FROM pre_sleep_logs WHERE log_date=(SELECT night_date FROM dreams WHERE id=48)",
    );
    final p = await archive.load(48, pinned: 'card_catalog_pelliot_3908_water');
    expect(
      p.items.keys.where(
        (k) => k.startsWith('H') || k.startsWith('D') || k == 'A1',
      ),
      isEmpty,
    );
    expect(
      p.items.values.any((e) => e.card?.id.startsWith('card_catalog') ?? false),
      isFalse,
    );
    await db.run('UPDATE dreams SET is_sample=1 WHERE id=1');
    await expectLater(archive.load(1), throwsA(isA<ReadingIssue>()));
    await db.run("UPDATE dreams SET transcript_clean='噩梦' WHERE id=2");
    await expectLater(archive.load(2), throwsA(isA<ReadingIssue>()));
  });
  test('综合对照同时要求个人材料和核过的原文，拒绝虚构逐字引用和统计', () async {
    final p = await archive.load(1, pinned: 'verse_ocean');
    final req = ReadingRequest(p, {'P1', 'K1', 'H1', 'A1', 'D0', 'B1'});
    expect(
      req.lenses.singleWhere((l) => l.id == 'link').refs,
      unorderedEquals(['P1', 'K1', 'H1', 'A1', 'D0']),
    );
    expect(
      req.lenses.singleWhere((l) => l.id == 'ask_B1').refs,
      contains('D0'),
    );
    final bad = jsonDecode(req.demo());
    bad['link']['text'] = '也许与「一朵并不存在的花」相似。';
    expect(() => req.validate(jsonEncode(bad)), throwsFormatException);
    bad['link']['text'] = '你曾记录了 9999 场梦。';
    expect(() => req.validate(jsonEncode(bad)), throwsFormatException);
    final noCard = ReadingRequest(p, {'P1', 'A1', 'D0', 'B1'});
    expect(
      noCard.lenses.singleWhere((l) => l.id == 'link').refs,
      unorderedEquals(['P1', 'A1', 'D0']),
    );
    expect(noCard.prompt(), isNot(contains('海水的远和梦的长')));
  });
  test('资料卡只能在允许的角度使用，混用编号、链接与断言式问题均拒收', () async {
    final p = await archive.load(1, pinned: 'verse_ocean');
    final req = ReadingRequest(p, p.recommended);
    final x = jsonDecode(req.demo());
    for (final key in ['story', 'ask_B1', 'view_K1']) {
      final before = x[key];
      x[key] = {
        'refs': ['P1', 'K99'],
        'text': '也许和最近一场梦有关？',
      };
      expect(() => req.validate(jsonEncode(x)), throwsFormatException);
      x[key] = before;
    }
    x['ask_B1']['text'] = '这一条代表着好运。';
    expect(() => req.validate(jsonEncode(x)), throwsFormatException);
    expect(
      () => req.validate(req.demo().replaceFirst('把镜头', 'https://example.com')),
      throwsFormatException,
    );
  });
  test('保存重开后校验数据指纹，删改旧梦或打点撤下联动解读', () async {
    for (final target in ['H1', 'D0', 'D1']) {
      final p = await archive.load(1);
      final req = ReadingRequest(p, {'P1', 'H1', 'D0', 'D1'});
      await archive.save(p, req.selected, req.demo());
      final saved = (await archive.saved(1))!;
      expect(saved['fingerprint'], req.fingerprint);
      expect(req.validate(saved['result'] as String), isNotEmpty);
      final source = p.items[target]!;
      if (source.log != null) {
        await db.run(
          "UPDATE pre_sleep_logs SET highlight='新补记', revision=revision+1 WHERE id=?",
          [source.log!.id],
        );
      } else {
        await DreamRepository(db).deleteDream(source.dream!.id);
      }
      expect(await archive.saved(1), isNull);
      await expectLater(
        archive.verify(p, req.selected),
        throwsA(isA<ReadingIssue>()),
      );
    }
  });
  test('分类失败、取消、校验重试和等待期间修改都不会生成越界解读', () async {
    for (final scenario in ['cancel', 'care', 'invalid', 'edit']) {
      final p = await archive.load(1);
      final req = ReadingRequest(p, p.recommended);
      int calls = 0;
      final client = AiClient(
        client: MockClient((request) async {
          calls++;
          if (scenario == 'edit' && calls == 2)
            await db.run("UPDATE dreams SET revision=revision+1 WHERE id=1");
          final text = scenario == 'care'
              ? '{}'
              : calls == 1
              ? '{"flag":"ok"}'
              : scenario == 'edit'
              ? req.demo()
              : '{}';
          return http.Response.bytes(
            utf8.encode(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': text},
                  },
                ],
              }),
            ),
            200,
          );
        }),
      );
      await expectLater(
        PersonalReading(archive, client).run(
          req,
          cfg: cfg,
          apiKey: 'test',
          demo: false,
          active: () => scenario != 'cancel',
        ),
        throwsA(isA<ReadingIssue>()),
      );
      expect(
        calls,
        {'cancel': 0, 'care': 1, 'invalid': 3, 'edit': 2}[scenario],
      );
    }
  });
  test('演示账号所有 48 场都能离线按自己的材料生成并校验', () async {
    final pool = await archive.list(pinned: 'verse_ocean');
    expect(pool, hasLength(48));
    for (final d in pool) {
      final p = await archive.load(d.id);
      final req = ReadingRequest(p, p.recommended);
      final raw = await PersonalReading(
        archive,
        AiClient(client: MockClient((_) async => throw StateError('演示禁止联网'))),
      ).run(req, cfg: cfg, apiKey: null, demo: true, active: () => true);
      expect(req.validate(raw), isNotEmpty, reason: d.name);
    }
  });
}
