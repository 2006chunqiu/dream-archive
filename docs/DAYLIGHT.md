# 梦境档案员 · 0.7.0 晴昼版

[返回项目说明](../README.md) · [版本记录](../CHANGELOG.md) · [查看五个主页原图](screenshots/daylight.png)

![从左到右依次为记梦、梦库、读梦、创作、我的](screenshots/daylight.png)

截图来自 Android 14 模拟器。首屏是个人档案，后四屏使用内置的林屿虚构档案。演示中的解读由本地模拟生成。

## 醒来之后，先把梦说下来

首页用一幅飞鲸插画和一个问题唤起回忆。“开始录梦”是画面上唯一的大按钮。旁边的人还在睡觉时，可以点“手写梦境”。若拒绝麦克风权限，录音页也能转去手写。保留七夜回顾与每日一问，放在两个简短的列表行里。

| 想做的事 | 新版入口 |
| --- | --- |
| 找一场旧梦 | 梦库顶部搜索，日期、情绪等条件收在“筛选”里 |
| 找反复出现的意象或人物 | 梦库搜索框右侧的“…”里有统计、意象图谱、人物表 |
| 解读一场梦 | 读梦 → AI 个性化解梦 → 选择原梦 → 核对材料 |
| 自己查资料 | 读梦 → 知识图谱。可按主题和类型筛选 |
| 看长期变化 | 读梦或我的 → 梦境画像 |
| 写结尾、做卡片、回顾系列 | 创作 → 梦境续写、梦境卡片或年报与连载 |
| 调整模型与音频授权 | 我的 → AI 服务与授权。也可点记梦页右上角查看服务 |
| 导出备份 | 我的 → 数据管理 → 导出本地副本 |
| 关闭持续动效 | 我的 → 界面与系统权限 → 减少动态效果 |

## 视觉与交互

- 纸色背景 `#FCF8EF` 搭配松墨色正文 `#183F38`。朱橙色 `#BD461D` 突出录音、保存和当前选项，青绿色 `#136453` 用于解读与资料入口。
- 飞鲸、书屋、扁舟、纸鹤和睡猫分别对应五个主页。点按页首插画可浏览原有的三维意象。花粉用独立图层绘制，切换标签时停止非当前页动画。
- “我的”将设置分成五组。展开时直接显示内容，避免折叠动画在测试设备上首次绘制授权文字时引发 Impeller 字形日志。
- 主要源码见 [主题](../lib/core/theme.dart)、[插画与动效](../lib/ui/daylight.dart)、[主导航](../lib/ui/shell.dart)、[可用性测试](../test/daylight_test.dart)。

## 验证范围

