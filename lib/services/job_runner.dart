import 'dart:async';
import 'dart:io';

import '../ai/client.dart';
import '../ai/errors.dart';
import '../ai/prompts.dart';
import '../ai/validation.dart';
import '../core/events.dart';
import '../core/models.dart';
import '../core/time.dart';
import '../data/dream_repository.dart';
import '../data/settings_repository.dart';
import '../platform/credentials.dart';
import '../platform/storage.dart';

/// 阶段任务结果
class JobResult {
  JobResult({
    required this.ok,
    this.message,
    this.pausedReason,
    this.permanent = false,
  });

  final bool ok;
  final String? message;
  final String? pausedReason;

  /// 不可重试（需用户手动处理：无授权、密钥错误、额度不足）。
  final bool permanent;
}

/// 离线队列与重试（F1.4 / §六 状态与重试）
///
/// - 断网等待；瞬态错误退避且每阶段最多自动尝试 3 次；
/// - 无授权、密钥错误或额度用尽时暂停并显示原因；
/// - 每场梦每阶段用一条唯一任务，后台与手动重试共享同一入口；
/// - 用 revision 与任务标识校验写回，拒收旧响应。
class JobRunner {
  JobRunner({
    required this.dreams,
    required this.settings,
    required this.client,
    required this.credentials,
    required this.storage,
    required this.events,
  });

  final DreamRepository dreams;
  final SettingsRepository settings;
  final AiClient client;
  final CredentialStore credentials;
  final AppStorage storage;
  final AppEvents events;

  final Set<int> _running = {};
  final Map<int, Timer> _retryTimers = {};
  bool _disposed = false;
  final StreamController<int> _changed = StreamController<int>.broadcast();

  /// 队列变化时发出梦 ID。
  Stream<int> get changed => _changed.stream;
  bool isRunning(int dreamId) => _running.contains(dreamId);

  Future<ServiceConfig> config() async {
    final all = await settings.allSettings();
    return ServiceConfig(
      provider: all['service_provider'] ?? 'mock',
      baseUrl: all['service_base_url'] ?? '',
      chatModel: all['service_chat_model'] ?? 'deepseek-chat',
      embeddingModel: all['service_embedding_model'] ?? 'dream-embed-v1',
      asrModel: all['service_asr_model'] ?? '',
      asrBaseUrl: all['service_asr_base_url'],
    );
  }

  Future<String?> apiKey() async {
    final provider = await settings.get('service_provider');
    if (provider == 'experience') return credentials.experienceKey();
    return credentials.read(
      provider == 'trial' ? 'trial_token' : CredentialStore.apiKeyKey,
    );
  }

  Future<(ServiceConfig, String?)> asrConfigAndKey() =>
      settings.db.transaction(() async {
        final cfg = await config();
        final own = cfg.isExperience || cfg.provider == 'trial'
            ? null
            : await credentials.read(CredentialStore.asrKeyKey);
        return (cfg, cfg.resolveAsrKey(own, await apiKey()));
      });

  /// 主入口：推进一场梦的下一阶段。
  Future<JobResult> advance(
    int dreamId, {
    bool manual = false,
    String? overrideText,
    bool transcribe = false,
  }) async {
    if (_disposed || !_running.add(dreamId)) {
      return JobResult(ok: false, message: '该任务正在执行');
    }
    _retryTimers.remove(dreamId)?.cancel();
    _changed.add(dreamId);
    try {
      final dream = await dreams.byId(dreamId);
      if (dream == null) return JobResult(ok: false, message: '梦条目不存在');
      // A retry is bound to a specific operation even if the draft is in review.
      if (transcribe && dream.status != DreamStatus.ready) {
        if ((dream.audioPath ?? '').isEmpty)
          return JobResult(ok: false, message: '缺少录音文件');
        return await _runAsr(dream, manual: manual);
      }
      if (dream.status != DreamStatus.ready && overrideText != null) {
        return await _runExtract(
          dream,
          manual: manual,
          overrideText: overrideText,
        );
      }
      switch (dream.status) {
        case DreamStatus.localDraft:
        case DreamStatus.recording:
        case DreamStatus.pendingAsr:
          return await _runAsr(dream, manual: manual);
        case DreamStatus.pendingAi:
        case DreamStatus.review:
          return await _runExtract(
            dream,
            manual: manual,
            overrideText: overrideText,
          );
        case DreamStatus.ready:
          return JobResult(ok: true, message: '已入库');
      }
    } on FileSystemException {
      return JobResult(ok: false, message: '读取录音失败，请重试或改用文字', permanent: true);
    } finally {
      _running.remove(dreamId);
      if (!_disposed) _changed.add(dreamId);
    }
  }

