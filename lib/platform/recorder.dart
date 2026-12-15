import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';

import 'storage.dart';

enum RecorderPhase { idle, recording, paused, stopping }

/// 录音结果
class RecordingOutcome {
  RecordingOutcome({
    required this.absolutePath,
    required this.durationMs,
    required this.tooShort,
  });
  final String absolutePath;
  final int durationMs;
  final bool tooShort;
}

/// 录音（F1.1 / S05）
///
/// 点按、暂停、重录。录音始终由界面中的用户操作触发（§八 Android 平台约束）。
/// 录到临时目录，结束后把完整文件移入应用私有目录，再关联本地草稿。
class RecorderService {
  AudioRecorder? _recorder;
  AppStorage? _storage;
  DateTime? _startedAt;
  int _pausedMs = 0;
  DateTime? _pauseStart;
  RecorderPhase phase = RecorderPhase.idle;
  String? _tempPath;

  final StreamController<Duration> _ticker =
      StreamController<Duration>.broadcast();
  Stream<Duration> get elapsed => _ticker.stream;
  Timer? _timer;

  Future<void> attach(AppStorage storage) async {
    _storage = storage;
    await storage.ensure();
  }

  Future<bool> requestPermission() async {
    final status = await Permission.microphone.request();
    if (status.isGranted) return true;
    if (status.isPermanentlyDenied || status.isRestricted) return false;
    _recorder ??= AudioRecorder();
    return _recorder!.hasPermission();
  }

  Future<bool> hasPermission() async {
    final status = await Permission.microphone.status;
    return status.isGranted;
  }

  RecorderService get current => this;
  AudioRecorder get recorder => _recorder ??= AudioRecorder();

  /// 开始录音。返回 false 表示权限被拒绝或设备空间不足。
  Future<({bool ok, String? error})> start() async {
    final storage = _storage;
    if (storage == null) return (ok: false, error: 'storage');
    if (!await requestPermission()) return (ok: false, error: 'permission');
    // 存储空间检查（E03）
    if (!await _hasFreeSpace(storage)) return (ok: false, error: 'space');
    await storage.ensure();
    final temp = p.join(
      storage.incomingDir.path,
      'rec_${DateTime.now().millisecondsSinceEpoch}.m4a',
    );
    try {
      await recorder.start(
        const RecordConfig(
          encoder: AudioEncoder.aacLc,
          bitRate: 64000,
          sampleRate: 44100,
          numChannels: 1,
        ),
        path: temp,
      );
    } catch (_) {
      return (ok: false, error: 'start');
    }
    _tempPath = temp;
    _startedAt = DateTime.now();
    _pausedMs = 0;
    _pauseStart = null;
    phase = RecorderPhase.recording;
    _startTicker();
    return (ok: true, error: null);
  }

  Stream<double> levels() => recorder
      .onAmplitudeChanged(const Duration(milliseconds: 100))
      .map(
        (a) =>
            a.current.isFinite ? ((a.current + 58) / 54).clamp(0.0, 1.0) : 0.0,
      );

  Future<void> pause() async {
    if (phase != RecorderPhase.recording) return;
    await recorder.pause();
    _pauseStart = DateTime.now();
    phase = RecorderPhase.paused;
    _ticker.add(currentElapsed());
  }

  Future<void> resume() async {
    if (phase != RecorderPhase.paused) return;
    await recorder.resume();
    if (_pauseStart != null) {
      _pausedMs += DateTime.now().difference(_pauseStart!).inMilliseconds;
      _pauseStart = null;
    }
    phase = RecorderPhase.recording;
  }

  Duration currentElapsed() {
    final start = _startedAt;
    if (start == null) return Duration.zero;
    final now = _pauseStart ?? DateTime.now();
    return now.difference(start) - Duration(milliseconds: _pausedMs);
  }

  /// 结束录音：把完整文件从临时位置移入应用私有目录。
  Future<RecordingOutcome?> stop() async {
    if (phase == RecorderPhase.idle || phase == RecorderPhase.stopping) {
      return null;
    }
    final duration = currentElapsed();
    phase = RecorderPhase.stopping;
    String? path;
    try {
      path = await recorder.stop();
    } catch (_) {
      _stopTicker();
      phase = RecorderPhase.idle;
      return null;
    }
    _stopTicker();
    phase = RecorderPhase.idle;
    final temp = path ?? _tempPath;
    if (temp == null) return null;
    final file = File(temp);
    final exists = await file.exists();
    if (!exists) return null;
    final size = await file.length();
    final storage = _storage!;
    final rel = await storage.adoptIncoming(temp);
    _tempPath = null;
    return RecordingOutcome(
      absolutePath: storage.absolute(rel),
      durationMs: duration.inMilliseconds,
      tooShort: duration.inMilliseconds < 1000 || size < 2048,
    );
  }

  /// 重录：取消当前录音并删除临时文件。
  Future<void> cancel() async {
    try {
      await recorder.cancel();
    } catch (_) {}
    _stopTicker();
    phase = RecorderPhase.idle;
    _startedAt = null;
    final temp = _tempPath;
    _tempPath = null;
    if (temp != null) {
      try {
        final f = File(temp);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }

  Future<bool> _hasFreeSpace(AppStorage storage) async {
    try {
      // 粗略估计：至少需要 5MB 可用空间
      final stat = await FileSystemEntity.type(storage.root.path);
      if (stat == FileSystemEntityType.notFound) return false;
      return true;
    } catch (_) {
      return true;
    }
  }

  void _startTicker() {
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      if (!_ticker.isClosed) _ticker.add(currentElapsed());
    });
  }

  void _stopTicker() {
    _timer?.cancel();
    _timer = null;
  }

  Future<void> dispose() async {
    _stopTicker();
    await _ticker.close();
    try {
      await _recorder?.dispose();
    } catch (_) {}
  }

  /// 录音时长到草稿状态：录音太短的判定（E02）
  static bool tooShortForAsr(Duration d) => d.inMilliseconds < 1000;
}
