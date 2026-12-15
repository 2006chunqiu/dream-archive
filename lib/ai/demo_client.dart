import '../data/motif_words.dart';

import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../data/lin_yu.dart';
import 'client.dart';
import 'safety.dart';

class _Offline extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw StateError('演示账号不连接模型服务');
}

/// 仅演示交互与校验流程。无网络传输，不伪装成真实转写或模型输出。
class DemoClient extends AiClient {
  DemoClient() : super(client: _Offline());

  @override
  Future<AsrResult> transcribe({
    required ServiceConfig cfg,
    required String? apiKey,
    required Uint8List audio,
    required String filename,
    String? language,
    String? prompt,
  }) async => AsrResult(text: '【演示文稿，非录音内容】我在海边车站遇见小禾，列车的窗外有一座灯塔。');

  @override
  Future<String> chat({
    required ServiceConfig cfg,
    required String? apiKey,
    required String system,
    required String user,
    String feature = 'chat',
    double temperature = .3,
    int maxTokens = 1200,
  }) async {
    final text = user.substring(user.indexOf('\n') + 1).trim();
    final tags = MotifWords.tags(text);
    final word = tags.isEmpty ? '刚才的画面' : tags.first.name;
    String take(int n) => String.fromCharCodes(text.runes.take(n));
    switch (feature) {
      case 'extract':
        return jsonEncode({
          'title': tags.isEmpty ? take(10) : '梦里的$word',
          'summary': take(56),
          'mood': null,
          'mood_intensity': null,
          'symbols': [for (final s in tags) s.toJson()],
          'people': [
            for (final p in LinYu.cast.keys)
              if (text.contains(p)) {'alias': p, 'quote': p},
          ],
          'is_interrupted': null,
        });
      case 'compare':
        return jsonEncode({
          'observations': [
            {
              'text': '一种看法是，可以对照两段里你所在的位置。回忆当时的声音和光线，两次有没有不同？',
              'evidence_ids': ['E1', 'E2'],
            },
          ],
        });
      case 'classify':
        return jsonEncode({
          'flag': SafetyGateway.evaluateLocal(text).level.code,
        });
      case 'reflection':
        return jsonEncode({
          'questions': ['回想「$word」，最鲜明的是哪一种声音或颜色？', '如果停在那一刻，你最想多看哪一眼？'],
        });
      case 'observation':
        final first = RegExp(r'\[(E[0-9]+)\] ([^\n]+)').firstMatch(text);
        final motif = MotifWords.tags(first?.group(2) ?? '');
        return jsonEncode({
          'observations': [
            if (first != null)
              {
                'text': motif.isEmpty
                    ? '一种看法是，可以先留意这句原话里最难忘的细节。'
                    : '一种看法是，可以从原话里的「${motif.first.name}」开始，回想它出现时的感受。',
                'evidence_ids': [first.group(1)],
              },
          ],
        });
      case 'knowledge_interpretation':
        final row = user
            .split('\n')
            .where((s) => s.startsWith('K1｜'))
            .firstOrNull;
        final parts = row?.split('｜');
        final card = parts == null || parts.length < 5
            ? null
            : jsonDecode(parts.skip(4).join('｜')) as Map<String, dynamic>;

        return jsonEncode({
          'observations': [
            if (user.contains('P1'))
              {
                'text': '可以先从这次选中的原话出发，对照当时的感受。',
                'personal_refs': ['P1'],
              },
          ],
          'knowledge_views': [
            if (card != null && parts != null)
              {
                'text': card['statement'],
                'card_refs': ['K1'],
                'view_type': parts[2],
                'scope': card['scope'],
              },
          ],
          'questions': ['资料里的叙述与你自己的体验有哪一点不同？'],
          'missing_topics': [],
        });
      case 'continuation':
        return jsonEncode({
          'branches': [
            {
              'title': '回到原处',
              'text':
                  '我又看见了$word。这回我没有急着往前走，而是坐下来听。很远的地方，有人把雨声一颗一颗收进玻璃罐。等最后一颗落下，那条熟悉的小路终于出现在脚边。',
            },
            {
              'title': '换一双眼睛',
              'text':
                  '我从高处俯身看去，${word}缩成手掌里一枚发光的印章。轻轻按在纸上，纸的另一边伸出一只手，把我带回故事开始前的五分钟。',
            },
            {
              'title': '留给明天',
              'text':
                  '我把${word}画在一张明信片上，寄给明天的自己。信箱里传来潮汐声。醒来时枕边多了一枚小小的贝壳，壳里还藏着一场没有说完的梦。',
            },
          ],
        });
      default:
        throw UnsupportedError('未提供此项演示');
    }
  }
}
