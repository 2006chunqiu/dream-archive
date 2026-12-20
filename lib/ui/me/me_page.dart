import '../read/profile_page.dart';
import 'feedback.dart';
import 'restore_page.dart';
import 'observation.dart';
import '../sculpture.dart';
import '../account_switch.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../read/knowledge_page.dart';
import '../../core/app_info.dart';
import '../../core/theme.dart';
import '../../services/app_scope.dart';
import '../../services/installed_version.dart';
import '../../services/kb_update_service.dart';
import '../../services/update_service.dart';
import '../common.dart';
import '../settings/ai_settings_page.dart';
import '../update_dialog.dart';
import '../widgets.dart';

/// S33 我的／数据与隐私：设置、授权、导出、清除示例、删除全部。
class MePage extends StatefulWidget {
  const MePage({super.key});

  @override
  State<MePage> createState() => _MePageState();
}

class _MePageState extends State<MePage> {
  late final AppScope slf = AppScope.of(context);
  Map<String, int> _summary = const {};
  bool _experience = false;
  Map<String, bool> _consents = const {};
  bool _loading = true;
  bool _checking = false;
  bool _checkingKnowledge = false;
  String _kbLabel = '加载中…';

  Future<void> _refreshKbLabel() async {
    await KnowledgeBootstrap.forScope(slf).ensureLoaded();
    final kb = slf.kb;
    final stats = await kb.stats();
    final v = await kb.query(
      "SELECT value FROM kb_meta WHERE key = 'kb_version'",
    );
    final version = v.isEmpty ? null : v.first['value'] as String?;
    if (!mounted) return;
    setState(() {
      final cards = stats['cards'] ?? 0;
      _kbLabel = version == null
          ? '尚未载入'
          : '版本 $version · ${stats['concepts'] ?? 0} 个概念 · $cards 张资料卡';
    });
  }

  Future<void> _reloadKnowledge() async {
    if (_checkingKnowledge) return;
    if (AppInfo.kbManifestUrl.isNotEmpty) {
      setState(() => _checkingKnowledge = true);
      try {
        final version = await InstalledVersion.read();
        final result = await KbUpdateService(slf.kb).update(
          Uri.parse(AppInfo.kbManifestUrl),
          appBuild: version.versionCode,
        );
        if (result?.ok == true) {
          KnowledgeBootstrap.forScope(slf).useReleasedVersion(result!.version);
        }
        if (!mounted) return;
        Crumbs.show(context, switch (result) {
          null => '知识库已是最新版',
          final value when value.ok => '知识库已更新到 ${value.version}',
          final value => '知识库更新失败：${value.error}',
        });
        await _refreshKbLabel();
      } on FormatException catch (e) {
        if (mounted) Crumbs.show(context, e.message);
      } catch (_) {
        if (mounted) Crumbs.show(context, '知识库网络更新失败，仍可使用本地资料');
      } finally {
        if (mounted) setState(() => _checkingKnowledge = false);
      }
      return;
    }
    final ok = await confirmDialog(
      context,
      title: '重新载入知识库',
      body:
          '会用 App 内置的资料包覆盖本地知识库。'
          '你保存的阅读与反馈不受影响，个人梦境也不受影响。',
      confirmLabel: '重新载入',
    );
    if (ok != true) return;
    final r = await KnowledgeBootstrap.forScope(slf).reloadFromAsset();
    if (!mounted) return;
    Crumbs.show(context, r.ok ? '知识库已更新到 ${r.version}' : '载入失败：${r.error}');
    await _refreshKbLabel();
  }

  String _installedLabel = appVersion;
  final UpdateService _updateService = UpdateService();

  @override
  void initState() {
    super.initState();
    slf.queueVersion.addListener(_load);
    _refreshKbLabel();
    _load();
    _loadInstalledVersion();
  }

  /// 显示系统里实际安装的版本，而不是编译期常量（两者可能因打包疏忽不一致）。
  Future<void> _loadInstalledVersion() async {
    final v = await InstalledVersion.read();
    if (!mounted) return;
    setState(() {
      _installedLabel = '${v.versionName}（build ${v.versionCode}）';
    });
  }

