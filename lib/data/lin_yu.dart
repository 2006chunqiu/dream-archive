import 'motif_words.dart';
import '../core/models.dart';
import '../core/time.dart';
import 'dream_repository.dart';
import 'misc_repository.dart';
import 'settings_repository.dart';
import 'symbol_repository.dart';

/// 仅给演示账号使用的虚构日记。字段为标题、情绪、压力、原梦与同日经历。
class LinYu {
  static const name = '林屿';
  static const bio = '建筑系大三 · 喜欢画旧车站，也喜欢沿江骑车';
  static const cast = {
    '小禾': '室友',
    '阿澈': '同学',
    '外婆': '家人',
    '妈妈': '家人',
    '陈老师': '老师',
    '小满': '妹妹',
  };
  static const _journal = '''
海上图书馆|wonder|2|图书馆里，我和小禾把窗推开，窗外就是海。一本书展开成一艘船，我们快划到灯塔的时候，海面上响起翻页的声音。|在图书馆找到一册老港口的手绘地图。
迟到的蓝色列车|tense|5|车站的钟在倒着走。我和阿澈拖着模型沿楼梯奔跑，刚要上列车，广播说迟到的人要再等一年。|明早要交模型，天台连廊还没粘好。
鲸鱼来信|calm|1|我坐在灯塔顶端，外婆从海边寄来的信被一头鲸鱼送上来。它在半空翻了个身，天就亮了。|陪外婆视频，给她看了我画的街角。
月亮晒台|joy|2|小禾在宿舍屋顶晾晒月亮。我们站在蓝伞下面，每个人都分到一小片银色。|寝室一起晒被子，傍晚去吃了汤圆。
往海里去的楼梯|wonder|3|教学楼尽头的楼梯一直走进海里，脚下每一级都有水母发光。我知道自己正在做梦，就试着往回走了一步。|在展馆看了水下摄影，记住了透明的蓝色。
一张没有字的地图|confused|3|我在车站捡到一张地图。纸上会出现路，却没有地名，远处的列车也是透明的。|改校园导览图，发现有条小路还没名字。
老家的收音机|longing|2|回到老家，外婆在窗边剥豆子。收音机里全是海浪，墙上的钟停在放暑假的那个下午。|妈妈发来一张老厨房的照片。
灯塔里下雪|calm|1|海面没有风，只有灯塔里面在下雪。白猫从楼梯上跑下来，尾巴扫出一条光带。|午后抱着小区里的猫坐了一会儿。
通向早晨的票|joy|2|我和小满用两颗星星换来车票。列车贴着海面开，终点站的名字叫早晨。|小满打电话问我假期什么时候回来。
被折起来的桥|tense|4|陈老师站在桥对面等我答辩。我刚开始奔跑，桥就沿中线折成了一张图纸，连钟声也折了进去。|改了三次设计草图，还是没决定如何收尾。
半空的白猫|wonder|2|在花园里跟着白猫练习飞行。它说抬起脚就行，我闭上眼睛，真的飘到了屋顶上。|晚饭后和小禾在草坪上看风筝。
回声售票厅|longing|2|海边车站只卖旧声音。妈妈买了一张夏天的票，列车里响起我们小时候一起唱的歌。|整理旧录音，听见小学合唱队的声音。
透明水族箱|calm|2|我在海里游泳，鲸鱼背上有一座小岛。岛上的灯塔照过来，水变成淡粉色。|运动结束后在泳池边坐了很久。
第三遍铃声|tense|5|考试已经开始，教室却在楼梯的另一端不断升高。阿澈跑回来帮我拿包，里面全是没削的铅笔。|复习建筑史，模拟题没做完。
逆风放晴|joy|1|我骑着自行车穿过雨，路边的蓝伞一把把收起来。小禾在桥上挥手，身后是亮起来的海。|沿江骑行，遇到短短一场阵雨。
星星的借阅证|wonder|2|图书馆允许借走星星。我把最暗的那一颗放进书包，它在夜里照亮了整个宿舍。|参加了学校天文社的观测活动。
漂流的钢琴|calm|1|一架钢琴浮在海上。外婆按下最低的音，水面冒出一排排小船。|在旧礼堂听完一场钢琴独奏。
倒置的教室|confused|3|教室的窗在地板上，黑板在头顶。陈老师递来一面镜子，里面的字才是正的。|临摹了几张倒影速写。
下雨的相机|sad|3|相机里的照片一直在下雨。我翻到最后一张，老家那棵树只剩下浅浅的轮廓。|家里的树修了枝，院子显得很空。
在灯塔下等船|longing|2|我在码头等外婆的船。海水涨到鞋面，灯塔每亮一下，岸边就多一把小椅子。|路过轮渡售票处，想起小时候出门的事。
屋顶电影院|joy|1|小禾把一块床单挂在屋顶，云在上面演电影。散场时，所有人都收到一张月亮做的票根。|社团放了一部老电影，回去路上还在聊结尾。
会换站台的钟|tense|4|要赶列车，车站的钟每走一格，站台就往后移一层。我把楼梯跑了两遍，鞋带又松了。|临时调整汇报顺序，担心来不及准备。
纸飞机岛|wonder|2|我把地图折成纸飞机，它载着我和阿澈飞过海。小岛上每棵树都开着一朵云。|试着用旧图纸做了个小模型。
空心的钥匙|confused|3|白猫带我在图书馆里找钥匙。钥匙是空心的，朝里面看，能看见另一座图书馆。|找了一下午借书卡，最后在外套口袋里找到。
开往春天的列车|calm|2|列车开过森林，窗外的树一排排发芽。小满趴在窗边，用手指给每朵花画了圈。|读完小满写的春游日记。
玻璃考场|tense|5|考场四周都是镜子，我一落笔，镜子里的人就把答案擦掉。钟快走到十二点，卷子还有一大半。|赶完材料课作业，又收到了新题目。
一直在一楼|fear|4|我按了电梯，门外总是同一个黑暗走廊。楼梯间的灯不停闪，我喊小禾，听见的却是自己的回声。|晚归时宿舍走廊的灯坏了。
小满的风筝|joy|2|小满抱着风筝在操场奔跑，风筝慢慢长成一头鲸鱼，向着远处的海游去。|操场有一群孩子在放风筝。
所有钟都慢了|tense|4|车站里每一只钟都比我的表慢十分钟。列车开走了，阿澈还在另一头找我们的车票。|约好一起去看展，公交晚点了。
温室里的蝴蝶|calm|1|玻璃温室里落着雨，蝴蝶在叶子底下睡觉。妈妈把伞收好，示意我小声些。|周末去植物园画了两小时速写。
找不到的教室|confused|3|我在老教学楼里迷路，楼梯转弯处有两间同号的教室，一间是白天，另一间是夜晚。|选修课换了上课地点。
轨道尽头的家|longing|2|从车站出来，列车轨道变成老家门前的石板路。外婆坐在门口说，锅里的汤还热着。|闻到食堂里熟悉的莲藕汤味道。
错开的节拍|angry|4|剧场里的钟比钢琴慢一拍。我明明弹对了，台下的人却一直让我们重来，琴谱散了一地。|小组汇报的录音和画面总对不上。
不会停的电梯|fear|5|电梯不停地向上，窗外黑得看不清楼层。我攥紧手里的钥匙，终于听到一声开门铃。|下午一口气跑了好几栋楼办手续。
给星星拍照|joy|1|小禾借给我一台相机，在宿舍屋顶一按快门，整片星星都笑了起来。|第一次学会长时间曝光。
考卷上的楼梯|tense|5|考试题目是一张没有出口的平面图。陈老师让我把楼梯画完，可每画一级就多出一个房间。|练习快题设计，最后十分钟才补好楼梯。
反方向的列车|confused|3|我坐在车站里，列车明明没有动，整座车站却向后滑。窗外的人群越来越小。|坐地铁时旁边的车先开了。
装满雨的信封|sad|3|妈妈写来的信里装了一整场雨。我想把它晾干，字迹却一点点淡下去。|整理抽屉，翻到几封褪色的明信片。
铃响之前|tense|4|我抱着一摞书冲进教室，大家已经交卷了。小禾指着窗外的钟，说还有一场考试。|晚上在自习室待到关门。
林间野餐|calm|2|森林里有一头鹿给我指路。走到尽头，外婆已经在草地上铺好了蓝格子布。|在画册里看见一片很像家乡的树林。
列车穿墙而过|wonder|2|列车穿过图书馆的墙，书架向两边分开。我跟阿澈在最后一节车厢里发现一座花园。|参加旧厂房改造的讲座。
楼梯折返|tense|5|从考场出发，不管走哪边的楼梯都回到原地。我知道在做梦，试着把门把手往相反方向转。|为了期中评图连改了四次动线。
玻璃雨棚|calm|2|车站的雨棚上长满了花。我和小满在长椅上分一块面包，列车经过时只有微微的风。|坐公交去看妹妹的画展。
失物招领处|longing|3|我在车站认领一辆旧自行车，车篮里放着外婆给我织的围巾。车铃一响，就到了老家。|家人寄来一箱换季的衣服。
月亮旁边的海|wonder|1|我在屋顶张开手臂练习飞行，月亮旁边竟然有一片海。两只海鸥带我绕了一圈。|傍晚看见了很清楚的月亮。
最后一张图纸|tense|4|教室里只剩下我和阿澈，打印机吐出一张地图，上面所有楼梯都变成了问号。|第一次负责小组作业的整套排版。
失去颜色的隧道|fear|4|列车开进隧道，颜色一点点从窗边消失。我握紧蓝伞的把手，等着出口的光。|看了一部黑白短片，结尾还没想明白。
花园的第一扇门|calm|1|小禾把钥匙放在花盆下。我打开花园的小门，白猫正躺在一束光里，像是早就知道我要来。|搬进宿舍后第一次和室友散步。''';
  static List<String> get entries => _journal.trim().split('\n');