Android 签名包为 0.7.0+23。沿用 0.6.0 的应用 ID、签名证书及数据库结构。[手机扫码下载](http://218.197.118.44:8290/dream-archive/) · [GitHub 发布页](https://github.com/2006chunqiu/dream-archive/releases/tag/v0.7.0) · [版本核对清单](history/artifact-checks.txt)。

- 从 [f3d6494](https://github.com/2006chunqiu/dream-archive/commit/f3d64941a16b04b8f6a5288e6348c8fe1e004652) 干净快照复测，Flutter 测试 147 项、Python 网关测试 8 项全部通过。新增测试检查文字对比度、宽 320 逻辑像素且文字放大至 130% 时的三个首页操作，以及从插画打开三维意象。静态分析无错误和警告，仍有提示级项目。
- Android 14 模拟器验证了从 0.6.0 覆盖安装、五个主页面、林屿档案的本地解读流程与三维意象。拒绝麦克风后可进入手写页。保存测试文本 `AmberStation070` 后强制停止并重启，梦库和详情页都能找回原文。
- 最终包覆盖安装后，连续两次冷启动并反复展开授权组，未再次出现先前的字形日志。展示图截于本轮界面调整期间，最后一项修改仅涉及设置分组展开动画。
- 本轮没有测试实体手机或重新调用云端语音与解梦服务，旧版实网记录见 [0.6.0 验收](ACCEPTANCE-060.md)。

### 2026 年 12 月 20 日的发布核对

- 在原有仓库上新增代码、测试和文档，保留原提交与标签。运行 `git diff v0.6.0 v0.7.0 -- lib test` 可比较两版。
- 下载站保留旧 APK，更新下载页与版本清单。分别检查 320、360 和 1100 像素宽的布局及下载链接。二维码指向固定下载页。
- 从[服务器](http://218.197.118.44:8290/dream-archive/apk/dream-archive-0.7.0.apk)取回 82,865,496 字节。SHA-256 为 `41eba96332fa406a39fd8aaa28d121d16ad5c67d9bf54f93feb4fdb6fff1b033`。签名证书指纹与 0.6.0 一致。
- 本轮对照上一版沿用相同的知识快照和体验网关。仓库的演示梦和配套朗读使用虚构内容。没有上传个人梦库、真实录音、服务密钥或签名私钥。

## 插画来源和完整生成提示词

制作工具为内置 ImageGen。第二次生成参考第一次生成的飞鲸画面。Flutter 在显示时选取四格图中相应区域并淡化边缘。文字和控件均由应用实时排版。

### [记梦主画 daybreak.png](../assets/art/daybreak.png)

A single landscape-format hand-painted illustration as a premium visual identity for a contemporary Chinese dream journal, aspect ratio 3:2. No text or interface. Airy, poetic, fresh, sunlit and surreal. A magnificent, beautifully shaped enormous SAGE AND DEEP JADE GREEN humpback whale, head facing toward the LEFT, gently arching as it floats through a warm ivory sky above windblown grassy hills. Tiny sunlit creamy speckles like stars across the whale's back, warm bone-white belly with tapered dark linework, elegant large flippers, expressive silhouette, a few fern-green and apricot leaves suspended around it. Whale is hero, fully seen, occupies 68 percent of the entire canvas width roughly centered horizontally from x18% to x86%, y18% to y58%. On the right third a tiny solitary human in a billowing vivid vermilion-orange coat, seen from behind on an emerald rolling hill, looking up in wonder at the whale. A trailing orange scarf blowing leftward. Large warm apricot sun disk behind the whale toward the upper right, pearl clouds in pale offwhite, soft misty layered ochre and green mountains, lush blades and tiny coral poppy flowers at lower left. The feeling of a fine-art Japanese illustrated picture book with cinematic scale, nuanced gouache and colored-pencil textures on warm paper, elegant designer poster, detailed, crisp silhouettes and controlled negative space, not a cartoon. Use deep fresh teal greens and yellow ochre, warm paper-cream ivory #FCF8EE and persimmon orange. Top 14% almost blank uniform warm ivory paper. At the bottom let the grass and hills dissolve into ivory paper in loose painterly dry brush edges, bottom 8% clean blank same ivory. Art to the left and right edges. NO text letters numbers signatures border lines or mockup. No purple, no blue cast, no black sky.

### [四格插画 chapters.png](../assets/art/chapters.png)

Generate a matching illustration sheet, new artwork in the exact same elegant hi-detail warm gouache artwork and same fresh jade, warm paper and vivid persimmon palette of the supplied whale picture. This is a 3:2 landscape art sheet divided into an EXACT 2 by 2 grid of four separate landscape-format gouache and pencil magazine vignettes, all four same size. Very important no visible grid lines. The four pictures are isolated, each with painted edges softly fading away to the same pale cream paper background, some breathing room on all edges of each cell. Keep motifs centered and well inside their own quadrant. No text, no letters, no numbers, no borders.  TOP LEFT: artistically stacked thick books with teal and coral covers, a pressed leaf, a minuscule red-roofed cozy reading cottage growing on top, green trees among white clouds. TOP RIGHT: A tiny person in a flowing vermilion orange coat on a narrow wooden skiff, gliding through jade ripples on a mountain lake below a magnificent round amber sun, dreamy reflections, swallows. BOTTOM LEFT: A large graceful origami folded cream colored paper crane soaring upward with a trailing vermilion silk ribbon, little jade leaves and fluffy small golden clouds floating around it, dynamic asymmetrical silhouette. BOTTOM RIGHT: A little orange and white cat peacefully curled up sleeping on a deep green cushion in a crescent-shaped hammock of weeping golden flowers with simple slender dark emerald leaves. Keep same premium visual language and masterful brushwork, expressive and simple visual silhouettes scaled for small display. No whale in this sheet. Each composition only fills the middle 80% width and 76% height of its quadrant. Use very pale ivory warm paper across the whole canvas.
