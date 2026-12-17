/// 空状态与错误提示（需求文档 附录 A）
///
/// 所有文案集中在此处，界面只引用编号，保证与设计稿一致。
/// 失败提示必须写清“草稿是否保留”与“可执行操作”。
class DreamNotice {
  const DreamNotice({
    required this.code,
    required this.title,
    this.body = '',
    this.primaryAction,
    this.secondaryAction,
    this.tone = NoticeTone.warning,
  });

  final String code;
  final String title;
  final String body;
  final String? primaryAction;
  final String? secondaryAction;
  final NoticeTone tone;

  String get message => body.isEmpty ? title : '$title\n$body';

  // ---- 麦克风与录音 ----
  static const e01 = DreamNotice(
    code: 'E01',
    title: '需要麦克风来录梦。',
    body: '你可以去设置允许，也可以手动写下梦。',
    primaryAction: '去设置',
    secondaryAction: '手动写',
    tone: NoticeTone.info,
  );
  static const e02 = DreamNotice(
    code: 'E02',
    title: '这段录音太短，暂时无法转写。',
    primaryAction: '重新录',
    secondaryAction: '手动写',
  );
  static const e03 = DreamNotice(
    code: 'E03',
    title: '设备空间不足。',
    body: '录音还未保存，请清理空间后再试。',
    primaryAction: '返回',
    secondaryAction: '手动写',
    tone: NoticeTone.error,
  );
  static const e03recovered = DreamNotice(
    code: 'E03',
    title: '设备空间不足。',
    body: '已保留可恢复片段。',
    primaryAction: '返回',
    secondaryAction: '手动写',
    tone: NoticeTone.error,
  );

  // ---- 网络与转写 ----
  static const e04 = DreamNotice(
    code: 'E04',
    title: '录音已留在本机。',
    body: '联网后可重试。',
    primaryAction: '查看草稿',
    secondaryAction: '重试',
  );
  static const e04search = DreamNotice(
    code: 'E04',
    title: '已切换为关键词搜索',
    body: '语义检索暂时不可用，关键词结果仍然可用。',
    tone: NoticeTone.info,
  );
  static const e05 = DreamNotice(
    code: 'E05',
    title: '这段音频没有得到可校对的文字。',
    primaryAction: '回听',
    secondaryAction: '重录',
  );
  static const e06 = DreamNotice(
    code: 'E06',
    title: '有几处需要确认。',
    body: '点高亮片段，回听后修改。',
    tone: NoticeTone.info,
  );
  static const e07 = DreamNotice(
    code: 'E07',
    title: '原文已保留。',
    body: '你可以先手动填写，或重新整理。',
    primaryAction: '手动填写',
    secondaryAction: '重试',
  );

  // ---- 服务与密钥 ----
  static const e08 = DreamNotice(
    code: 'E08',
    title: '可以先录梦或看示例。',
    body: '使用云端转写需要配置服务。',
    primaryAction: '设置',
    secondaryAction: '稍后',
    tone: NoticeTone.info,
  );
  static const e09 = DreamNotice(
    code: 'E09',
    title: '服务拒绝了当前密钥。',
    body: '草稿已保留。',
    primaryAction: '检查设置',
    tone: NoticeTone.error,
  );
  static const tooLarge = DreamNotice(
    code: 'E413',
    title: '内容超过服务上限',
    body: '原稿保留在本机。体验转写每段最多 90 秒、1 MiB。可缩短内容或改用自接服务。',
    primaryAction: '查看设置',
  );
  static const e10 = DreamNotice(
    code: 'E10',
    title: '服务暂时不可用。',
    body: '原稿已保留。可稍后重试，或在 AI 服务设置查询体验额度、切换自接服务。',
    primaryAction: '查看设置',
    secondaryAction: '重试',
  );
  static const e11 = DreamNotice(
    code: 'E11',
    title: '服务没有返回结果。',
    body: '已有内容已保留。',
    primaryAction: '重试',
    secondaryAction: '取消',
  );

