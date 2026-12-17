// Explicit billable integration check. Fictional demo data only.
// flutter test --no-pub tool/experience_probe.dart
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:dream_archive/ai/client.dart';
import 'package:dream_archive/ai/prompts.dart';
import 'package:dream_archive/ai/personal_reading.dart';
import 'package:dream_archive/ai/reading_archive.dart';
import 'package:dream_archive/data/db.dart';
import 'package:dream_archive/data/dream_repository.dart';
import 'package:dream_archive/data/kb_database.dart';
import 'package:dream_archive/data/kb_importer.dart';
import 'package:dream_archive/data/lin_yu.dart';
import 'package:dream_archive/platform/credentials.dart';

void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 HttpOverrides.global=null;
 test('app pin, real ASR, text, personal reading and exact debits', () async {
  const cfg=ServiceConfig.experience;
  final key=await CredentialStore.temporary().experienceKey();
  final client=AiClient();
  final before=await client.experienceQuota(key);
  print('before $before');
  final audio=await client.transcribe(cfg:cfg,apiKey:key,audio:File('assets/demo/linyu_0.m4a').readAsBytesSync(),filename:'demo.m4a',language:'zh');
  expect(audio.text.trim(),isNotEmpty);
  print('transcript ${audio.text}');
  final raw=await client.chat(cfg:cfg,apiKey:key,feature:'extract',system:Prompts.extractSystem,user:'材料：\n${audio.text}');
  final draft=extractJsonObject(raw)!;
  expect(draft['symbols'],isNotEmpty);
  print('draft ${draft['title']}');
  final db=await DreamDb.openMemory();
  final kb=await KbDatabase.openMemory();
  addTearDown(db.close);addTearDown(kb.close);
  await KbImporter(kb).importFromJson(File('assets/kb/kb_snapshot.json').readAsStringSync());
  await LinYu.populate(dreams:DreamRepository(db),now:DateTime(2026,12,17,10));
  final archive=ReadingArchive(db,kb);
  final p=await archive.load(1);
  final req=ReadingRequest(p,{...p.recommended,if(p.items['D1']!=null)'D1'});
  print('sources ${req.sources.keys} bytes ${utf8.encode(req.prompt()).length}');
  final result=await PersonalReading(archive,client).run(req,cfg:cfg,apiKey:key,demo:false,active:()=>true,step:print);
  req.validate(result);
  print('reading ${jsonDecode(result)['link']}');
  await archive.save(p,req.selected,result);
  expect((await archive.saved(1))!['result'],result);
  final after=await client.experienceQuota(key);
  print('after $after');
  expect(before.audio-after.audio,1);
  expect(before.text-after.text,inInclusiveRange(3,4));
 },timeout:const Timeout(Duration(minutes:6)));
}
