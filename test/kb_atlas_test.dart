import 'dart:io';

import 'package:dream_archive/data/kb_database.dart';
import 'package:dream_archive/data/kb_importer.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late KbDatabase kb;
  setUpAll(() async {
    kb = await KbDatabase.openMemory();
    final snapshot = File('assets/kb/kb_snapshot.json').readAsStringSync();
    final result = await KbImporter(kb).importFromJson(snapshot);
    expect(result.ok, isTrue, reason: result.error);
  });
  tearDownAll(() async {
    await kb.close();
  });
  test('新版可定位的资料保留来源、摘句、使用范围和提问边界', () async {
    final rows = await kb.search('', limit: 800);
    final added = rows
        .map((h) => h.card)
        .where((c) => c.id.startsWith('e60_'))
        .toList();
    expect(added, hasLength(30));
    for (final c in added) {
      expect(c.canSupportAiClaim, true);
      expect(c.evidences.single.canonicalUrl, startsWith('https://'));
      expect(c.evidences.single.quote, isNotEmpty);
      expect(c.evidences.single.locator, isNotEmpty);
      expect(c.limits, isNotEmpty);
    }
    final direct = rows.where((h) => h.card.canSupportAiClaim);
    expect(direct, hasLength(70));
    expect(direct.map((h) => h.card.conceptId).toSet(), hasLength(59));
    for (final h in direct) {
      expect(
        h.card.evidences.any(
          (e) => e.role == 'support' && (e.quote ?? '').trim().isNotEmpty,
        ),
        true,
        reason: h.card.id,
      );
    }
  });
  test('七个主题都可以独立浏览，每个词条有唯一情境解读、两种情境、回想问题和连边', () async {
    const expected = {
      'image': 48,
      'action': 16,
      'role': 16,
      'place': 24,
      'sensation': 14,
      'emotion': 14,
      'plot': 28,
    };
    final content = <String>{};
    for (final e in expected.entries) {
      final guides = await kb.search(
        '',
        kind: 'guide',
        topic: e.key,
        limit: 500,
      );
      expect(guides.length, e.value);
      expect(guides.map((h) => h.card.conceptId).toSet().length, e.value);
      for (final h in guides) {
        final c = h.card;
        expect(
          c.statement.split('。').length,
          greaterThanOrEqualTo(3),
          reason: c.id,
        );
        expect(c.applies, endsWith('？'));
        expect(content.add(c.statement), isTrue);
        expect(c.canSupportAiClaim, isFalse);
      }
    }
    expect(
      await kb.query(
        'SELECT id FROM kb_concepts k WHERE NOT EXISTS (SELECT 1 FROM kb_edges e WHERE k.id IN (e.from_id,e.to_id))',
      ),
      isEmpty,
    );
    expect(await kb.search('', kind: 'practice', limit: 1000), hasLength(51));
  });
  test('核对新增导读的出处、分类、证据等级与书名检索', () async {
    final all = (await kb.search(
      '',
      limit: 500,
    )).map((e) => e.card).where((c) => c.id.startsWith('reading_')).toList();
    expect(all.length, 60);
    final poems = (await kb.search(
      '',
      kind: 'religion_lit',
      limit: 400,
    )).where((e) => e.card.id.startsWith('verse_'));
    expect(poems.length, 12);
    for (final p in poems) {
      expect(p.card.canSupportAiClaim, isTrue);
      expect(p.card.evidences.single.quote, isNotEmpty);
      expect(p.card.evidences.single.locator, isNotEmpty);
    }
    for (final c in all) {
      expect(c.evidences.single.canonicalUrl, startsWith('https://'));
      expect(c.evidences.single.locator, isNotEmpty);
      expect(c.canSupportAiClaim, isFalse);
    }
    for (final item in {
      'P.3908': 'reading_dun_nightmare',
      'Or 14221': 'reading_or_book',
      '2,15': 'reading_egys_snake',
      '30319507': 'reading_30319507_teeth',
      '双鱼座': 'reading_pt_fish',
      '托勒密': 'reading_pt_road',
      '六梦': 'reading_zhou_fear',
    }.entries) {
      final ids = (await kb.search(item.key)).map((e) => e.card.id);
      expect(ids, contains(item.value), reason: item.key);
    }
    expect(await kb.search('', kind: 'astrology', limit: 40), hasLength(15));
    expect(
      await kb
          .search('水', kind: 'guide', topic: 'image', limit: 1)
          .then((v) => v.single.card.id),
      'guide_water',
    );
  });
  test('长情节先于片段，检索限定字符不代表任意词', () async {
    for (final e in {
      '被追，却不害怕': 'chaseplay',
      '考试迟到但赶上了': 'catchup',
      '考試遲到但趕上了': 'catchup',
      '夢見蛇': 'snake',
      '我被一只狗追着跑，可我完全不害怕': 'chaseplay',
      '考试差点迟到了，幸好我赶上了': 'catchup',
      '我掉进水里': 'immerse',
      '猫': 'cat',
      '我在地铁站台赶火车': 'train',
    }.entries) {
      expect(
        (await kb.search(e.key)).first.card.conceptId,
        e.value,
        reason: e.key,
      );
    }
    for (final name in ['Chester', '敦煌', 'Or 14221', 'P.3908']) {
      final first = (await kb.search(
        name,
        kind: 'dream_book',
        limit: 1,
      )).single.card;
      expect(first.evidenceState, 'description', reason: name);
    }
    expect(await kb.search('%'), isEmpty);
    expect(await kb.search('_'), isEmpty);
  });
  test('100 条离线检索回归用例，前五张卡命中目标词条比例至少 85%', () async {
    const examples = """water 水
snake 蛇
teeth 满嘴牙齿脱落了
train 地铁站台上赶火车
door 我想敲门
stairs 一直在爬樓梯
lift 電梯停不下來
mirror 鏡子裡的倒影比我慢一拍
cat 我梦见一只猫
dog 黑狗跟着我
fish 魚缸破了
whale 深蓝色的鲸鱼跃出海面
lighthouse 海边的灯塔灭了
clock 我手表一直转
phone 怎么打开手机呢
bird 飞鸟落在屋顶
butterfly 夢蝶
money 錢包不見了
shoes 我不小心丢鞋了
camera 拍照但看不清
flying 我突然飞起来了
lost 迷路
swim 在河里游泳
climb 爬山到一半
chase 有人在追我
running 怎么跑也跑不动
hide 想躲起来
rescue 我跳进河里救人
hug 拥抱了好久
cry 突然放声大哭
dance 在跳舞
clean 打扫屋子
stranger 陌生男人
family 亲戚来家里了
mother 我媽媽來看我
father 爸爸
grand 母亲和外婆
child 一群小朋友
teacher 遇见导师
classmate 和老同学聚会
friend 我以前的好朋友
partner 女朋友
ex 昨晚梦到前任
boss 又碰见老板了
double 有人长得和我一样
guide 一个向导给我指路
house 旧房子里有光
forest 路过一片竹林
bridge 走过一座独木桥
ocean 梦到了大海
school 终于又回到学校
dorm 原来的寝室
office 在公司的会议室
toilet 找不到厕所
hospital 在医院等人
station 车站空无一人
airport 到登机口
river 小溪
library 圖書館
stage 登台演出
falling 我從高處掉下來
float 身体在空中飘浮
paralysis 睡覺遇到鬼壓床
dark 突然停电了
voice 我想喊但喊不出声
smell 我闻到了香味
taste 口中有苦味
touch 手心发烫
color 天空变成紫色
breath 在水下呼吸
joy 我在梦里好开心
alone 感觉很孤独
fear 被吓醒了
sadness 心里好难过
shame 好丢脸
anger 无缘无故很生气
guilt 内疚
calm 很平静
anxiety 焦虑
relief 鬆了一口氣
exam 做梦又回去高考了
late 我上班迟到
chaseplay 被追，却不害怕
catchup 考試遲到但趕上了
immerse 掉进水里
wake 明明醒了又醒
lucid 我知道自己在做梦
loop 总是反复做同一个梦
nightmare 噩夢
loss 梦见去世的奶奶
transform 我变成一只鸟
offline 手机没信号
moving 正在搬家
wedding 参加婚礼
quarrel 和父母吵架
flood 發洪水
quake 地震了
pregnancy 怀孕了
missed 没赶上火车
invisible 变成透明人""";
    final queries = examples.trim().split('\n');
    expect(queries.length, 100);
    final misses = <String>[];
    int first = 0;
    for (final row in queries) {
      final sample = row.trim().split(' ');
      final ids = (await kb.search(
        sample[1],
        limit: 5,
      )).map((v) => v.card.conceptId);
      if (ids.firstOrNull == sample.first) first++;
      if (!ids.contains(sample.first)) misses.add(row);
    }
    // ignore: avoid_print
    print(
      'Atlas local regression: top 1 $first/100, top 5 ${100 - misses.length}/100. Misses: $misses',
    );
    expect(misses.length, lessThanOrEqualTo(15), reason: misses.join(', '));
  });
}
