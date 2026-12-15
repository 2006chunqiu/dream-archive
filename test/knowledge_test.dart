import 'package:dream_archive/ai/knowledge_interpretation.dart';
import 'package:dream_archive/data/kb_database.dart';
import 'package:flutter_test/flutter_test.dart';

/// 双道引用校验的**纯逻辑**测试（不依赖 SQLite）。
///
/// 本机受 Smart App Control 限制无法加载 sqlite3.dll，
/// 需要真实数据库的用例放在 knowledge_db_test.dart（在服务器/真机上跑）。
///
/// 用一个假的知识库替身，验证校验器自身的规则：
/// - 假引用（不存在的 ID）
/// - 引用未核验原文的卡
/// - 混用个人 ID 与资料卡 ID
/// - 模型输出 URL
/// - 非 JSON / 带围栏的 JSON
void main() {
  // 构造两张卡：一张原文已核（可引用），一张仅目录已核（不可引用）
  KbCard makeCard(String id, {required bool verified}) => KbCard(
    id: id,
    revision: 1,
    kind: verified ? 'psych_history' : 'dream_book',
    title: verified ? '可引用卡' : '目录卡',
    statement: verified ? '陈述A' : '陈述B',
    viewType: verified ? 'cultural' : 'textual',
    evidences: [
      KbEvidence(
        passageId: 'p_$id',
        role: 'support',
        sourceTitle: '来源',
        sourceKind: verified ? 'psych_history' : 'dream_book',
        evidenceState: verified ? 'verbatim' : 'category',
      ),
    ],
  );

  final fakeCards = <String, KbCard>{
    'card_ok': makeCard('card_ok', verified: true),
    'card_catalog': makeCard('card_catalog', verified: false),
  };

  InterpretationValidator validator() => InterpretationValidator(
    kb: _FakeKb(fakeCards),
    cardIds: const ['card_ok', 'card_catalog'],
    personalIds: const ['dream_1', 'presleep_0'],
  );

  test('卡片可引用性判定正确', () {
    expect(fakeCards['card_ok']!.canSupportAiClaim, isTrue);
    expect(fakeCards['card_ok']!.evidenceLabel, '原文已核');
    expect(fakeCards['card_catalog']!.canSupportAiClaim, isFalse);
    expect(fakeCards['card_catalog']!.evidenceLabel, '仅目录已核');
  });

  test('合法输出通过校验', () async {
    final out = await validator().validate('''
{
  "observations": [{"text": "你两次都写到楼层", "personal_refs": ["P1", "P2"]}],
  "knowledge_views": [{"text": "该理论认为……", "card_refs": ["K1"],
                       "view_type": "cultural", "scope": "精神分析"}],
  "questions": ["这个场景让你想到什么？"],
  "missing_topics": []
}''');
    expect(out.observations.length, 1);
    expect(out.observations.first.personalRefs, ['dream_1', 'presleep_0']);
    expect(out.knowledgeViews.first.cardRefs, ['card_ok']);
    expect(out.questions.length, 1);
  });

  test('拒绝不存在的卡 ID（假引用）', () async {
    expect(
      () => validator().validate('''
{"observations": [], "knowledge_views":
  [{"text": "x", "card_refs": ["K9"], "view_type": "cultural"}]}'''),
      throwsA(
        predicate(
          (e) => e is InterpretationValidationError && e.reason.contains('不存在'),
        ),
      ),
    );
  });

  test('拒绝引用仅目录已核的卡作为解读依据', () async {
    expect(
      () => validator().validate('''
{"observations": [], "knowledge_views":
  [{"text": "x", "card_refs": ["K2"], "view_type": "textual"}]}'''),
      throwsA(
        predicate(
          (e) =>
              e is InterpretationValidationError && e.reason.contains('原文核验'),
        ),
      ),
    );
  });

  test('拒绝混用个人 ID 与资料卡 ID', () async {
    expect(
      () => validator().validate('''
{"observations": [], "knowledge_views":
  [{"text": "x", "card_refs": ["P1"], "view_type": "cultural"}]}'''),
      throwsA(isA<InterpretationValidationError>()),
    );
  });

  test('目录卡不能通过 index 视角参与解读', () async {
    await expectLater(
      validator().validate(
        '''
{"knowledge_views": [{"text": "x", "card_refs": ["K2"], "view_type": "index"}]}''',
      ),
      throwsA(isA<InterpretationValidationError>()),
    );
  });

  test('资料卡的视角不能由模型换成研究视角', () async {
    await expectLater(
      validator().validate(
        '''
{"knowledge_views": [{"text": "x", "card_refs": ["K1"], "view_type": "research"}]}''',
      ),
      throwsA(isA<InterpretationValidationError>()),
    );
  });

  test('拒绝越界的个人 ID', () async {
    expect(
      () => validator().validate(
        '''
{"observations": [{"text": "x", "personal_refs": ["P9"]}], "knowledge_views": []}''',
      ),
      throwsA(isA<InterpretationValidationError>()),
    );
  });

  test('拒绝模型输出 URL', () async {
    expect(
      () => validator().validate('''
{"observations": [{"text": "见 https://fake.example/x", "personal_refs": ["P1"]}],
 "knowledge_views": []}'''),
      throwsA(
        predicate(
          (e) => e is InterpretationValidationError && e.reason.contains('链接'),
        ),
      ),
    );
  });

  test('个人观察必须引用个人证据', () async {
    expect(
      () => validator().validate(
        '''
{"observations": [{"text": "无引用", "personal_refs": []}], "knowledge_views": []}''',
      ),
      throwsA(isA<InterpretationValidationError>()),
    );
  });

  test('非 JSON 输出被拒绝', () async {
    expect(
      () => validator().validate('抱歉，我无法处理这个请求。'),
      throwsA(isA<InterpretationValidationError>()),
    );
  });

  test('去掉 markdown 代码围栏仍可解析', () async {
    final out = await validator().validate('''
```json
{"observations": [{"text": "a", "personal_refs": ["P1"]}], "knowledge_views": []}
```''');
    expect(out.observations.length, 1);
  });

  test('提示词禁止编造 ID 与 URL', () {
    final prompt = KnowledgeInterpretation.systemPrompt();
    expect(prompt, contains('只能引用你收到的 ID'));
    expect(prompt, contains('不得输出任何 URL'));
    expect(prompt, contains('personal_refs'));
    expect(prompt, contains('missing_topics'));
  });

  test('用户提示把个人证据与资料卡分开编号', () {
    final txt = KnowledgeInterpretation.userPrompt(
      personal: [
        {'label': '梦 · 2026-12-04', 'text': '在陌生办公楼找教室'},
      ],
      cards: [fakeCards['card_ok']!],
    );
    expect(txt, contains('P1｜'));
    expect(txt, contains('K1｜'));
    expect(txt, contains('原文已核'));
  });
}

/// 假的知识库：只实现 card() 查询。
class _FakeKb implements KbDatabase {
  _FakeKb(this.cards);

  final Map<String, KbCard> cards;

  @override
  Future<KbCard?> card(String cardId, {int? revision}) async => cards[cardId];

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('测试替身未实现 ${invocation.memberName}');
}
