import 'dart:convert';

import '../sculpture.dart';

import 'package:flutter/material.dart';

import '../../ai/client.dart';
import '../../ai/connectivity.dart';
import '../../core/theme.dart';
import '../../platform/credentials.dart';
import '../../services/app_scope.dart';
import '../common.dart';
import '../widgets.dart';

/// S03 AI 服务设置：填写服务、验证密钥、管理授权（F7.1）。
///
/// 凭据只写入系统安全存储；界面只显示脱敏后的片段。
class AiSettingsPage extends StatefulWidget {
  const AiSettingsPage({super.key, required this.slf});
  final AppScope slf;

  @override
  State<AiSettingsPage> createState() => _AiSettingsPageState();
}

/// 测试的是哪个端点（U01 要求分别测试）。
enum _TestKind { text, asr }

class _AiSettingsPageState extends State<AiSettingsPage> {
  AppScope get slf => widget.slf;

  final _baseUrl = TextEditingController();
  final _chatModel = TextEditingController();
  final _embeddingModel = TextEditingController();
  final _asrModel = TextEditingController();
  final _asrBaseUrl = TextEditingController();
  final _asrKeyCtrl = TextEditingController();
  final _keyCtrl = TextEditingController();

  String _provider = 'mock';
  String? _savedKey;
  String? _savedAsrKey;
  ServiceConfig? _savedConfig;
  Map<String, bool> _consents = const {};
  List<String> _history = const [];
  List<Map<String, Object?>> _calls = const [];
  bool _loading = true;
  bool _saving = false;
  bool _testing = false;
  ConnectivityResult? _textResult;
  ConnectivityResult? _asrResult;

  String? _balance;
  ServiceConfig? _personal;
  String? _ownText, _ownAsr;
  bool get _experience => _provider == 'experience';

  static const _providers = {
    'experience': '开发者免费体验（免密钥）',
    'trial': '自建网关（体验码）',
    'mock': '离线模拟服务（本机）',
    'deepseek': 'DeepSeek',
    'openai-compatible': 'OpenAI 兼容服务',
    'none': '不使用云端服务',
  };

