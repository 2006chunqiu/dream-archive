import 'dart:typed_data';

import 'postcard.dart';
import '../sculpture.dart';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../ai/redaction.dart';
import '../../core/models.dart';
import '../../core/notices.dart';
import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../library/dream_detail.dart';
import '../widgets.dart';
import 'dream_create.dart';

/// S27 脱敏确认（F5.2）：对最终预览逐项确认。
///
/// 检测失败或改过内容时禁止直接分享：
/// - 分享按钮只有在“所有项已确认 + 文案未改”时才可用；
/// - 改动文案会清空全部确认并重新检测；
/// - 复核标准：姓名、学校单位、具体地址、联络信息，以及组合线索。
class ShareConfirmPage extends StatefulWidget {
  const ShareConfirmPage({super.key, required this.creation});
  final Creation creation;

  @override
  State<ShareConfirmPage> createState() => _ShareConfirmPageState();
}

class _ShareConfirmPageState extends State<ShareConfirmPage> {
  late final AppScope slf = AppScope.of(context);

  final _edit = TextEditingController();
  RedactionResult? _result;
  final Set<String> _confirmed = {};
  bool _loading = true;
  bool _sharing = false;
  bool _imageMode = false;
  Uint8List? _png;

  bool _detectFailed = false;
  String? _lastCheckedText;

  @override
  void initState() {
    super.initState();
    _edit.text = widget.creation.contentText;
    _prepare();
  }

  @override
  void dispose() {
    _edit.dispose();
    super.dispose();
  }

  String get _currentText => _edit.text;