  /// 只有在允许后台续跑时才恢复队列，持久化的退避时间跨启动生效。
  Future<void> resumePending() async {
    if (_disposed || !await settings.consented('background')) return;
    final rows = await dreams.db.query(
      "SELECT * FROM dreams WHERE is_sample = 0 AND status IN ('local_draft','pending_asr','pending_ai')",
    );
    for (final row in rows) {
      final dream = DreamRepository.mapDream(row);
      final job = DreamJob.tryParse(dream.jobJson);
      if (job?.pausedReason != null ||
          (job?.attempts ?? 0) >= DreamJob.maxAutoAttempts) {
        continue;
      }
      final scheduled = DateTime.tryParse(job?.nextRetryAt ?? '');
      if (scheduled != null && scheduled.isAfter(DateTime.now())) {
        _scheduleRetry(dream, job!);
      } else if (!_disposed && await settings.consented('background')) {
        await advance(dream.id);
      }
    }
  }

  Future<JobResult> _runAsr(Dream dream, {required bool manual}) async {
    final path = dream.audioPath;
    if (path == null || path.isEmpty) {
      if (dream.text.trim().isNotEmpty) {
        return _runExtract(dream, manual: manual);
      }
      await dreams.setJobState(dream, DreamStatus.review);
      return JobResult(ok: false, message: '没有可转写的音频', permanent: true);
    }

    final job = _nextAttempt(dream, 'asr', manual);
    if (job == null) return _needsManualRetry();
    final file = File(storage.absolute(path));
    final (cfg, key) = await asrConfigAndKey();
    if (!await settings.consented('asr')) {
      return _pauseUnauthorized(dream, job, DreamStatus.localDraft, '音频转写');
    }
    if (!await dreams.setJobState(dream, DreamStatus.pendingAsr, job: job)) {
      return _staleResult();
    }
    try {
      if (cfg.isExperience &&
          (dream.audioDurationMs > 90000 ||
              await file.length() > 1024 * 1024)) {
        throw AiException(AiErrorCode.badResponse, status: 413);
      }
      final asr = await client.transcribe(
        cfg: cfg,
        apiKey: key,
        audio: await file.readAsBytes(),
        filename: file.uri.pathSegments.last,
        language: 'zh',
        prompt: '以下是一段中文梦境口述。',
      );
      if (asr.isEmpty) {
        await dreams.setJobState(
          dream,
          DreamStatus.localDraft,
          job: job.copyWith(pausedReason: 'empty_asr', lastError: 'E05'),
        );
        return JobResult(ok: false, message: 'E05', permanent: true);
      }
      final accepted = await dreams.acceptAsrResult(
        id: dream.id,
        expectedRevision: dream.revision,
        raw: asr.text,
        spans: asr
            .lowConfidenceSpans()
            .map((s) => LowConfSpan(start: s.start, end: s.end))
            .toList(),
      );
      return accepted ? JobResult(ok: true, message: '转写完成') : _staleResult();
    } on FileSystemException {
      await dreams.setJobState(
        dream,
        DreamStatus.localDraft,
        job: job.copyWith(pausedReason: 'audio_unavailable'),
      );
      return JobResult(ok: false, message: '读取录音失败，请重试或改用文字', permanent: true);
    } on AiException catch (e) {
      return _handleFailure(
        dream,
        job,
        e,
        pending: DreamStatus.pendingAsr,
        fallback: DreamStatus.localDraft,
      );
    }
  }

  Future<JobResult> _runExtract(
    Dream dream, {
    required bool manual,
    String? overrideText,
  }) async {
    final text = (overrideText ?? dream.text).trim();
    if (text.isEmpty) {
      await dreams.setJobState(dream, DreamStatus.review);
      return JobResult(ok: false, message: '没有文本可整理', permanent: true);
    }
    if (text != dream.text) {
      final updated = await dreams.saveDraftForExtraction(dream, text);
      if (updated == null) return _staleResult();
      dream = updated;
    }
    final job = _nextAttempt(dream, 'extract', manual);
    if (job == null) return _needsManualRetry();
    final (cfg, key) = await settings.db.transaction(
      () async => (await config(), await apiKey()),
    );
    if (!await settings.consented('text')) {
      return _pauseUnauthorized(dream, job, DreamStatus.review, '文本处理');
    }
    if (!await dreams.setJobState(dream, DreamStatus.pendingAi, job: job)) {
      return _staleResult();
    }
    for (var round = 1; round <= 2; round++) {
      try {
        final raw = await client.chat(
          cfg: cfg,
          apiKey: key,
          system: Prompts.extractSystem,
          user: '材料：\n$text',
          feature: 'extract',
          temperature: 0.2,
        );
        final json = extractJsonObject(raw);
        final proposal = json == null
            ? null
            : ExtractValidator.validate(json, text);
        if (proposal == null) throw AiException(AiErrorCode.invalidSchema);
        final accepted = await dreams.setJobState(
          dream,
          DreamStatus.review,
          proposal: proposal,
        );
        return accepted
            ? JobResult(ok: true, message: '整理完成，待确认')
            : _staleResult();
      } on AiException catch (e) {
        if (e.code == AiErrorCode.invalidSchema && round == 1) {
          final current = await dreams.byId(dream.id);
          if (current?.revision != dream.revision ||
              current?.status != DreamStatus.pendingAi) {
            return _staleResult();
          }
          if (!await settings.consented('text')) {
            return _pauseUnauthorized(dream, job, DreamStatus.review, '文本处理');
          }
          continue;
        }
        return _handleFailure(
          dream,
          job,
          e,
          pending: DreamStatus.pendingAi,
          fallback: DreamStatus.review,
        );
      }
    }
    return JobResult(ok: false, message: 'E07', permanent: true);
  }

