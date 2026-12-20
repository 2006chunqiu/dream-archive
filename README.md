# 梦境档案员

醒来只记得“海边的图书馆”和“一班没赶上的车”？先说下来，稍后再校对。下次搜“海”时，可以找回当时的原话、那晚的睡前打点，以及过去出现过相同意象的梦。

**Android 7.0+ · v0.7.0 晴昼版（构建 23） · Flutter / SQLite / Python**

《数智编程技术基础及应用》个人标志性成果

[GitHub 下载 APK](https://github.com/2006chunqiu/dream-archive/releases/download/v0.7.0/dream-archive-0.7.0.apk) · [手机扫码下载](http://218.197.118.44:8290/dream-archive/) · [课程设计与 30 项功能对照](docs/COURSE.md) · [版本更迭全记录](CHANGELOG.md) · [发布验证](docs/DAYLIGHT.md#验证范围)

[0.7.0 界面变更与验证](docs/DAYLIGHT.md) · 暖白底色、手绘飞鲸与一键录梦。点按页首插画可浏览三维意象。

![五个主页面，依次为记梦、梦库、读梦、创作和我的](docs/screenshots/daylight.png)

截图来自 Android 14 模拟器。首屏为个人档案，其余使用林屿虚构档案，AI 为本地模拟。

## 第一次使用

下载 [0.7.0 发布页](https://github.com/2006chunqiu/dream-archive/releases/tag/v0.7.0) 中的 `dream-archive-0.7.0.apk`，在安卓手机上直接打开，无需解压。升级前建议在「我的 → 数据管理」导出本地副本，保留原应用并覆盖安装。若系统提示签名冲突，请先核对来源和备份。

| 想验证什么 | 操作 | 预期结果 |
| --- | --- | --- |
| 无网也能保存 | 在「记梦」点开始录梦，拒绝麦克风，点「手动写」。输入“我在海边图书馆等一列蓝色火车”，确认保存后关闭并重开 | 在「梦库」搜索“图书馆”，可以读到完整原话 |
| 长期画像与解读 | 「我的 → 体验演示账号 → 读梦 → AI 个性化解梦 → 海上图书馆」。分别试「只选本梦」和「恢复推荐」 | 对比选材，点解读里的引用查看原梦、旧梦、画像、打点和知识卡。退出林屿后演示改动重置 |
| 实际语音与模型 | 切回个人档案，录一段虚构梦境，授权转写、校对并整理。进入「读梦」选定材料，预览后确认发送 | 无需自备密钥即可按额度体验。新用户能看到建立画像还缺的梦数和夜数 |
| 连载和分享 | 在林屿档案进入「创作 → 年报与连载」，选择重复意象“海” | 检查连载的上集摘录。年度图片只包含汇总统计，下方的原梦列表不随图导出 |

**安装包校验**　0.7.0 签名包为 82,865,496 字节，应用 ID 为 `cn.dreamarchive.dream_archive`。以下 SHA-256 对应此版本。

```text
41eba96332fa406a39fd8aaa28d121d16ad5c67d9bf54f93feb4fdb6fff1b033
```

## 一条解读是怎样生成的

1. **先存本机。** 录音与原始转写保留在本机，校对文本单独保存。模型提出标题、情绪和意象，用户决定是否采纳。转写失败可以回听、重试或转手写。
2. **按时间找材料。** 默认回看本梦之前的 90 夜。解读画像至少需要 5 场合格的旧梦，且跨 3 夜。当前夜与之后的梦不计入画像。同夜打点单独配对，事后补记有标识。
3. **让用户选择。** 从个人档案中找回至多 3 个不同夜晚的旧梦，按意象检索至多 5 张资料卡。发送前可取消勾选，或只保留本梦。
4. **核对来源。** 代码检查引用编号、摘录和部分统计数字。报告可回到原始材料，编辑或删除依赖的原梦、打点会撤下已存报告。校验不能保证推断一定成立，解读只供个人回顾。

内置知识快照 `2026.12.17-b` 含 **160 个概念、1,924 个别名、362 张卡和 176 条关系**。其中 70 张符合支持性引用规则，覆盖 59 个概念。只查到馆藏目录时，不补写原文。民俗、星座和历史理论按材料性质展示，不能当成个人诊断或预测。见 [资料快照](assets/kb/kb_snapshot.json) 和 [引用资格判断](lib/data/kb_database.dart)。

## AI 服务、数据与隐私

| 模式 | 使用方式与边界 |
| --- | --- |
| 本地记录 / 林屿演示 | 手写、浏览、搜索和统计可离线使用。林屿有 48 场虚构梦，使用独立内存库与模拟响应。「DeepSeek 实测回放」显示以前保存的虚构样本结果，不发起新请求 |
| 开发者免费体验 | 个人档案分别授权文字和语音。HTTPS 网关将所选文本交给 DeepSeek `deepseek-flash`，音频交给硅基流动 `FunAudioLLM/SenseVoiceSmall`。每个安装标识每天最多 12 次文本、4 次语音，每段最多 90 秒、1 MiB。北京时间零点重置，另受共享额度限制，转发和重试可能计次 |
| 自接 API | 在「我的 → AI 服务与授权 → AI 服务设置」选择 DeepSeek 或 OpenAI 兼容服务。可分别填写文本与语音的地址、模型和密钥。自接费用由所选服务商计收。可选的向量精排和七夜周报编排需要相应的自接服务 |

- 记梦无需注册，没有云同步。录音和文字授权相互独立。提交云端前请核对接收方和将发送的片段，取消无法撤回已发出的请求。
- 梦境卡片先检查敏感项，再预览并确认。修改后需重新复核。自动识别可能遗漏姓名、地点或组合线索。
- 导出的 ZIP **未加密**。恢复只接受本版格式 4 的个人副本和空白档案，解压后最多 24 MiB、1,020 段录音。授权、密钥、AI 解读历史、七日打卡和反馈等不恢复。请保留原件直至核对完成。

## 从源码运行

本版使用 Flutter 3.50.1、Dart 3.14.0、JDK 17 和 Android SDK 36。网关测试使用 Python 3.11 或更高版本。普通 Android 客户端不需要在本机启动网关。

```sh
git clone https://github.com/2006chunqiu/dream-archive.git
cd dream-archive
flutter doctor
flutter pub get --enforce-lockfile
flutter devices
flutter run
```

连接 Android 设备或启动模拟器后运行。正式发布时使用自有签名配置。缺少 `android/key.properties` 和对应签名库时，当前 Gradle 配置会使用调试签名，无法覆盖已安装的正式版。请勿提交密钥、录音或个人数据库。

```sh
flutter test --no-pub -r expanded
python -m unittest discover -s gateway
flutter build apk --release --no-pub
```

APK 位于 `build/app/outputs/flutter-apk/app-release.apk`。以上测试不需要付费模型。单独运行 [真实网关探测](tool/experience_probe.dart) 会发送合成样本并消耗体验额度。部署独立网关前请阅读 [服务配置与限额](gateway/EXPERIENCE.md)。`assets/dream-gateway.pem` 是公开证书，部署者需独立管理自己的服务凭据与签名私钥。

## 代码导航

| 入口 | 读代码时可以验证的问题 |
| --- | --- |
| [Flutter 启动](lib/main.dart) · [档案会话](lib/services/app_scope.dart) | 演示数据和个人档案怎样隔离？ |
| [录音与手写](lib/ui/record/record_page.dart) · [任务处理](lib/services/job_runner.dart) | 断网时保存在哪一步？重试是否回到正确任务？ |
| [业务表](lib/data/schema.dart) · [知识库表](lib/data/kb_schema.dart) · [恢复](lib/data/restore.dart) | 原梦、AI 产出、资料和索引怎样分开管理？ |
| [画像](lib/data/dream_profile.dart) · [选材](lib/ai/reading_archive.dart) · [解读](lib/ai/personal_reading.dart) | 如何避免拿未来记录解释过去的梦？ |
| [脱敏](lib/ai/redaction.dart) · [分享确认](lib/ui/create/share_confirm.dart) | 用户修改文案后为什么要重新检查？ |
| [七夜周报](lib/ai/weekly_agent.dart) · [年度梦报与连载](lib/ui/create/retrospective.dart) | 哪些统计由设备计算，哪些步骤交给模型？ |
| [三维意象](lib/ui/sculpture.dart) · [着色器](shaders/) · [Android 原生代码](android/app/src/main/kotlin/cn/dreamarchive/dream_archive/MainActivity.kt) | 动效与手势、系统时钟和文件选择如何实现？ |
| [体验网关](gateway/experience.py) · [自动化测试](test/) | 如何限制用途和额度，如何复现异常？ |

## 开发记录与课程验收

[逐版记录](CHANGELOG.md) 覆盖 0.2.0 至 0.7.0 的 22 个产品版本。Git 从 [0.4.2 源码快照](https://github.com/2006chunqiu/dream-archive/commit/ccca59b1daac775ca6da18235790cf20d103bc42) 开始，至 [v0.6.0](https://github.com/2006chunqiu/dream-archive/tree/v0.6.0) 有 16 次提交和 6 个发布标签。0.7.0 沿用原有历史，[比较两版改动](https://github.com/2006chunqiu/dream-archive/compare/v0.6.0...v0.7.0)。[查看提交历史](https://github.com/2006chunqiu/dream-archive/commits/main/) · [核对历史安装包与源码](docs/history/artifact-checks.txt)

| 版本 | 当时发现的问题 | 改动和验证 |
| --- | --- | --- |
| [0.5.0](https://github.com/2006chunqiu/dream-archive/tree/v0.5.0) | 同一意象在不同夜晚可能有不同感受 | 双夜原话对读、分项授权。验证断网手写后重开可读 |
| [0.5.1](https://github.com/2006chunqiu/dream-archive/tree/v0.5.1) | 口语和别名难以命中 | 扩至 160 个概念。100 个自编回归样例中，95 个首位命中 |
| [0.5.2](https://github.com/2006chunqiu/dream-archive/tree/v0.5.2) | 个人解读缺少可核对的来源 | 材料预览、时间隔离和来源校验，覆盖 48 场虚构梦 |
| [0.5.3](https://github.com/2006chunqiu/dream-archive/tree/v0.5.3) | 真实模型有时输出截断 | 分段校验与重试，6 个虚构样例通过结构和保存检查 |
| [0.5.4](https://github.com/2006chunqiu/dream-archive/tree/v0.5.4) | 试用先要自备两套密钥 | 增加限额体验网关，保留用户自接服务 |
| [0.6.0](https://github.com/2006chunqiu/dream-archive/tree/v0.6.0) | 转写失败后重试环节错误，拒绝录音后未转入手写 | 分别复测失败路径、文件保留、保存与重开，增加本地副本恢复和跨夜功能 |
| [0.7.0](https://github.com/2006chunqiu/dream-archive/tree/v0.7.0) | 蓝紫色界面偏暗，首页同时展示的功能太多 | 换用暖白、松绿和朱橙，主屏突出录梦。验证小屏放大文字、减少动态效果和 3D 入口 |

**晴昼版验证**　从独立 Git 源码快照运行的 147 项 Flutter 测试与 8 项网关测试通过，Android 14 模拟器覆盖安装与手写重启回读通过。详见[验证范围](docs/DAYLIGHT.md)。

**0.6.0 历史验证**　144 项 Flutter 测试和 8 项网关测试通过。Android 14 x86_64 空白模拟器从 ADB 安装到跳过引导后的首页截图用时 9.645 秒，含脚本等待。一次实网联调用虚构数据完成转写、整理、个性化解读及回读。

**已知限制**　进程被终止后不保证自动重试。提醒需在系统时钟确认。上集回顾取原文摘录。清醒梦观察没有语音引导。周报编排只在自接服务可用。实体手机录音质量、跨厂商安装和分享接收仍待验证。

**AI 使用说明**　Claude 辅助早期需求草案，Codex 参与需求核对、大量实现、资料整理、调试、测试和文档。示例朗读为合成语音，环境远景有 AI 辅助，晴昼版插画由 ImageGen 生成，完整提示词见[设计说明](docs/DAYLIGHT.md)。课程作者提出应用方向、画像、虚拟演示和免密钥体验等要求。模拟器、虚构数据和回放不能代替真人反馈及本人出声演示。

[设计与完成度](docs/COURSE.md) · [0.5.0 实验记录](docs/ACCEPTANCE.md) · [0.6.0 验收与复现](docs/ACCEPTANCE-060.md) · [22 版迭代记录 PDF](docs/history/versions.pdf)
