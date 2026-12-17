import json
import sqlite3
import unittest
import tempfile
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from datetime import datetime
from pathlib import Path
from unittest.mock import patch
import experience as e

class TestExperience(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        env=patch.multiple(e,DB=tmp.name+'/usage.db',PEPPER=b'x'*32)
        env.start()
        self.addCleanup(env.stop)
        e.init_db()

    def test_concurrent(self):
        def spend(i):
            try:
                e.usage('install','address','text')
                return True
            except e.Empty:
                return False
        with ThreadPoolExecutor(10) as pool:
            self.assertEqual(sum(pool.map(spend,range(32))),12)
        self.assertEqual(e.usage('install','address')['text'],0)
        self.assertEqual(e.usage('install','another')['audio'],4)
        self.assertEqual(e.usage('different','address')['text'],12)
        with closing(sqlite3.connect(e.DB)) as db:
            groups=db.execute('SELECT grp FROM counts').fetchall()
            self.assertEqual(len(groups),4)
            self.assertTrue(all(g=='all' or len(g)==64 for (g,) in groups))

    def test_shared_caps_and_reset(self):
        caps={'text':(1,2,3,4),'audio':(1,1,1,1)}
        with patch.object(e,'CAPS',caps):
            def spend(d,ip,day=30,month=10):
                return e.usage(d,ip,'text',datetime(2026,month,day,tzinfo=e.CST))
            spend('a','1')
            with self.assertRaises(e.Empty):spend('a','2')
            spend('b','1')
            with self.assertRaises(e.Empty):spend('c','1')
            spend('c','2')
            with self.assertRaises(e.Empty):spend('d','3')
            spend('a','1',31)
            with self.assertRaises(e.Empty):spend('b','2',31)
            spend('a','1',1,11)

    def test_templates(self):
        def body(content,op='extract'):
            return json.dumps(dict(model='other',tools=['none'],max_tokens=90000,messages=[
                dict(role='system',content=content),dict(role='user',content='海边')]))
        out=json.loads(e.chat_body(body(e.PROMPTS['extract']),'extract'))
        self.assertNotIn('model',out)
        self.assertNotIn('tools',out)
        self.assertEqual(out['max_tokens'],1600)
        with self.assertRaises(ValueError):e.chat_body(body('other'),'extract')
        with self.assertRaises(ValueError):e.chat_body(body('other'),'arbitrary')
        with self.assertRaises(ValueError):e.chat_body(body(e.PROMPTS['personal_reading']),'personal_reading')

    def test_audio(self):
        clip=(Path(__file__).parent.parent/'assets/demo/linyu_0.m4a').read_bytes()
        e.check_audio(clip)
        with self.assertRaises(OverflowError):e.check_audio(clip+b'0'*1048576)
        with self.assertRaises(ValueError):e.check_audio(b'invalid')
        pos=clip.index(b'mvhd')+16
        fake=bytearray(clip)
        fake[pos:pos+8]=(1).to_bytes(4,'big')+(91).to_bytes(4,'big')
        with self.assertRaises(OverflowError):e.check_audio(bytes(fake))