  // ---- 梦库 ----
  static const e12 = DreamNotice(
    code: 'E12',
    title: '没有找到相关的梦。',
    primaryAction: '换个词',
    secondaryAction: '清除筛选',
    tone: NoticeTone.info,
  );
  static const e13 = DreamNotice(
    code: 'E13',
    title: '还没有梦。',
    body: '醒来时可以先说一句，或手动记下片段。',
    primaryAction: '开始录音',
    secondaryAction: '手动写',
    tone: NoticeTone.info,
  );

  // ---- 证据与观察 ----
  static DreamNotice e14(int n) => DreamNotice(
    code: 'E14',
    title: '样本不足。',
    body: '当前只找到 $n 场相关的梦。这里先展示已有记录。',
    primaryAction: '查看来源',
    tone: NoticeTone.info,
  );
  static const e15 = DreamNotice(
    code: 'E15',
    title: '暂时没有足够的个人记录支持这条观察。',
    primaryAction: '查看统计',
    tone: NoticeTone.info,
  );
  static const e16 = DreamNotice(
    code: 'E16',
    title: '这条观察的出处核对失败。',
    body: '你仍可查看已保存的梦。',
    primaryAction: '查看来源',
    secondaryAction: '重试',
  );
  static const e17 = DreamNotice(
    code: 'E17',
    title: '这段内容可能让人难受。',
    body: '梦已保存，你可以先休息一下，或找信任的人聊聊。',
    primaryAction: '返回梦库',
    secondaryAction: '查看帮助',
  );
  static const e18 = DreamNotice(
    code: 'E18',
    title: '如果你现在可能伤害自己或正处于危险中，请立即联系当地紧急服务，或请身边可信任的人来陪你。',
    primaryAction: '查看本地帮助',
    secondaryAction: '返回',
    tone: NoticeTone.danger,
  );

  // ---- 分享与导出 ----
  static const e19 = DreamNotice(
    code: 'E19',
    title: '配图暂时无法生成，文字卡已保留。',
    primaryAction: '预览文字卡',
    secondaryAction: '重试',
  );
  static const e20 = DreamNotice(
    code: 'E20',
    title: '这张卡片还有内容需要复核。',
    body: '完成检查后可以分享。',
    primaryAction: '继续检查',
    secondaryAction: '返回编辑',
  );
  static const e21 = DreamNotice(
    code: 'E21',
    title: '当前设备未允许此提醒方式。',
    body: '可用普通提醒，或继续使用系统闹钟。',
    primaryAction: '权限设置',
    secondaryAction: '使用普通提醒',
  );
  static const e22 = DreamNotice(
    code: 'E22',
    title: '提醒需要通知权限。',
    body: '打开后可以在提醒时间收到通知。',
    primaryAction: '去设置',
    secondaryAction: '稍后',
  );
  static const e23 = DreamNotice(
    code: 'E23',
    title: '本次周报在达到上限后停止。',
    primaryAction: '查看已完成步骤',
    secondaryAction: '重新生成',
    tone: NoticeTone.info,
  );
  static const e24 = DreamNotice(
    code: 'E24',
    title: '文件没有导出。',
    body: '请检查空间或换一个保存位置。',
    primaryAction: '重试',
    secondaryAction: '返回',
    tone: NoticeTone.error,
  );
  static const e25 = DreamNotice(
    code: 'E25',
    title: '删除这场梦及录音，并移除关联引用。',
    body: '下方可选择是否同时删除由它生成的创作。',
    primaryAction: '删除',
    secondaryAction: '取消',
  );
  static const e26 = DreamNotice(
    code: 'E26',
    title: '选一场想继续讲的梦，试着续写。',
    primaryAction: '去梦库',
    tone: NoticeTone.info,
  );

  // ---- 规划中功能在发布版中的占位（不展示入口，仅用于说明） ----
  static const e27 = DreamNotice(
    code: 'E27',
    title: '还没有标记梦标。',
    body: '可从反复出现的意象中选择。',
    primaryAction: '查看意象',
    tone: NoticeTone.info,
  );

  static const notInVersion = DreamNotice(
    code: 'P1',
    title: '这一项不在初版范围内。',
    body: '功能表保留原编号，状态为“移出本版”。',
    tone: NoticeTone.info,
  );
}

enum NoticeTone { info, warning, error, danger, success }
