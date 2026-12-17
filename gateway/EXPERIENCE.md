# 梦境档案员 0.5.4 体验网关运维说明

## 使用方法

使用个人档案。点记梦页的「开发者免费体验」或「我的 → AI 服务设置」可查询余额。授权转写后可提交录音，校对再整理。保存一场梦后，在「读梦 → AI 个性化解梦」预览勾选的内容并确认。保留了 DeepSeek、OpenAI 兼容服务、单独语音服务、体验码网关以及不使用云端服务的选项。林屿演示账号继续在本机运行。

## 运行位置

- 应用使用 https://218.197.118.44/dream-api/v1 。Nginx 在 443 端口终止 TLS，原 8290 端口的下载站未修改。Python 进程只监听 127.0.0.1 的 18754 端口。系统服务 dream-trial 已启用开机启动。
- 体验端点单独信任 APK 的 assets/dream-gateway.pem。证书对应服务器 IP，当前有效期到北京时间 2029 年 12 月 16 日 16 时 55 分。浏览器默认不信任它，无需在手机安装证书。更换 IP、私钥或证书前，先发兼容新旧端点或证书的客户端。请勿关闭证书验证。
- 固定文本服务为 DeepSeek 的 deepseek-flash，固定语音服务为硅基流动的 FunAudioLLM/SenseVoiceSmall。网关仅允许预置提示模板，重新组装请求，限制输入和输出，禁用自定义工具和上游地址。免费服务不包含向量、配图或账号同步。
- 客户端随机生成安装标识，无需注册。它只用于限额，不能证明用户身份。清除应用数据或重装可能产生新标识。多人共用校园网出口也可能提前触及共享上限。若扩展到公开运营，建议增加经验证的身份或设备证明并在供应商侧单独设置预算。

## 额度与费用

| 范围 | 文本请求 | 语音请求 |
| --- | ---: | ---: |
| 每次安装每天 | 12 | 4 |
| 每个公网地址每天 | 96 | 24 |
| 全站每天 | 240 | 60 |
| 全站每自然月 | 3000 | 600 |

按北京时间零点或每月第一天零点切换计数周期。客户端显示四项中可用次数的最小值。查询不扣次，允许转发前原子预扣一次，上游失败、重试可能占用次数。一次完整解梦需要分类和生成，校验失败最多补写一次。全站最多同时处理 6 个请求，同一地址每分钟平均限 25 次，短时允许突发。语音按文件体积和容器标记的时长检查，单段上限 1 MiB、90 秒。文本请求体最多 32 KiB，用户内容最多一万字符，输出最多 1600 tokens。以上为请求上限，实际费用仍取决于具体用量、上游计价和其他渠道的使用。

## 数据与权限

- 开发者密钥保存在服务器 /etc/dream-trial 下的 chat、asr 文件，权限为 0600。pepper 是随机计数密钥。systemd 通过 LoadCredential 交给低权限进程。个人 API 密钥只交给用户选定的服务。
- 体验网关在内存处理原始录音、所选片段和模型内容。该站点关闭访问日志，计数库只保存周期、类型、次数以及安装标识和 IP 的带密钥摘要或全站汇总。下次计费请求清理过期周期。上游供应商的数据处理政策另行适用。
- 语音和文本独立授权，可撤销。语音可能含真实姓名，个人解梦预览也可能包含身份信息。撤销不能撤回已经转发的请求。

## 管理命令

在服务器终端检查状态、累计请求和证书。下列命令不读取任何凭据值。

```sh
systemctl is-active dream-trial
systemctl is-enabled dream-trial
sudo curl -fsS --cacert /etc/dream-trial/tls.pem https://218.197.118.44/dream-api/v1/health
sudo openssl x509 -in /etc/dream-trial/tls.pem -noout -dates
sudo python3 -c "import sqlite3; print(sqlite3.connect('file:/var/lib/dream-trial/usage.db?mode=ro',uri=True).execute('SELECT period,kind,n FROM counts WHERE grp=?',('all',)).fetchall())"
```

在两家供应商控制台分别新建密钥，在受信任的服务器交互终端运行下面的命令。依次粘贴文本和语音密钥，输入不回显。重启后用虚拟素材验证两项服务，最后撤销旧密钥。轮换上游密钥无需更新 APK。若怀疑主机访问凭据暴露，先更换主机登录凭据并核查访问记录。

```sh
sudo python3 /opt/dream-trial/input_keys.py
sudo systemctl restart dream-trial
```

停止体验使用 `sudo systemctl disable --now dream-trial`，恢复使用 `sudo systemctl enable --now dream-trial`。这不影响本地梦库或用户自接 API。

## 维护与验证

部署文件来自源码 gateway 目录。trial.py、experience.py、experience_prompts.json、input_keys.py 由 root 安装在 /opt/dream-trial。dream-trial.conf 位于 /etc/nginx/conf.d，dream-trial.service 位于 /etc/systemd/system。仅修改额度时编辑 experience.py 的 CAPS 并重启服务，客户端展示的名义上限也需要同步修改。更新模板时注意已发布客户端的兼容性。服务单元修改后执行 daemon-reload。Nginx 修改后先 nginx -t 再 reload。

在项目根目录执行 `python -m unittest discover -s gateway` 和 `flutter test` 可离线回归。可选的 `flutter test tool/experience_probe.dart` 会经真实网关发送虚拟素材，消耗一次语音和三至四次文本额度。不要用真实档案替换探针数据。

401 表示标识格式不正确，402 表示可用次数不足，413 表示输入过大或语音超时，429 表示请求过于频繁或服务繁忙，502 或 503 提示检查上游与服务运行状态。上游失败详情不会直接返回应用。