  /// 调用者必须提供全新的演示库。按本地夜晚回推，不依赖打包日期。
  static Future<void> populate({
    required DreamRepository dreams,
    required DateTime now,
  }) async {
    final db = dreams.db,
        misc = MiscRepository(db),
        settings = SettingsRepository(db),
        symbols = SymbolRepository(db, dreams);
    final base = DreamTime.nightOf(now);
    final rows = entries;
    await db.transaction(() async {
      if ((await db.query('SELECT id FROM dreams LIMIT 1')).isNotEmpty) {
        throw StateError('演示档案必须为空');
      }
      final logged = <String>{};
      for (int i = 0; i < rows.length; i++) {
        final fields = rows[i].split('|');
        final title = fields[0],
            mood = fields[1],
            stress = int.parse(fields[2]),
            text = fields[3],
            day = fields[4];
        final offset = i == 0
            ? 0
            : i < 8
            ? i - 1
            : 7 + ((i - 8) * 1.45).floor();
        final date = DateTime(base.year, base.month, base.day - offset);
        final key = DreamTime.dateKey(date);
        final at = DreamTime.iso(
          offset == 0
              ? now.subtract(Duration(minutes: i * 3))
              : DateTime(
                  date.year,
                  date.month,
                  date.day,
                  7 + i % 3,
                  13 + i % 41,
                ),
        );
        final id = await dreams.createDraft(
          transcriptClean: text,
          title: title,
          status: DreamStatus.review,
        );
        final found = MotifWords.tags(text);
        await dreams.confirm(
          id: id,
          proposal: DreamProposal(
            title: title,
            summary: text.split('。').first,
            mood: mood,
            moodIntensity: 2 + (i + stress) % 4,
            symbols: found,
            people: [
              for (final who in cast.keys)
                if (text.contains(who)) ProposedPerson(alias: who, quote: who),
            ],
            isInterrupted: i % 5 == 0 || i == 1,
            validated: true,
          ),
        );
        await db.run(
          'UPDATE dreams SET night_date=?,recorded_at=?,created_at=?,updated_at=?,is_lucid=?,is_nightmare=? WHERE id=?',
          [
            key,
            at,
            at,
            at,
            i == 4 || i == 41 ? 1 : 0,
            mood == 'fear' ? 1 : 0,
            id,
          ],
        );
        if (logged.add(key)) {
          await misc.upsertPreSleep(
            PreSleepLog(
              id: 0,
              logDate: key,
              dayResidue: day,
              highlight: day,
              stress: stress,
              highlightEmotion: stress >= 4
                  ? '紧张'
                  : stress == 3
                  ? '疲惫'
                  : i.isEven
                  ? '开心'
                  : '平静',
              highlightIntensity: stress,
              caffeine: ['无', '1 杯', '2 杯'][i % 3],
              exercise: ['轻度', '无', '中等', '较强'][i % 4],
              incubationGoal: i % 6 == 0
                  ? '如果再见到${found.first.name}，试着记住附近的声音。'
                  : null,
              morningSleepQuality: stress >= 4 ? 2 + i % 2 : 4 + i % 2,
            ),
          );
          await db.run(
            'UPDATE pre_sleep_logs SET created_at=? WHERE log_date=?',
            [at, key],
          );
        }
        if (i % 4 == 0) {
          final q = await misc.addFollowup(
            dreamId: id,
            question: '醒来时最先想起的是什么？',
            answer: text.split('。').first + '。',
          );
          await db.run('UPDATE followups SET asked_at=? WHERE id=?', [at, q]);
        }
        if (i % 8 == 0) {
          final q = await symbols.saveReflectionQuestion(
            id,
            '再看「${found.first.name}」，它和白天的经历有什么联系？',
          );
          await symbols.setUserNote(
            q,
            '我记得那天的事。$day 再读这场梦，最想画下来的是「${found.first.name}」。',
          );
          await db.run('UPDATE interpretations SET created_at=? WHERE id=?', [
            at,
            q,
          ]);
        }
        if (i < 8) {
          const endings = [
            '书页在码头边合起来。我们从书脊走进灯塔，墙上贴着每个读者忘记归还的夏天。',
            '阿澈把模型放在站台正中，列车忽然缩小了。它穿过我们搭好的连廊，稳稳停在纸做的终点站。',
            '信里夹着一张鲸鱼的合照。照片背面有一条小路，一直通到外婆家的窗前。',
            '我把那片银色夹进书里。从此，只要翻到这一页，宿舍里就会吹起晒过被子的风。',
          ];
          final work = await misc.insertCreation(
            type: i < 4 ? CreationType.continuation : CreationType.card,
            content: i < 4 ? endings[i] : text,
            dreamId: id,
            isAiGenerated: i < 4,
            params: {
              'title': i < 4 ? '$title · 另一页' : title,
              'source_dream': id,
              'source_revision': 1,
              'template': 0,
            },
          );
          await db.run('UPDATE creations SET created_at=? WHERE id=?', [
            at,
            work,
          ]);
        }
      }
      for (final e in cast.entries) {
        await db.run('UPDATE people SET relation=? WHERE alias=?', [
          e.value,
          e.key,
        ]);
      }
      for (final k in [
        'journal_ocean',
        'journal_train',
        'sci_memory_29868897',
        'journal_bridge',
        'sci_lucid_27337287',
        'journal_boat',
      ]) {
        await settings.markCard('card_$k', true);
      }
      await dreams.createDraft(
        title: '未写完的纸船',
        transcriptClean: '我在海边捡到一艘纸船，船底写着图书馆的借阅编号。',
      );
      await settings.setBool('onboarded', true);
      await settings.set('service_provider', 'mock');
      await settings.set('service_base_url', 'https://offline.invalid');
      await settings.set('service_asr_model', '演示文稿');
    });
  }
}