  Future<void> _load() async {
    final summary = await slf.settings.dataSummary();
    final consents = await slf.settings.consents();
    final cfg = await slf.jobs.config();
    if (!mounted) return;
    setState(() {
      _summary = summary;
      _consents = consents;
      _experience = cfg.isExperience;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.only(bottom: 40),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 4),
            child: GalleryTitle(
              '我的',
              slf.isDemo ? '林屿的演示档案' : '本机档案与偏好',
              Relic.lamp,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 4),
            child: Row(
              children: [
                for (final item in [
                  ('dreams', '场梦'),
                  ('drafts', '份草稿'),
                  ('recordings', '段录音'),
                  ('samples', '场示例'),
                ])
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          '${_summary[item.$1] ?? 0}',
                          style: DreamType.pageTitle.copyWith(fontSize: 23),
                        ),
                        const SizedBox(height: 3),
                        Text(item.$2, style: DreamType.small),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: AccountSwitch(),
          ),
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: ProfileEntry(),
          ),

          _fold('AI 服务与授权', Icons.cloud_outlined, [
            Section(
              child: _SettingsTile(
                icon: Icons.cloud_outlined,
                title: 'AI 服务设置',
                subtitle: slf.isDemo
                    ? '采用离线模拟，个人密钥不可用'
                    : _experience
                    ? '免费体验 · 查询剩余额度或自接 API'
                    : '切换免费体验或管理自己的 API',
                trailing: '设置',
                onTap: () async {
                  await _openSettings();
                  _load();
                },
              ),
            ),
            if (!slf.isDemo)
              Section(
                title: '分阶段授权',
                child: DCard(
                  child: Column(
                    children: [
                      _ConsentRow(
                        title: '音频转写',
                        desc: _experience
                            ? '开发者网关转交硅基流动，整段录音可能含有姓名。每段最多 90 秒。'
                            : '整段录音发送到所选服务，可能包含说出口的姓名',
                        on: _consents['asr'] ?? false,
                        onChanged: (v) => _toggle('asr', v),
                      ),
                      const Divider(),
                      _ConsentRow(
                        title: '文本处理',
                        desc: _experience
                            ? '开发者网关把所选文字转交 DeepSeek。首次整理可能包含姓名或地点。'
                            : '发送选中的文本以整理、分类、对读或续写',
                        on: _consents['text'] ?? false,
                        onChanged: (v) => _toggle('text', v),
                      ),
                      if (!_experience) ...[
                        const Divider(),
                        _ConsentRow(
                          title: '向量检索',
                          desc: '仅点云端精排并确认时提交搜索词与候选片段',
                          on: _consents['embedding'] ?? false,
                          onChanged: (v) => _toggle('embedding', v),
                        ),
                      ],
                      const Divider(),
                      _ConsentRow(
                        title: '自动续跑',
                        desc: '应用打开时自动重试，重新打开后恢复队列',
                        on: _consents['background'] ?? false,
                        onChanged: (v) => _toggle('background', v),
                      ),
                    ],
                  ),
                ),
              ),
            const Section(
              child: InlineHint('AI 密钥只保存在系统安全存储（Keystore）中，导出时不包含密钥与日志原文。'),
            ),
          ]),
          _fold('数据管理', Icons.folder_open_rounded, [
            Section(
              child: InlineHint(
                slf.isDemo ? '演示数据为虚构内容，录音为合成朗读。' : '示例梦不计入个人统计，也不会对外发送。',
              ),
            ),
            Section(
              child: Column(
                children: [
                  FutureBuilder<int>(
                    future: slf.pendingDraftCount(),
                    builder: (context, snap) {
                      final n = snap.data ?? 0;
                      return _SettingsTile(
                        icon: Icons.hourglass_empty,
                        title: '待处理队列',
                        subtitle: n == 0 ? '没有等待中的任务' : '有 $n 条草稿等待处理',
                        trailing: '查看',
                        onTap: () => goToTab(context, 0),
                      );
                    },
                  ),
                  const SizedBox(height: 8),
                  _SettingsTile(
                    icon: Icons.download_outlined,
                    title: '导出本地副本',
                    subtitle: 'JSON 清单 + 可选的录音文件（ZIP）',
                    trailing: '导出',
                    onTap: _exporting ? null : _export,
                  ),
                  const SizedBox(height: 8),
                  if (!slf.isDemo)
                    _SettingsTile(
                      icon: Icons.restore_rounded,
                      title: '从本地副本恢复',
                      subtitle: '仅恢复到空的个人档案，先核对内容',
                      trailing: '选择',
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const RestorePage(),
                          ),
                        );
                        if (mounted) await _load();
                      },
                    ),
                  const SizedBox(height: 8),
                  if (!slf.isDemo)
                    _SettingsTile(
                      icon: Icons.cleaning_services_outlined,
                      title: '清除示例梦',
                      subtitle: (_summary['samples'] ?? 0) == 0
                          ? '没有示例梦'
                          : '删除所有示例，真实记录不受影响',
                      trailing: '清除',
                      onTap: () async {
                        final ok = await confirmDialog(
                          context,
                          title: '清除示例梦？',
                          body: '只会删除带“示例”标记的记录。',
                        );
                        if (!ok) return;
                        final n = await slf.settings.clearSamples();
                        await _load();
                        if (!context.mounted) return;
                        Crumbs.show(context, '已清除 $n 条示例');
                      },
                    ),
                  const SizedBox(height: 8),
                  if (!slf.isDemo)
                    _SettingsTile(
                      icon: Icons.delete_forever_outlined,
                      title: '删除全部个人数据',
                      subtitle: '不可恢复；已导出的副本需要你在目标位置自行删除',
                      trailing: '删除',
                      danger: true,
                      onTap: () async {
                        final ok = await confirmDialog(
                          context,
                          title: '删除全部个人数据？',
                          body: '会清除个人梦境、录音、解读、创作、打点和知识卡收藏。示例梦及服务设置保留。',
                          confirmLabel: '全部删除',
                          danger: true,
                        );
                        if (!ok) return;
                        await slf.settings.clearAllPersonal();
                        await slf.dreams.drainCleanupQueue(
                          slf.storage.absolute,
                        );
                        final pending = await slf.db.query(
                          "SELECT key FROM app_settings WHERE key LIKE 'pending_cleanup_%' LIMIT 1",
                        );
                        slf.queueVersion.value++;
                        await _load();
                        if (!context.mounted) return;
                        Crumbs.show(
                          context,
                          pending.isEmpty ? '已清除个人档案' : '档案已清除，部分文件将在下次启动时重试删除',
                        );
                      },
                    ),
                ],
              ),
            ),
          ]),
          _fold('提醒与七日观察', Icons.schedule_rounded, [
            Section(
              child: _SettingsTile(
                icon: Icons.visibility_outlined,
                title: '清醒梦 · 七日观察',
                subtitle: '选择梦标、白天打卡和回看清醒梦比例',
                trailing: '观察',
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ObservationPage()),
                ),
              ),
            ),
            if (!slf.isDemo)
              Section(
                child: _SettingsTile(
                  icon: Icons.alarm_outlined,
                  title: '在系统时钟设置闹钟',
                  subtitle: '由系统时钟管理，响铃后手动打开记梦',
                  trailing: '设置',
                  onTap: () async {
                    await clockReminder(context, 'am');
                  },
                ),
              ),
          ]),
          _fold('界面与系统权限', Icons.tune_rounded, [
            SwitchListTile.adaptive(
              title: const Text('减少动态效果'),
              subtitle: const Text('暂停飘动和旋转，可手动查看意象'),
              value: slf.state.reduceMotion,
              onChanged: (v) async {
                await slf.state.setMotion(v);
                if (mounted) setState(() {});
              },
            ),
            Section(
              child: _SettingsTile(
                icon: Icons.mic_none,
                title: '麦克风与通知',
                subtitle: '权限在首次操作时申请；拒绝后仍可手动写梦',
                trailing: '设置',
                onTap: () => openAppSettings(),
              ),
            ),
          ]),
          _fold('知识库与反馈', Icons.info_outline_rounded, [
            Section(
              child: Column(
                children: [
                  _SettingsTile(
                    icon: Icons.menu_book_outlined,
                    title: '知识库',
                    subtitle: _kbLabel,
                    trailing: _checkingKnowledge
                        ? '检查中'
                        : AppInfo.kbManifestUrl.isEmpty
                        ? '重载'
                        : '检查更新',
                    onTap: _checkingKnowledge ? null : _reloadKnowledge,
                  ),
                  _SettingsTile(
                    icon: Icons.rate_review_outlined,
                    title: '试用反馈',
                    subtitle: '匿名填写、分次保留、核对后复制',
                    trailing: '填写',
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => const FeedbackPage()),
                    ),
                  ),
                  if (AppInfo.updateUrl.isNotEmpty)
                    _SettingsTile(
                      icon: Icons.system_update_alt,
                      title: '检查更新',
                      subtitle: '当前版本 $_installedLabel',
                      trailing: _checking ? '检查中…' : '检查',
                      onTap: () => _checkUpdate(),
                    ),
                ],
              ),
            ),
          ]),
          const SizedBox(height: 16),
          Center(
            child: Text(
              slf.isDemo ? '虚拟档案 · 退出后重置' : '梦境档案员  $appVersion  ·  梦保存在本机',
              style: DreamType.small,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fold(String title, IconData icon, List<Widget> content) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12),
    child: Column(
      children: [
        ExpansionTile(
          key: PageStorageKey(title),
          expansionAnimationStyle: AnimationStyle.noAnimation,
          tilePadding: const EdgeInsets.symmetric(horizontal: 10),
          childrenPadding: const EdgeInsets.only(bottom: 8),
          leading: Icon(icon, size: 21, color: DreamColors.moon),
          title: Text(title, style: DreamType.body),
          children: content,
        ),
        const Divider(indent: 12, endIndent: 12),
      ],
    ),
  );

  Future<void> _checkUpdate() async {
    setState(() => _checking = true);
    UpdateCheckResult result;
    try {
      result = await _updateService.check();
    } finally {
      if (mounted) setState(() => _checking = false);
    }
    if (!mounted) return;
    if (result.hasUpdate) {
      final go = await showUpdateDialog(
        context,
        info: result.info!,
        currentName: result.currentName,
      );
      if (go && mounted) {
        await _openDownload(result.info!.url);
      }
    } else {
      showUpdateCheckResult(context, result, latest: result.info);
    }
  }

  /// 尝试用系统浏览器打开下载页；失败时提示复制地址。
  ///
  /// 不引入 url_launcher：本项目只有 Android 目标，直接用 Intent 更省依赖。
  Future<void> _openDownload(String url) async {
    var ok = false;
    try {
      ok =
          await const MethodChannel('cn.dreamarchive.dream_archive/app_info')
              .invokeMethod<bool>('openSource', {'url': url}) ??
          false;
    } catch (_) {
      ok = false;
    }
    if (ok) return;
    await Clipboard.setData(ClipboardData(text: url));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('无法打开浏览器，下载地址已复制')));
  }

  @override
  void dispose() {
    slf.queueVersion.removeListener(_load);
    _updateService.dispose();
    super.dispose();
  }

  Future<void> _openSettings() async {
    await Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => AiSettingsPage(slf: slf)));
  }

  Future<void> _toggle(String scope, bool value) async {
    if (value) {
      final cfg = await slf.jobs.config();
      if (!mounted) return;
      if ((scope == 'asr' ? !cfg.hasAsr : !cfg.isConfigured) ||
          (scope == 'embedding' && _consents['text'] != true)) {
        Crumbs.show(context, '请先在 AI 服务设置中配置对应服务，向量检索还需文本授权。');
        return;
      }
      await slf.settings.grant(scope);
    } else {
      await slf.settings.revoke(scope);
    }
    await _load();
    if (!mounted) return;
    Crumbs.show(context, value ? '已授权：$scope' : '已撤销：$scope');
  }

  bool _exporting = false;
  Future<void> _export() async {
    if (_exporting) return;
    final includeAudio = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导出个人档案'),
        content: const Text(
          'ZIP 包含原始梦境、创作、追问、意象、人物和睡前打点。文件未加密，请存放在私密位置。恢复支持新版个人副本，解压后最多 24 MiB。演示、解读、七日打卡、收藏、反馈、设置和密钥不参与恢复。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('仅导出文字'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('包含录音'),
          ),
        ],
      ),
    );
    if (includeAudio == null || !mounted) return;
    setState(() => _exporting = true);
    try {
      final result = await Exporter(slf).exportZip(includeAudio: includeAudio);
      if (!mounted) return;
      Crumbs.show(context, result ? '已保存到所选位置' : '已取消导出');
    } catch (_) {
      if (mounted) Crumbs.show(context, '导出未完成。请检查可用空间，或改为仅导出文字。', error: true);
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.trailing,
    required this.onTap,
    this.danger = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String trailing;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return DCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Icon(
            icon,
            size: 20,
            color: danger ? DreamColors.error : DreamColors.textDim,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: DreamType.body.copyWith(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: danger ? DreamColors.error : DreamColors.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(subtitle, style: DreamType.small.copyWith(fontSize: 12)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            trailing,
            style: DreamType.small.copyWith(
              color: danger ? DreamColors.error : DreamColors.moon,
            ),
          ),
        ],
      ),
    );
  }
}