  DreamJob? _nextAttempt(Dream dream, String stage, bool manual) {
    final previous = DreamJob.tryParse(dream.jobJson);
    final sameStage = previous?.stage == stage ? previous : null;
    if (!manual &&
        (sameStage?.pausedReason != null ||
            (sameStage?.attempts ?? 0) >= DreamJob.maxAutoAttempts)) {
      return null;
    }
    return DreamJob(
      stage: stage,
      consentVersion: SettingsRepository.consentVersion,
      attempts: manual ? 1 : (sameStage?.attempts ?? 0) + 1,
    );
  }

  Future<JobResult> _pauseUnauthorized(
    Dream dream,
    DreamJob job,
    DreamStatus status,
    String scope,
  ) async {
    await dreams.setJobState(
      dream,
      status,
      job: job.copyWith(pausedReason: 'unauthorized', lastError: '未授权$scope'),
    );
    return JobResult(
      ok: false,
      message: '需要先授权$scope',
      pausedReason: 'unauthorized',
      permanent: true,
    );
  }

  Future<JobResult> _handleFailure(
    Dream dream,
    DreamJob job,
    AiException error, {
    required DreamStatus pending,
    required DreamStatus fallback,
  }) async {
    final retry =
        error.isTransient &&
        job.attempts < DreamJob.maxAutoAttempts &&
        await settings.consented('background');
    final backoff = Duration(seconds: _backoffSeconds(job.attempts));
    final paused = error.status == 413
        ? 'oversize'
        : error.needsUserAction
        ? error.pausedReason
        : null;
    final failure = error.status == 413 ? 'E413' : _friendly(error);
    final nextJob = job.copyWith(
      pausedReason: paused,
      lastError: failure,
      nextRetryAt: retry ? DreamTime.iso(DateTime.now().add(backoff)) : null,
    );
    final status = retry ? pending : fallback;
    if (!await dreams.setJobState(dream, status, job: nextJob)) {
      return _staleResult();
    }
    if (retry) _scheduleRetry(dream, nextJob);
    return JobResult(
      ok: false,
      message: failure,
      pausedReason: paused,
      permanent:
          error.needsUserAction || error.code == AiErrorCode.invalidSchema,
    );
  }

  Future<void> pauseRetry(int id) async {
    _retryTimers.remove(id)?.cancel();
    await dreams.db.transaction(() async {
      final d = await dreams.byId(id);
      final job = DreamJob.tryParse(d?.jobJson);
      if (d == null ||
          job == null ||
          d.status == DreamStatus.ready ||
          job.lastError == null ||
          isRunning(id))
        return;
      await dreams.setJobState(
        d,
        job.stage == 'asr' ? DreamStatus.localDraft : DreamStatus.review,
        job: DreamJob(
          stage: job.stage,
          attempts: job.attempts,
          pausedReason: 'manual_pause',
          lastError: job.lastError,
        ),
      );
    });
  }

  void _scheduleRetry(Dream dream, DreamJob job) {
    if (_disposed) return;
    final deadline = DateTime.parse(job.nextRetryAt!);
    _retryTimers.remove(dream.id)?.cancel();
    _retryTimers[dream.id] = Timer(
      deadline.difference(DateTime.now()),
      () async {
        _retryTimers.remove(dream.id);
        if (_disposed || !await settings.consented('background')) return;
        final current = await dreams.byId(dream.id);
        if (current?.revision != dream.revision ||
            DreamJob.tryParse(current?.jobJson)?.nextRetryAt !=
                job.nextRetryAt) {
          return;
        }
        await advance(dream.id);
      },
    );
  }

  static JobResult _needsManualRetry() =>
      JobResult(ok: false, message: '请手动重试', permanent: true);

  static JobResult _staleResult() =>
      JobResult(ok: false, message: '内容已修改，请重试', permanent: true);

  static int _backoffSeconds(int attempt) =>
      [0, 5, 20, 60][attempt.clamp(0, 3)];

  static String _friendly(AiException e) => switch (e.code) {
    AiErrorCode.invalidSchema => 'E07',
    AiErrorCode.notConfigured => 'E08',
    AiErrorCode.unauthorized => 'E09',
    AiErrorCode.rateLimited => 'E429',
    AiErrorCode.network when e.status == null => 'E04',
    AiErrorCode.quota => 'E10',
    _ => 'E11',
  };

  /// 手动重试在取得同一场梦的执行权后重置次数。
  Future<JobResult> retry(int dreamId) => advance(dreamId, manual: true);

  void dispose() {
    _disposed = true;
    for (final timer in _retryTimers.values) {
      timer.cancel();
    }
    _retryTimers.clear();
    _changed.close();
  }
}
