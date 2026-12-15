import trial as t
import unittest
import tempfile
import os
from concurrent.futures import ThreadPoolExecutor
from unittest.mock import patch
from email.parser import BytesParser
from email.policy import default

class TestTrial(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        env=patch.dict(os.environ,TRIAL_DB=tmp.name+'/trial.db')
        env.start()
        self.addCleanup(env.stop)

    def test_limits(self):
        code=t.issue(3,1)
        self.assertEqual(t.reserve("invalid"),401)
        with ThreadPoolExecutor(8) as pool:
            results=list(pool.map(t.reserve,[code]*15))
        self.assertEqual(results.count(200),3)
        self.assertEqual(results.count(402),12)
        with patch('trial.time.time',return_value=t.time.time()+4000):
            self.assertEqual(t.reserve(code),403)

    def test_multipart(self):
        audio=b'RIFF\n\r\x00\xff\r\nx'
        raw,ct=t.encode('ASR',b'--x\r\nContent-Disposition: form-data; name="file"; filename="secret"\r\n\r\n'+audio+b'\r\n--x--\r\n','multipart/form-data; boundary=x','whisper')
        parts=list(BytesParser(policy=default).parsebytes(b'Content-Type: '+ct.encode()+b'\r\n\r\n'+raw).iter_parts())
        self.assertEqual(parts[-1].get_payload(decode=True),audio)
        self.assertEqual(parts[0].get_payload(),'whisper')
        self.assertNotIn(b'secret',raw)

    def test_model(self):
        b,_=t.encode('CHAT',b'{"model":"user-choice","max_tokens":9000,"messages":[{"role":"system","content":"x"},{"role":"user","content":"y"}]}','','fixed')
        self.assertEqual(t.json.loads(b)['model'],'fixed')
        self.assertEqual(t.json.loads(b)['max_tokens'],1600)

if __name__=='__main__':
    unittest.main()