class _ConsentRow extends StatelessWidget {
  const _ConsentRow({
    required this.title,
    required this.desc,
    required this.on,
    required this.onChanged,
  });

  final String title;
  final String desc;
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: DreamType.body.copyWith(fontSize: 15)),
                Text(desc, style: DreamType.small.copyWith(fontSize: 12)),
              ],
            ),
          ),
          Switch(value: on, onChanged: onChanged),
        ],
      ),
    );
  }
}

/// 导出（F7.5 / T13）：JSON + 可选录音 ZIP，含清单与版本号。
class Exporter {
  Exporter(this.slf);
  final AppScope slf;

  Future<Map<String, Object>> prepare({required bool includeAudio}) async {
    await slf.storage.ensure();
    final dreams = await slf.dreams.list(includeSample: false, limit: -1);
    final manifest = {
      'app': 'dream_archive',
      'version': appVersion,
      'exported_at': DateTime.now().toUtc().toIso8601String(),
      'schema_version': 4,
      'mode': slf.isDemo ? 'demo' : 'personal',
      'includes_audio': includeAudio,
      'dreams': dreams.length,
      'note': '不含 AI 密钥、服务诊断响应与原始日志。已标记 AI 生成的作品保留生成标记。',
    };
    final dreamsJson = [
      for (final d in dreams)
        {
          'id': d.id,
          'night_date': d.nightDate,
          'recorded_at': d.recordedAt,
          'title': d.title,
          'summary': d.summary,
          'mood': d.mood,
          'mood_intensity': d.moodIntensity,
          'transcript_clean': d.transcriptClean,
          'transcript_raw': d.transcriptRaw,
          'status': d.status.code,
          'is_lucid': d.isLucid,
          'is_nightmare': d.isNightmare,
          'is_interrupted': d.isInterrupted,
          'audio_duration_ms': d.audioDurationMs,
          'series_id': d.seriesId,
          'revision': d.revision,
          'audio': includeAudio && d.audioPath != null
              ? 'recordings/dream_${d.id}.m4a'
              : null,
        },
    ];
    final creations = await slf.misc.creations();
    final creationsJson = [
      for (final c in creations)
        {
          'id': c.id,
          'type': c.type,
          'dream_id': c.dreamId,
          'title': c.title,
          'content_text': c.contentText,
          'is_ai_generated': c.isAiGenerated,
          'created_at': c.createdAt,
        },
    ];

    final stamp = DateTime.now()
        .toUtc()
        .toIso8601String()
        .replaceAll(':', '-')
        .split('.')
        .first;
    final related = <String, Object>{
      'series': await slf.db.query(
        "SELECT id,title,theme,created_at FROM dream_series WHERE id IN (SELECT series_id FROM dreams WHERE is_sample=0)",
      ),
      'followups': await slf.db.query(
        "SELECT * FROM followups WHERE dream_id IN (SELECT id FROM dreams WHERE is_sample=0)",
      ),
      'symbols': await slf.db.query(
        "SELECT ds.*,s.name,s.kind,s.is_dream_sign FROM dream_symbols ds JOIN symbols s ON ds.symbol_id=s.id JOIN dreams d ON ds.dream_id=d.id WHERE d.is_sample=0",
      ),
      'people': await slf.db.query(
        "SELECT dp.*,p.alias,p.display_name,p.relation FROM dream_people dp JOIN people p ON dp.person_id=p.id JOIN dreams d ON dp.dream_id=d.id WHERE d.is_sample=0",
      ),
      'pre_sleep': await slf.db.query(
        'SELECT * FROM pre_sleep_logs ORDER BY log_date',
      ),
    };
    const encoder = JsonEncoder.withIndent('  ');
    return {
      'filename': 'dream_archive_$stamp.zip',
      'texts': {
        'manifest.json': encoder.convert(manifest),
        'dreams.json': encoder.convert(dreamsJson),
        'creations.json': encoder.convert(creationsJson),
        'context.json': encoder.convert(related),
      },
      'audio': <String, String>{
        if (includeAudio)
          for (final d in dreams)
            if (d.audioPath != null)
              'recordings/dream_${d.id}.m4a': slf.storage.absolute(
                d.audioPath!,
              ),
      },
    };
  }

  Future<bool> exportZip({required bool includeAudio}) async {
    final request = await prepare(includeAudio: includeAudio);
    return await const MethodChannel('cn.dreamarchive.dream_archive/app_info')
            .invokeMethod<bool>('saveArchive', request) ??
        false;
  }
}
