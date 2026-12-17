import 'package:flutter/material.dart';

import '../../core/notices.dart';
import '../widgets.dart';

/// Attach the label and callback as a pair, independently of the draft's status.
class RecoveryNotice extends StatelessWidget {
  const RecoveryNotice({
    super.key,
    required this.code,
    required this.audio,
    required this.retryAudio,
    required this.retryText,
    required this.replay,
    required this.recordAgain,
    required this.settings,
    required this.cancel,
    required this.write,
  });
  final String code;
  final bool audio;
  final VoidCallback retryAudio,
      retryText,
      replay,
      recordAgain,
      settings,
      cancel,
      write;
  @override
  Widget build(BuildContext context) {
    final useSettings = {'E08', 'E09', 'E413', 'E10'}.contains(code);
    final empty = code == 'E05' && audio;
    final notice = DreamNotice(
      code: code,
      title: switch (code) {
        'E05' => '没有听清这段录音',
        'E04' => '暂时无法连接服务',
        'E413' => audio ? '录音超过服务上限' : '文字超过服务上限',
        'E08' || 'E09' => '请检查服务设置与授权',
        'E10' => '可用额度已用完',
        'E429' => '请求较多，请稍后重试',
        'E07' => '整理结果没有通过校验',
        _ => audio ? '语音转写未完成' : '文本整理未完成',
      },
      body: switch (code) {
        'E05' => '录音已保留。重录将新建草稿，原录音仍可回听。',
        'E10' => '原稿已保留。可查询体验额度或切换自接服务。',
        'E413' => audio ? '录音留在本机。免费体验每段最多 90 秒、1 MiB。' : '原文已保留。可缩短内容或改用自接服务。',
        _ => audio ? '录音仍在本机。可重试或直接补写。' : '文字仍在。可重新整理或手动保存。',
      },
      primaryAction: empty
          ? '回听'
          : useSettings
          ? '查看设置'
          : audio
          ? '重试转写'
          : '重新整理',
      secondaryAction: empty ? '重录' : '取消',
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        NoticeView(
          notice: notice,
          compact: true,
          onPrimary: empty
              ? replay
              : useSettings
              ? settings
              : audio
              ? retryAudio
              : retryText,
          onSecondary: empty ? recordAgain : cancel,
        ),
        if (audio)
          TextButton.icon(
            icon: const Icon(Icons.edit_note_rounded),
            onPressed: write,
            label: const Text('手动补写'),
          ),
      ],
    );
  }
}
