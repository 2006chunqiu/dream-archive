import 'dart:math' as math;
import 'dart:typed_data';

/// 构建内置的**虚构**短音频，仅用于验证转写端点连通性（U01）。
///
/// 内容为 0.5 秒低振幅正弦音，**不含任何用户录音、不含可辨认语音**。
/// 只在用户主动点「测试转写」时发送一次，用于确认端点地址、模型名、
/// 密钥与语音服务是否匹配。
Uint8List buildProbeAudio() {
  const sampleRate = 16000;
  const sampleCount = sampleRate ~/ 2; // 0.5 秒
  const dataSize = sampleCount * 2;
  final out = Uint8List(44 + dataSize);
  final bd = ByteData.sublistView(out);

  // "RIFF"
  out[0] = 0x52;
  out[1] = 0x49;
  out[2] = 0x46;
  out[3] = 0x46;
  bd.setUint32(4, 36 + dataSize, Endian.little);
  // "WAVE"
  out[8] = 0x57;
  out[9] = 0x41;
  out[10] = 0x56;
  out[11] = 0x45;
  // "fmt "
  out[12] = 0x66;
  out[13] = 0x6D;
  out[14] = 0x74;
  out[15] = 0x20;
  bd.setUint32(16, 16, Endian.little); // subchunk1 size
  bd.setUint16(20, 1, Endian.little); // PCM
  bd.setUint16(22, 1, Endian.little); // mono
  bd.setUint32(24, sampleRate, Endian.little);
  bd.setUint32(28, sampleRate * 2, Endian.little); // byte rate
  bd.setUint16(32, 2, Endian.little); // block align
  bd.setUint16(34, 16, Endian.little); // bits per sample
  // "data"
  out[36] = 0x64;
  out[37] = 0x61;
  out[38] = 0x74;
  out[39] = 0x61;
  bd.setUint32(40, dataSize, Endian.little);

  // 300 Hz、约 -26 dBFS，听感接近静音，但足以被判定为有效音频。
  for (var i = 0; i < sampleCount; i++) {
    final v = (800 * math.sin(2 * math.pi * 300 * i / sampleRate)).round();
    bd.setInt16(44 + i * 2, v, Endian.little);
  }
  return out;
}