  Future<void> _prepare() async {
    setState(() {
      _loading = true;
      _detectFailed = false;
    });
    List<String> people = const [];
    int? sourceId = widget.creation.dreamId;
    try {
      if (sourceId != null) {
        final links = await slf.symbols.peopleOfDream(sourceId);
        people = [
          for (final p in links) ...[
            p.alias,
            if ((p.displayName ?? '').isNotEmpty) p.displayName!,
          ],
        ];
      }
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _result = null;
        _png = null;
        _confirmed.clear();
        _detectFailed = true;
        _loading = false;
      });
      return;
    }
    if (!mounted) return;
    RedactionResult? result;
    try {
      result = Redactor.apply(_edit.text, knownPeople: people);
    } catch (_) {
      result = null;
    }
    Uint8List? png;
    if (result != null) {
      try {
        png = await DreamPostcard(
          result,
          ai: widget.creation.isAiGenerated,
        ).render();
      } catch (_) {
        png = null;
      }
    }
    if (!mounted) return;
    setState(() {
      _png = png;
      _imageMode = png != null;
      _result = result;
      _detectFailed = result == null;
      _confirmed.clear();
      _lastCheckedText = _edit.text;
      _loading = false;
    });
  }

  bool get _allConfirmed {
    final r = _result;
    if (r == null ||
        _detectFailed ||
        _loading ||
        r.text.trim().isEmpty ||
        !_confirmed.contains('final') ||
        (_imageMode && _png == null)) {
      return false;
    }
    if (_lastCheckedText != _currentText) return false;
    for (final h in r.hits) {
      if (!_confirmed.contains(_key(h))) return false;
    }
    for (var i = 0; i < r.comboBanners.length; i++) {
      if (!_confirmed.contains('combo-$i')) return false;
    }
    return true;
  }

  String _key(RedactionHit h) => '${h.category.code}-${h.original}-${h.start}';

  void _onTextChanged(String _) {
    // 预览改动会清除确认标记并重新检测（§七 流程三）。
    setState(() {
      _confirmed.clear();
      _lastCheckedText = null;
      _png = null;
    });
  }

  Future<void> _recheck() async {
    if (_loading || _sharing) return;
    await _prepare();
    if (mounted && !_detectFailed) Crumbs.show(context, '已重新检测，请复核分享预览');
  }

  Future<void> _share() async {
    final r = _result;
    if (r == null || _sharing || !_allConfirmed) return;
    final card = DreamPostcard(r, ai: widget.creation.isAiGenerated);
    final params = _imageMode ? card.picture(_png!) : card.message();
    setState(() => _sharing = true);
    try {
      final outcome = await SharePlus.instance.share(params);
      if (outcome.status == ShareResultStatus.success) {
        try {
          await slf.misc.logShare(
            creationId: widget.creation.id,
            redactionCount: r.count,
            types: r.types,
          );
        } catch (_) {}
      }
      if (!mounted) return;
      Crumbs.show(context, switch (outcome.status) {
        ShareResultStatus.dismissed => '已取消分享',
        ShareResultStatus.success => '已交给系统分享',
        _ => '系统未返回分享结果',
      });
    } catch (_) {
      if (mounted) Crumbs.show(context, '无法打开系统分享，请稍后重试', error: true);
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = _result;
    return Scaffold(
      appBar: StudioBar(
        Relic.prism,
        title: const Text('脱敏确认', style: DreamType.pageTitle),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!_allConfirmed)
                const Padding(
                  padding: EdgeInsets.only(bottom: 6),
                  child: Text('请完成检测，并确认下方的最终预览', style: DreamType.small),
                ),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: (_allConfirmed && !_sharing) ? _share : null,
                  icon: const Icon(Icons.share_outlined, size: 18),
                  label: Text(_sharing ? '正在打开系统分享…' : '确认并打开系统分享'),
                ),
              ),
            ],
          ),
        ),
      ),
      body: _loading
          ? const LoadingBox(height: 280)
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                const Text('原文编辑区 · 不会直接分享', style: DreamType.label),
                const SizedBox(height: 6),
                TextField(
                  controller: _edit,
                  readOnly: _sharing,
                  minLines: 4,
                  maxLines: 10,
                  onChanged: _onTextChanged,
                  style: DreamType.dreamBody,
                ),
                const SizedBox(height: 6),
                if (r != null && _lastCheckedText != _currentText)
                  InlineHint(
                    '文案已经修改，请点击“重新检测”后再确认。',
                    icon: Icons.refresh,
                    color: DreamColors.warning,
                  ),
                const SizedBox(height: 16),
                if (r != null && _lastCheckedText != _currentText)
                  FilledButton.tonal(
                    onPressed: _recheck,
                    child: const Text('重新检测'),
                  ),
                if (r != null && _lastCheckedText == _currentText) ...[
                  _detectedCard(r),
                  const SizedBox(height: 16),
                  const SectionTitle('最终分享预览'),
                  if (_png != null)
                    SegmentedButton<bool>(
                      segments: const [
                        ButtonSegment(value: true, label: Text('图片')),
                        ButtonSegment(value: false, label: Text('文字')),
                      ],
                      selected: {_imageMode},
                      onSelectionChanged: _sharing
                          ? null
                          : (v) => setState(() {
                              _imageMode = v.first;
                              _confirmed.remove('final');
                            }),
                    )
                  else
                    const Text('图片不可用或文字太长，使用文字分享。', style: DreamType.small),
                  const SizedBox(height: 12),
                  if (_imageMode && _png != null)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(18),
                      child: Image.memory(_png!, semanticLabel: '脱敏后的梦境卡片'),
                    )
                  else
                    DCard(
                      child: Text(
                        DreamPostcard(
                          r,
                          ai: widget.creation.isAiGenerated,
                        ).copy,
                        style: DreamType.dreamBody,
                      ),
                    ),
                  _confirmTile(
                    key: 'final',
                    title: '我已核对最终预览',
                    subtitle: '自动识别可能遗漏人名和地点，请核对后再分享。',
                  ),
                ],
                if (_detectFailed) ...[
                  NoticeView(
                    notice: DreamNotice.e16,
                    onPrimary: _recheck,
                    onSecondary: () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(height: 8),
                ],
                if (widget.creation.dreamId != null) ...[
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            DreamDetailPage(dreamId: widget.creation.dreamId!),
                      ),
                    ),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: const Text('查看源梦（只读）'),
                  ),
                ],
              ],
            ),
    );
  }

  Widget _detectedCard(RedactionResult r) {
    return DCard(
      border: _allConfirmed
          ? DreamColors.success.withValues(alpha: 0.5)
          : DreamColors.warning.withValues(alpha: 0.4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _allConfirmed
                    ? Icons.verified_outlined
                    : Icons.checklist_outlined,
                size: 18,
                color: _allConfirmed
                    ? DreamColors.success
                    : DreamColors.warning,
              ),
              const SizedBox(width: 8),
              Text(
                _allConfirmed ? '已全部确认，可以分享' : '请逐项检查',
                style: DreamType.body.copyWith(fontWeight: FontWeight.w600),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text('已替换 ${r.count} 处，请检查是否仍有可识别的线索。', style: DreamType.small),
          const SizedBox(height: 8),
          if (r.hits.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text('没有检测到姓名、学校、地址或联系方式。', style: DreamType.small),
            )
          else
            for (final h in r.hits)
              _confirmTile(
                key: _key(h),
                title: '${h.category.label} → ${h.original}',
                subtitle: '已替换为“${h.replacement}”',
              ),
          for (var i = 0; i < r.comboBanners.length; i++) ...[
            const SizedBox(height: 4),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: DreamColors.warning.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Text(
                      '组合线索：${r.comboBanners[i]}',
                      style: DreamType.small,
                    ),
                  ),
                ],
              ),
            ),
            _confirmTile(
              key: 'combo-$i',
              title: '我已经看过这条组合线索',
              subtitle: '我会自己判断是否保留',
              denseTitle: true,
            ),
          ],
          if (r.hasHits || r.hasCombo) ...[
            const SizedBox(height: 8),
            Wrap(
              children: [
                OutlinedButton.icon(
                  onPressed: _recheck,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('重新检测'),
                ),
                const SizedBox(width: 8),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('返回编辑'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _confirmTile({
    required String key,
    required String title,
    required String subtitle,
    bool denseTitle = false,
  }) {
    final checked = _confirmed.contains(key);
    return CheckboxListTile(
      value: checked,
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      visualDensity: VisualDensity.compact,
      title: Text(
        title,
        style: denseTitle
            ? DreamType.body.copyWith(fontSize: 15)
            : DreamType.body.copyWith(
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
      ),
      subtitle: Text(subtitle, style: DreamType.small),
      onChanged: (v) => setState(() {
        if (v == true) {
          _confirmed.add(key);
        } else {
          _confirmed.remove(key);
        }
      }),
    );
  }
}

/// 供外壳列表复用的卡片缩略排版入口。
class CardThumbnail extends StatelessWidget {
  const CardThumbnail({super.key, required this.creation});
  final Creation creation;

  @override
  Widget build(BuildContext context) =>
      DreamCardFace(title: creation.title ?? '一场梦', body: creation.contentText);
}
