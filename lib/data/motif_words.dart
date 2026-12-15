import '../core/models.dart';

/// 只查找字面出现的词，不解释含义。对未标注的原梦用于补充展示，不回写词典。
class MotifWords {
  static const motifs = {
    'place': [
      '海',
      '灯塔',
      '车站',
      '楼梯',
      '图书馆',
      '教室',
      '屋顶',
      '小岛',
      '操场',
      '老家',
      '花园',
      '森林',
      '桥',
      '剧场',
      '宿舍',
      '考场',
      '温室',
      '隧道',
      '码头',
      '学校',
      '医院',
      '山顶',
      '河流',
      '商场',
      '机场',
      '天空',
      '沙漠',
      '草地',
      '故乡',
      '房间',
      '城市',
      '街道',
      '大楼',
      '山谷',
    ],
    'animal': [
      '鲸鱼',
      '白猫',
      '水母',
      '海鸥',
      '蝴蝶',
      '小狗',
      '小猫',
      '老虎',
      '兔子',
      '蛇',
      '飞鸟',
      '鹿',
    ],
    'object': [
      '列车',
      '船',
      '月亮',
      '星星',
      '雨',
      '雪',
      '信',
      '相机',
      '钥匙',
      '蓝伞',
      '地图',
      '钟',
      '钢琴',
      '风筝',
      '纸飞机',
      '自行车',
      '窗',
      '镜子',
      '电梯',
      '汽车',
      '地铁',
      '火车',
      '太阳',
      '手机',
      '大门',
      '书包',
      '花朵',
      '大树',
    ],
    'action': [
      '飞行',
      '迟到',
      '奔跑',
      '迷路',
      '游泳',
      '追逐',
      '坠落',
      '飞翔',
      '掉牙',
      '结婚',
      '跳舞',
      '考试',
    ],
  };
  static List<ProposedSymbol> tags(String text) {
    final out = <ProposedSymbol>[];
    final phrases = text.split(RegExp('[，。！？；]'));
    for (final group in motifs.entries) {
      for (final name in group.value) {
        if (!text.contains(name)) continue;
        final source = phrases.where((s) => s.contains(name));
        if (source.isEmpty) continue;
        if (name == '海' && !text.replaceAll('海鸥', '').contains(name)) continue;
        out.add(
          ProposedSymbol(name: name, kind: group.key, quote: source.first),
        );
      }
    }
    return out.take(6).toList();
  }
}
