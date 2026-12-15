import 'package:flutter_test/flutter_test.dart';
import 'package:dream_archive/data/dream_profile.dart';
import 'package:dream_archive/data/retrieval.dart';
import 'package:dream_archive/data/day_links.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/settings_repository.dart';
import 'package:dream_archive/core/models.dart';

void main() {
  final index = Retrieval({
    '列车': {'列车', '火车'},
    '水': {'河流', '水'},
  });
  Dream d(int i, String text, {bool sample = false, bool draft = false}) =>
      Dream(
        id: i,
        nightDate: '2026-12-01',
        recordedAt: '',
        transcriptClean: text,
        isSample: sample,
        status: draft ? DreamStatus.localDraft : DreamStatus.ready,
      );
  test('aliases retrieve older personal entries without returning drafts', () {
    final hits = index.rank('火车', [
      d(1, '坐列车'),
      d(2, '火车', draft: true),
      d(3, '梦到花园'),
      d(4, '骑车'),
    ]);
    expect(hits.single.dream.id, 1);
    expect(hits.single.reason, contains('列车'));
  });
  test(
    'cloud shortlist excludes sample, is bounded, preserves remainder',
    () async {
      final hits = index.rank('列车', [
        for (int i = 0; i < 12; i++)
          d(i, i == 11 ? '样例列车' : '列车$i', sample: i == 11),
      ]);
      final sent = <String>[];
      final sorted = await Retrieval.rerank('列车', hits, (s) async {
        sent.add(s);
        return s == '列车' || s == '列车7' ? [1, 0] : [0, 1];
      });
      expect(sent.length, 8);
      expect(sent.join(), isNot(contains('样例')));
      expect(sorted.length, 12);
      expect(sorted.first.dream.id, 7);
    },
  );
  test('refuse invalid model vectors', () {
    expect(() => Retrieval.cosine([0, 0], [2, 3]), throwsFormatException);
    expect(() => Retrieval.cosine([1, 2], [2]), throwsFormatException);
    expect(() => Retrieval.cosine([double.nan], [1]), throwsFormatException);
    expect(Retrieval.cosine([1, 0], [0, 2]), 0);
  });
  test('context uses matched distinct nights and excludes blank groups', () {
    ProfileDream mk(int id, int night, String? coffee, bool hit) {
      final e = ProfileDream({
        'id': id,
        'night_date': '2026-12-0$night',
        'caffeine': coffee,
      });
      if (hit) e.symbols['海'] = '海';
      return e;
    }

    final p = ProfilePeriod([
      mk(1, 1, '1 杯', true),
      mk(2, 1, '1 杯', true),
      mk(3, 2, '无', false),
      mk(4, 3, null, true),
      mk(5, 4, '1 杯', false),
    ]);
    final yes = DayGroup.select(p, '海', Factor.coffee, true),
        no = DayGroup.select(p, '海', Factor.coffee, false);
    expect(yes.n, 2);
    expect(yes.k, 1);
    expect(yes.rate, .5);
    expect(no.n, 1);
    expect(no.k, 0);
  });
  test(
    'personal clearing covers local feedback and private annotations',
    () async {
      final db = await DreamDb.openMemory();
      addTearDown(db.close);
      final s = SettingsRepository(db);
      await s.set('local_feedback', 'example');
      await s.set('portrait.note.海', 'test');
      await s.clearAllPersonal();
      expect(await s.get('local_feedback'), isNull);
      expect(await s.get('portrait.note.海'), isNull);
    },
  );
}
