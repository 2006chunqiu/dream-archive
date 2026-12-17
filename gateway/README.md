# 开发者网关

0.5.4 的免密钥服务使用 [EXPERIENCE.md](EXPERIENCE.md) 中的部署与管理方式。下文仅适用于需要手动签发体验码的独立部署。

# 0.5.0 体验服务

这是面向小规模课程试用的 Python 3.11+ 网关。仅监听本机回环地址，未发布公网服务。应用内可切换“开发者限额体验”与自配服务。演示账号不会调用此网关。

## 服务端配置

1. 给网关独立的服务账号和可写数据目录。用服务管理器的私密环境配置注入下列变量。不要写入 APK、仓库或命令行历史。
2. CHAT_BASE、ASR_BASE、EMBED_BASE 为各自的 OpenAI 兼容服务根地址，包含版本段，例如 https://api.example.org/v1。CHAT_KEY、ASR_KEY、EMBED_KEY 分别是开发者上游密钥。CHAT_MODEL、ASR_MODEL、EMBED_MODEL 指定固定模型名。缺少一组三项时仅关闭对应能力。ASR_FORMAT 默认 verbose_json，可配置 json。上游需支持 multipart 音频。只有本机回环上游可用 HTTP。
3. 设置 TRIAL_DB 为绝对可写文件路径。签发命令和服务必须使用同一文件。服务端目录仅允许当前账号读写。SQLite 仅保存体验码摘要、到期时间和余量。
4. 在 gateway 目录运行下列命令。第二行会输出一次随机体验码，单独交付给体验者。
   
```sh
python3 -m unittest -v
python3 trial.py issue --hours 24 --limit 40
python3 trial.py serve --port 8787
```

5. 外部试用需要在可信域名上终止 HTTPS，反向代理至 127.0.0.1:8787。只开放三个 POST 路径，设置入口连接数和频率限制，音频请求上限 8 MiB、其余 32 KiB。避免记录 Authorization、原文、录音或响应。锁定上游项目预算。网关自身没有公网 TLS、用户管理或滥用检测，不要直接开放内置 HTTP 服务器。
6. 在「我的 → AI 服务设置」选择「开发者限额体验」，地址填写 HTTPS 网关地址并带 /v1，输入体验码，保存后再开启所需授权。也可构建时通过 TRIAL_URL 预填公开地址。未预填任何开发者凭据。

接口为 /v1/chat/completions、/v1/audio/transcriptions 和 /v1/embeddings。通过请求头 Authorization 传 Bearer 体验码。模型由服务端限定，文本上限 1600 个输出 token。按有效凭据发起的尝试扣次，包括测试、上游失败和重试。并发上限 6。无效、过期、用尽、拥挤分别返回 401、403、402、429。云端精排最多 9 次请求。切换到自配服务时重新填写凭据并授权。

## 离线复核

在仓库根目录运行 python -m unittest discover -s gateway -v。tool/live_probe.dart 是可选的本机联调，使用回环端口 18787、BENCH_TOKEN 及 BENCH_FIXTURES 目录中的 probe0.wav 到 probe2.wav，耗费 6 次请求，仅可放入已获准的合成样例。实测过程详见 docs/experiment.json。模型权重不随 APK 或源码分发。
