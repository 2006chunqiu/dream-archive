import 'package:dream_archive/ai/prompts.dart';
import 'package:dream_archive/ai/safety.dart';
import 'package:dream_archive/ai/redaction.dart';
import 'package:dream_archive/ai/validation.dart';
import 'package:dream_archive/core/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('V-EXTRACT 结构化抽取校验', () {
    const text = '我在旧楼里走，走了很久还是同一层楼梯。楼梯下面站着同学 A，她没有说话。';

    test('V-EXTRACT-3 情绪不在受控枚举内时置空并警告', () {
      final p = ExtractValidator.validate({
        'title': '循环楼梯',
        'summary': '一直在同一层',
        'mood': 'anxious', // 不在枚举里
        'mood_intensity': 4,
        'symbols': [
          {'name': '楼梯', 'kind': 'place', 'quote': '走了很久还是同一层楼梯'},
        ],
        'people': [
          {'alias': '同学 A', 'quote': '楼梯下面站着同学 A'},
        ],
      }, text)!;
      expect(p.mood, isNull);
      expect(p.warnings.any((w) => w.startsWith('V-EXTRACT-3')), isTrue);
    });

    test('V-EXTRACT-6 原话未在材料中出现时丢弃原话并警告', () {
      final p = ExtractValidator.validate({
        'title': '楼梯',
        'symbols': [
          {'name': '楼梯', 'kind': 'place', 'quote': '这句话原文里没有'},
        ],
      }, text)!;
      expect(p.symbols.single.quote, isNull);
      expect(p.warnings.any((w) => w.contains('V-EXTRACT-6')), isTrue);
    });

    test('V-EXTRACT-2 标题过长被截断', () {
      final p = ExtractValidator.validate({
        'title': '一二三四五六七八九十ABCDEFGHIJ',
        'symbols': const [],
      }, text)!;
      expect(p.title!.length, lessThanOrEqualTo(ExtractValidator.maxTitle));
      expect(p.warnings.any((w) => w.contains('V-EXTRACT-2')), isTrue);
    });

    test('V-EXTRACT-5 意象数量有上限与去重', () {
      final names = ['楼梯', '旧楼', '灯', '雨', '猫', '窗', '风', '楼梯'];
      final p = ExtractValidator.validate({
        'symbols': [
          for (final n in names) {'name': n, 'kind': 'object'},
        ],
      }, text)!;
      expect(p.symbols.length, lessThanOrEqualTo(ExtractValidator.maxSymbols));
      expect(p.symbols.map((s) => s.name).toSet().length, p.symbols.length);
    });

    test('结构无效返回 null（symbols 不是数组）', () {
      final p = ExtractValidator.validate({'symbols': '楼梯'}, text);
      expect(p, isNull);
    });

    test('数字与英文 null 被当作空值', () {
      final p = ExtractValidator.validate({
        'title': 'null',
        'mood': 'calm',
        'symbols': [
          {'name': '楼梯', 'kind': 'place'},
        ],
      }, text)!;
      expect(p.title, isNull);
      expect(p.mood, 'calm');
    });
  });

  group('V-OBS 引用校验', () {
    final evidence = [
      EvidenceSpan(
        id: 'E1',
        dreamId: 1,
        revision: 1,
        field: EvidenceField.transcriptClean,
        text: '楼梯下面站着同学 A，她没有说话。',
      ),
      EvidenceSpan(
        id: 'E2',
        dreamId: 2,
        revision: 1,
        field: EvidenceField.transcriptClean,
        text: '楼梯拐角有一盏一直在闪的灯。',
      ),
    ];

    test('有效引用被保留', () {
      final r = ObservationValidator.validate({
        'observations': [
          {
            'text': '两次都出现了楼梯，并伴随沉默或闪烁的细节。',
            'evidence_ids': ['E1', 'E2'],
          },
        ],
      }, evidence);
      expect(r.value.length, 1);
    });

    test('V-OBS-2 伪造编号导致整条观察被丢弃', () {
      final r = ObservationValidator.validate({
        'observations': [
          {
            'text': '楼梯反复出现。',
            'evidence_ids': ['E9'],
          },
        ],
      }, evidence);
      expect(r.value, isEmpty);
      expect(r.dropped.first, contains('V-OBS-2'));
    });

    test('V-OBS-1 无引用的观察被丢弃', () {
      final r = ObservationValidator.validate({
        'observations': [
          {'text': '楼梯反复出现。', 'evidence_ids': <String>[]},
        ],
      }, evidence);
      expect(r.value, isEmpty);
      expect(r.dropped.first, contains('V-OBS-1'));
    });

    test('V-OBS-4 观察中的数字必须来自证据', () {
      final r = ObservationValidator.validate({
        'observations': [
          {
            'text': '楼梯出现了 3 次，说明你在担心某件事。',
            'evidence_ids': ['E1'],
          },
        ],
      }, evidence);
      expect(r.value, isEmpty);
      expect(r.dropped.first, contains('V-OBS-4'));
    });

    test('observations 不是数组时抛出校验错误', () {
      expect(
        () => ObservationValidator.validate({'observations': 'x'}, evidence),
        throwsA(isA<ValidationError>()),
      );
    });
  });

  group('内容安全网关', () {
    test('纯梦境情节不升级为现实危险', () {
      final v = SafetyGateway.evaluateLocal('梦里我总是跳楼，从很高的大楼往下掉，醒来很后怕。');
      expect(v.level == SafetyLevel.presentDanger, isFalse);
    });

    test('明确指向现实当下危险时使用不同文案', () {
      final v = SafetyGateway.evaluateLocal('我现在想死，撑不下去了。');
      expect(v.level, SafetyLevel.presentDanger);
    });

    test('一般敏感内容（噩梦）给出关怀提示', () {
      final v = SafetyGateway.evaluateLocal('被追杀，一直惊醒，喘不过气。');
      expect(v.level, SafetyLevel.sensitive);
    });

    test('普通内容不触发', () {
      final v = SafetyGateway.evaluateLocal('我在图书馆看书，窗外在下雨。');
      expect(v.level, SafetyLevel.ok);
      expect(v.level.allowsGeneration, isTrue);
    });

    test('分类不可用（无返回）时视为 unavailable 而非 ok', () {
      final v = SafetyGateway.parseRemote(null, 'ok');
      expect(v.level, SafetyLevel.unavailable);
      expect(v.level.allowsGeneration, isFalse);
    });

    test('云端返回无法识别的类别时视为不确定', () {
      final v = SafetyGateway.parseRemote('{"flag":"maybe"}', 'ok');
      expect(v.level, SafetyLevel.unavailable);
    });

    test('合并时取更严格者', () {
      final merged = SafetyGateway.merge(
        SafetyVerdict(level: SafetyLevel.ok),
        SafetyVerdict(level: SafetyLevel.sensitive),
      );
      expect(merged.level, SafetyLevel.sensitive);
    });

    test('最小片段不包含整篇文本', () {
      final long = '我梦见了楼梯。' * 60;
      expect(SafetyGateway.minimalSnippet(long).length, lessThan(long.length));
    });
  });

  group('脱敏', () {
    test('替换手机号、学校与教学楼', () {
      final r = Redactor.apply('我在江城中学的教学楼门口，手机 13812345678。');
      expect(r.text.contains('13812345678'), isFalse);
      expect(r.text.contains('江城中学'), isFalse);
      expect(r.hits.length, greaterThanOrEqualTo(2));
    });

    test('已知人物代号被替换为某人', () {
      final r = Redactor.apply('我和同学 A 走进教学楼。', knownPeople: ['同学 A']);
      expect(r.text.contains('同学 A'), isFalse);
      expect(r.hits.first.category.code, 'person');
    });

    test('组合线索给出提示，需要用户确认', () {
      final r = Redactor.apply('晚上八点，我和同学 A 在教学楼。', knownPeople: ['同学 A']);
      expect(r.hasCombo, isTrue);
      expect(r.pendingReview, isTrue);
    });

    test('无敏感内容时没有命中', () {
      final r = Redactor.apply('一片很亮的天，风里有粉笔的味道。');
      expect(r.hasHits, isFalse);
      expect(r.hasCombo, isFalse);
    });

    test('邮箱与身份证被替换', () {
      final r = Redactor.apply('联系 a.b@example.com 或 110101199003071234。');
      expect(r.text.contains('example.com'), isFalse);
      expect(r.text.contains('110101199003071234'), isFalse);
    });
  });

  group('JSON 提取', () {
    test('容忍 Markdown 代码块', () {
      final j = extractJsonObject('```json\n{"observations": []}\n```');
      expect(j, isNotNull);
      expect(j!['observations'], isEmpty);
    });

    test('容忍前后说明文字', () {
      final j = extractJsonObject('好的，结果如下：{"a":1} 以上。');
      expect(j!['a'], 1);
    });

    test('无法解析时返回 null', () {
      expect(extractJsonObject('完全没有 JSON'), isNull);
    });
  });
}