  /// 各服务商的默认地址与模型，选中后自动填入，减少手输错误。
  ///
  /// 文本与语音预设分别填写，跨服务不会复用文本密钥。
  static const _providerPresets = <String, Map<String, String>>{
    'trial': {
      'base': String.fromEnvironment('TRIAL_URL'),
      'chat': 'trial-chat',
      'asr': 'trial-asr',
    },
    'deepseek': {
      'base': 'https://api.deepseek.com/v1',
      'chat': 'deepseek-flash',
      'asr': '',
    },
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _baseUrl.dispose();
    _chatModel.dispose();
    _embeddingModel.dispose();
    _asrModel.dispose();
    _asrBaseUrl.dispose();
    _asrKeyCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool refreshConfig = true}) async {
    final cfg = await slf.jobs.config();
    final textKey = cfg.isExperience ? null : await slf.jobs.apiKey();
    final asrKey = cfg.isExperience || cfg.provider == 'trial'
        ? null
        : await slf.credentials.read(CredentialStore.asrKeyKey);
    if (refreshConfig) {
      _personal = null;
      _ownText = null;
      _ownAsr = null;
      if (cfg.isExperience) {
        final saved = await slf.credentials.read('personal_route');
        if (saved != null) {
          try {
            final m = jsonDecode(saved) as Map<String, dynamic>;
            _personal = ServiceConfig(
              provider: m['provider'],
              baseUrl: m['base_url'],
              chatModel: m['chat_model'],
              asrBaseUrl: m['asr_base_url'],
              asrModel: m['asr_model'],
              embeddingModel: m['embedding_model'],
            );
            _ownText = await slf.credentials.read(CredentialStore.apiKeyKey);
            _ownAsr = await slf.credentials.read(CredentialStore.asrKeyKey);
          } catch (_) {
            _personal = null;
          }
        }
      }
    }
    final consents = await slf.settings.consents();
    final history = await slf.settings.consentHistory();
    final calls = await slf.settings.recentCalls(limit: 12);
    if (!mounted) return;
    setState(() {
      if (refreshConfig) {
        _savedConfig = cfg;
        _savedKey = textKey;
        _savedAsrKey = asrKey;
        _provider = _providers.containsKey(cfg.provider)
            ? cfg.provider
            : 'openai-compatible';
        _baseUrl.text = cfg.baseUrl;
        _chatModel.text = cfg.chatModel;
        _embeddingModel.text = cfg.embeddingModel;
        _asrModel.text = cfg.asrModel;
        _asrBaseUrl.text = cfg.asrBaseUrl ?? '';
      }
      _consents = consents;
      _history = history;
      _calls = calls;
      _loading = false;
    });
  }

  ServiceConfig get _cfg => _experience
      ? ServiceConfig.experience
      : ServiceConfig(
          provider: _provider,
          baseUrl: _baseUrl.text.trim(),
          chatModel: _chatModel.text.trim().isEmpty
              ? 'deepseek-chat'
              : _chatModel.text.trim(),
          embeddingModel: _embeddingModel.text.trim().isEmpty
              ? 'dream-embed-v1'
              : _embeddingModel.text.trim(),
          asrModel: _asrModel.text.trim(),
          asrBaseUrl: _asrBaseUrl.text.trim(),
        );

  String? _textKey(ServiceConfig cfg) => cfg.isExperience
      ? null
      : _keyCtrl.text.trim().isNotEmpty
      ? _keyCtrl.text.trim()
      : cfg.provider == _savedConfig?.provider &&
            ServiceConfig.sameOrigin(_savedConfig?.baseUrl ?? '', cfg.baseUrl)
      ? _savedKey
      : cfg.provider == _personal?.provider &&
            ServiceConfig.sameOrigin(_personal!.baseUrl, cfg.baseUrl)
      ? _ownText
      : null;

  String? _audioKey(ServiceConfig cfg) =>
      cfg.isExperience || cfg.provider == 'trial'
      ? null
      : _asrKeyCtrl.text.trim().isNotEmpty
      ? _asrKeyCtrl.text.trim()
      : ServiceConfig.sameOrigin(
          _savedConfig?.effectiveAsrBaseUrl ?? '',
          cfg.effectiveAsrBaseUrl,
        )
      ? _savedAsrKey
      : cfg.provider == _personal?.provider &&
            ServiceConfig.sameOrigin(
              _personal!.effectiveAsrBaseUrl,
              cfg.effectiveAsrBaseUrl,
            )
      ? _ownAsr
      : null;

  Future<void> _save() async {
    final cfg = _cfg;
    final suppliedAsrUrl = cfg.asrBaseUrl ?? '';
    if (cfg.provider == 'trial' &&
        (!ServiceConfig.isServiceUrl(cfg.baseUrl) ||
            (_textKey(cfg) ?? '').isEmpty)) {
      Crumbs.show(context, '请填写开发者提供的网关地址与体验码', error: true);
      return;
    }
    if ((cfg.baseUrl.isNotEmpty && !ServiceConfig.isServiceUrl(cfg.baseUrl)) ||
        (suppliedAsrUrl.isNotEmpty &&
            !ServiceConfig.isServiceUrl(suppliedAsrUrl))) {
      Crumbs.show(context, '请填写 HTTPS 服务地址，本机调试可使用 HTTP', error: true);
      return;
    }
    final textKey = _textKey(cfg);
    final asrKey = _audioKey(cfg);
    final previous = _savedConfig;
    final changedService =
        previous == null ||
        cfg.provider != previous.provider ||
        cfg.baseUrl != previous.baseUrl ||
        cfg.effectiveAsrBaseUrl != previous.effectiveAsrBaseUrl;
    setState(() => _saving = true);
    try {
      await slf.db.transaction(() async {
        if (changedService) {
          for (final scope in const [
            'asr',
            'text',
            'image',
            'background',
            'embedding',
          ]) {
            await slf.settings.revoke(scope);
          }
        }
        for (final entry in cfg.toJson().entries) {
          await slf.settings.set(
            'service_${entry.key}',
            entry.value as String?,
          );
        }
        if (cfg.isExperience) {
          if (previous != null &&
              const {
                'deepseek',
                'openai-compatible',
              }.contains(previous.provider)) {
            await slf.credentials.write(
              'personal_route',
              jsonEncode(previous.toJson()),
            );
          }
        } else if (cfg.provider == 'trial') {
          await _saveCredential('trial_token', textKey);
        } else {
          await slf.credentials.delete('personal_route');
          await _saveCredential(CredentialStore.apiKeyKey, textKey);
          await _saveCredential(CredentialStore.asrKeyKey, asrKey);
          await slf.credentials.delete('trial_token');
        }
      });
      if (!mounted) return;
      _keyCtrl.clear();
      _asrKeyCtrl.clear();
      await _load();
      if (mounted) {
        Crumbs.show(context, changedService ? '已保存，请重新确认服务授权' : '已保存');
      }
    } catch (_) {
      if (mounted) Crumbs.show(context, '保存失败，请重试', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _saveCredential(String name, String? key) => key == null
      ? slf.credentials.delete(name)
      : slf.credentials.write(name, key);

  /// U01：分别测试文本端点与转写端点。
  Future<void> _test({required _TestKind kind}) async {
    if (!await slf.settings.allows(
      kind == _TestKind.text ? 'text' : 'asr',
      _cfg,
    )) {
      if (mounted) Crumbs.show(context, '请先保存服务地址，并在下方开启相应授权。', error: true);
      return;
    }
    if (!mounted) return;
    if (_provider == 'none') {
      if (!mounted) return;
      Crumbs.show(context, '当前设置为不使用云端服务');
      return;
    }
    setState(() {
      _testing = true;
      if (kind == _TestKind.text) {
        _textResult = null;
      } else {
        _asrResult = null;
      }
    });
    final cfg = _cfg;
    final key = _textKey(cfg);
    final result = kind == _TestKind.text
        ? await slf.client.testText(cfg: cfg, apiKey: key)
        : await slf.client.testTranscription(
            cfg: cfg,
            apiKey: cfg.resolveAsrKey(_audioKey(cfg), key),
          );
    if (!mounted) return;
    setState(() {
      _testing = false;
      if (kind == _TestKind.text) {
        _textResult = result;
      } else {
        _asrResult = result;
      }
    });
  }

  Future<void> _toggleConsent(String scope, bool value) async {
    if (value) {
      if (_savedConfig?.provider != _cfg.provider ||
          _savedConfig?.baseUrl != _cfg.baseUrl ||
          _savedConfig?.effectiveAsrBaseUrl != _cfg.effectiveAsrBaseUrl ||
          (scope == 'asr' ? !_cfg.hasAsr : !_cfg.isConfigured)) {
        Crumbs.show(context, '请先保存有效的服务与模型，再授权。', error: true);
        return;
      }
      if (scope == 'embedding' && _consents['text'] != true) {
        Crumbs.show(context, '请先授权文本处理', error: true);
        return;
      }
      await slf.settings.grant(scope);
    } else {
      await slf.settings.revoke(scope);
    }
    if (!mounted) return;
    setState(() => _consents = {..._consents, scope: value});
    await _load(refreshConfig: false);
  }

  @override
  Widget build(BuildContext context) {
    if (slf.isDemo) {
      return Scaffold(
        appBar: StudioBar(Relic.lamp, title: const Text('演示服务')),
        body: const Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            '演示账号使用本地脚本。语音转写展示固定文稿，整理、问答与续写用于演示交互。不会读取个人密钥或调用云端模型。请切回个人档案配置真实服务。',
            style: DreamType.body,
          ),
        ),
      );
    }
    return Scaffold(
      appBar: StudioBar(
        Relic.lamp,
        title: const Text('AI 服务设置', style: DreamType.pageTitle),
      ),
      body: _loading
          ? const LoadingBox(height: 300)
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
              children: [
                _providerSection(),
                const SizedBox(height: 20),
                if (_experience) _experienceSection() else _keySection(),
                const SizedBox(height: 20),
                _consentSection(),
                const SizedBox(height: 20),
                _outboundSection(),
                const SizedBox(height: 20),
                _historySection(),
                const SizedBox(height: 20),
                _callsSection(),
              ],
            ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton(
            onPressed: _loading || _saving || _testing ? null : _save,
            child: Text(_saving ? '保存中…' : '保存设置'),
          ),
        ),
      ),
    );
  }

  Widget _providerSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('服务商与模型', style: DreamType.label),
        const SizedBox(height: 8),
        DCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DropdownButtonFormField<String>(
                initialValue: _provider,
                decoration: const InputDecoration(labelText: '服务商'),
                items: [
                  for (final e in _providers.entries)
                    DropdownMenuItem(value: e.key, child: Text(e.value)),
                ],
                onChanged: (v) {
                  final next = v ?? 'mock';
                  final preset = _providerPresets[next];
                  setState(() {
                    _provider = next;
                    _balance = null;
                    _keyCtrl.clear();
                    _asrKeyCtrl.clear();
                    _asrBaseUrl.clear();
                    _asrModel.clear();
                    _textResult = null;
                    _asrResult = null;
                    _embeddingModel.text = next == 'trial' ? 'trial-embed' : '';
                    _baseUrl.clear();
                    _chatModel.clear();
                    if (preset != null) {
                      _baseUrl.text = preset['base'] ?? '';
                      _chatModel.text = preset['chat'] ?? '';
                      _asrModel.text = preset['asr'] ?? '';
                    }
                    final own = _personal;
                    if (own != null && next == own.provider) {
                      _baseUrl.text = own.baseUrl;
                      _chatModel.text = own.chatModel;
                      _asrModel.text = own.asrModel;
                      _asrBaseUrl.text = own.asrBaseUrl ?? '';
                      _embeddingModel.text = own.embeddingModel;
                    }
                  });
                },
              ),
              if (!_experience) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _baseUrl,
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '服务地址（OpenAI 兼容，含 /v1）',
                    hintText: 'http://10.0.2.2:8787/v1',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _chatModel,
                  readOnly: _provider == 'trial',
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: '文本模型'),
                ),
                if (_provider == 'deepseek' ||
                    _provider == 'openai-compatible') ...[
                  const SizedBox(height: 12),
                  TextButton.icon(
                    onPressed: _saving || _testing
                        ? null
                        : () {
                            setState(() {
                              if (!ServiceConfig.sameOrigin(
                                _asrBaseUrl.text,
                                'https://api.siliconflow.cn/v1',
                              )) {
                                _asrKeyCtrl.clear();
                              }
                              _asrBaseUrl.text =
                                  'https://api.siliconflow.cn/v1';
                              _asrModel.text = 'FunAudioLLM/SenseVoiceSmall';
                              _asrResult = null;
                            });
                          },
                    icon: const Icon(Icons.mic_none, size: 18),
                    label: const Text('填入硅基流动语音配置'),
                  ),
                  const Text('语音密钥单独填写。仅用文字解梦时可跳过。', style: DreamType.small),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: _asrModel,
                  readOnly: _provider == 'trial',
                  autocorrect: false,
                  decoration: const InputDecoration(labelText: '语音转写模型'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _asrBaseUrl,
                  enabled: _provider != 'trial',
                  keyboardType: TextInputType.url,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '语音服务地址',
                    helperText: '留空时将使用文本服务地址',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _embeddingModel,
                  readOnly: _provider == 'trial',
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: '向量模型（可选，用于云端精排）',
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _queryBalance() async {
    setState(() {
      _testing = true;
      _balance = null;
    });
    try {
      final id = await slf.credentials.experienceKey();
      final left = await slf.client.experienceQuota(id);
      if (mounted && _experience)
        setState(
          () => _balance =
              '${left.day} 可用额度\n文本剩 ${left.text} 次 · 转写剩 ${left.audio} 次',
        );
    } catch (_) {
      if (mounted && _experience)
        setState(() => _balance = '暂时无法查询，请检查网络后重试。未扣除额度。');
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  Widget _experienceSection() {
    final saved = _savedConfig?.isExperience == true;
    return DCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('每日体验额度', style: DreamType.section),
          const SizedBox(height: 12),
          for (final row in const [
            (Icons.auto_awesome_outlined, 'DeepSeek 文本', '12 次'),
            (Icons.mic_none_rounded, '硅基流动转写', '4 次'),
          ])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Icon(row.$1, color: DreamColors.moon, size: 20),
                  const SizedBox(width: 10),
                  Expanded(child: Text(row.$2, style: DreamType.body)),
                  Text(row.$3, style: DreamType.label),
                ],
              ),
            ),
          const Divider(height: 24),
          const Text(
            '无需密钥。首次使用时分别授权，开发者网关会把所选文字或录音转交对应服务。录音每段最多 90 秒、1 MiB。',
            style: DreamType.small,
          ),
          const SizedBox(height: 8),
          const Text(
            '整理通常用 1 次文本，个性化解梦通常用 2 至 3 次。按转发请求计数，失败和重试也可能计入。',
            style: DreamType.small,
          ),
          const SizedBox(height: 8),
          const Text(
            '每次安装的日额度在北京时间零点重置。共享网络和全站另有上限，月额度下月恢复。可随时切换到自己的 API。',
            style: DreamType.small,
          ),
          const SizedBox(height: 14),
          if (saved) ...[
            if (_balance != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(_balance!, style: DreamType.body),
              ),
            OutlinedButton.icon(
              onPressed: _testing || _saving ? null : _queryBalance,
              icon: const Icon(Icons.refresh_rounded),
              label: Text(_testing ? '正在查询…' : '查询剩余额度'),
            ),
            const Text(
              '查询只发送随机安装标识，不含梦或录音，不扣次数。网关以标识和网络地址的摘要计数。',
              style: DreamType.small,
            ),
          ] else
            const Text('点底部保存即可启用，首次使用时再授权。', style: DreamType.body),
        ],
      ),
    );
  }

  Widget _keySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_provider == 'trial' ? '体验码' : '密钥', style: DreamType.label),
        if (_provider == 'trial')
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text(
              '使用开发者提供的地址和短期体验码。额度按请求计算，测试也会消耗额度。先保存，再授权。切换服务请重新填写凭据。',
              style: DreamType.small,
            ),
          ),
        const SizedBox(height: 8),
        DCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.lock_outline,
                    size: 16,
                    color: DreamColors.textDim,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    '已保存：${CredentialStore.mask(_textKey(_cfg))}',
                    style: DreamType.small,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _keyCtrl,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: _provider == 'trial' ? '短期体验码' : '文本服务密钥',
                  helperText: '更换服务站点时需要重新填写',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _asrKeyCtrl,
                enabled: _provider != 'trial',
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: '语音服务密钥',
                  helperText: '已保存 ${CredentialStore.mask(_audioKey(_cfg))}',
                ),
              ),
              const SizedBox(height: 12),
              // U01：转写与文本是两个端点，必须分别测试。
              // 很多兼容接口的聊天能用，但根本没有语音转写端点。
              Wrap(
                spacing: 12,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _testing || _saving
                        ? null
                        : () => _test(kind: _TestKind.text),
                    icon: const Icon(Icons.chat_bubble_outline, size: 18),
                    label: const Text('测试文本'),
                  ),
                  OutlinedButton.icon(
                    onPressed: _testing || _saving
                        ? null
                        : () => _test(kind: _TestKind.asr),
                    icon: const Icon(Icons.mic_none, size: 18),
                    label: const Text('测试转写'),
                  ),
                ],
              ),
              if (_testing)
                const Padding(
                  padding: EdgeInsets.only(top: 10),
                  child: TaskProgress(label: '正在测试端点'),
                )
              else if (_textResult != null || _asrResult != null) ...[
                const SizedBox(height: 10),
                if (_textResult != null) _resultRow('文本', _textResult!),
                if (_asrResult != null) _resultRow('转写', _asrResult!),
              ],
            ],
          ),
        ),
      ],
    );
  }

  /// 单行测试结果：端点、模型、耗时、错误类型与建议操作。
  Widget _resultRow(String label, ConnectivityResult r) {
    final color = r.ok ? DreamColors.success : DreamColors.error;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: DreamColors.raised,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  r.ok ? Icons.check_circle_outline : Icons.error_outline,
                  size: 16,
                  color: color,
                ),
                const SizedBox(width: 6),
                Text(
                  '$label端点${r.ok ? '可用' : '不可用'}',
                  style: DreamType.small.copyWith(color: color),
                ),
                const Spacer(),
                Text('${r.elapsedMs} ms', style: DreamType.small),
              ],
            ),
            const SizedBox(height: 6),
            Text('端点：${r.endpoint}', style: DreamType.small),
            Text('模型：${r.model}', style: DreamType.small),
            if (!r.ok) ...[
              Text('错误：${r.errorLabel}', style: DreamType.small),
              Text('建议：${r.actionHint}', style: DreamType.small),
            ],
          ],
        ),
      ),
    );
  }

  Widget _consentSection() {
    const scopes = [
      ('asr', '音频转写', '整段录音会发送到服务做语音识别，音频可能包含说出口的姓名。'),
      ('text', '文本处理', '经确认的梦会发送到服务做整理、观察与续写。首次整理可能包含姓名或地点。'),
      ('embedding', '向量检索', '点击云端精排时，发送搜索词及最多 8 条候选片段。关掉后仍可本地查找。'),
      ('background', '自动续跑', '应用打开时自动重试，重新打开后恢复队列。'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('分阶段授权', style: DreamType.label),
        const SizedBox(height: 8),
        DCard(
          child: Column(
            children: [
              for (final (scope, title, desc) in scopes)
                if (!_experience || scope != 'embedding')
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _consents[scope] ?? false,
                    title: Text(title),
                    subtitle: Text(desc, style: DreamType.small),
                    onChanged: (v) => _toggleConsent(scope, v),
                  ),
              const Divider(),
              Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    '切换服务或修改服务地址后，所有授权会被撤销，需要重新确认。',
                    style: DreamType.small,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _outboundSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('出站提示：每次只发送下列内容', style: DreamType.label),
        const SizedBox(height: 8),
        DCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: const [
              KeyValueRow(label: '语音转写', value: '本次录音音频（需“音频转写”授权）'),
              KeyValueRow(label: '结构化整理', value: '校对后的文本（需“文本处理”授权）'),
              KeyValueRow(label: '个人观察', value: '编号后的证据片段（最多 5 条）'),
              KeyValueRow(label: '内容分类', value: '最小必要片段（不使用分类时跳过）'),
              KeyValueRow(label: '续写与卡片', value: '当前这场梦的原文'),
              Divider(),
              SizedBox(height: 8),
              InlineHint(
                '示例梦、未确认草稿、密钥、原始服务响应与日志原文都不会外发；'
                '授权测试会发送内置样例。',
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _historySection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('授权记录', style: DreamType.label),
        const SizedBox(height: 8),
        DCard(
          child: _history.isEmpty
              ? const Text('还没有授权记录', style: DreamType.small)
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final h in _history.take(8))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(_formatHistory(h), style: DreamType.small),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  Widget _callsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('最近的调用（只记录技术元数据）', style: DreamType.label),
        const SizedBox(height: 8),
        DCard(
          child: _calls.isEmpty
              ? const Text('还没有调用记录', style: DreamType.small)
              : Column(
                  children: [
                    for (final c in _calls)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Icon(
                              (c['status'] as String?) == 'ok'
                                  ? Icons.check_circle_outline
                                  : Icons.error_outline,
                              size: 14,
                              color: (c['status'] as String?) == 'ok'
                                  ? DreamColors.success
                                  : DreamColors.error,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                '${c['feature']} · ${c['model'] ?? '—'}',
                                style: DreamType.small,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              '${c['duration_ms'] ?? 0}ms'
                              '${(c['error_code'] ?? '') == '' ? '' : ' · ${c['error_code']}'}',
                              style: DreamType.small.copyWith(fontSize: 12),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
        ),
      ],
    );
  }

  static String _formatHistory(String raw) {
    final parts = raw.split('|');
    if (parts.length < 3) return raw;
    final at = DateTime.tryParse(parts[0])?.toLocal();
    final stamp = at == null
        ? parts[0]
        : '${at.month}月${at.day}日 ${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
    final scope = switch (parts[1]) {
      'asr' => '音频转写',
      'text' => '文本处理',
      'image' => '配图生成',
      'background' => '自动续跑',
      _ => parts[1],
    };
    final action = parts[2] == 'granted' ? '授权' : '撤销';
    return '$stamp  $scope $action';
  }
}
