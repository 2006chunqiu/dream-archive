"""Limited public trial. Only behind nginx on the local machine. Python 3.10+."""
from contextlib import closing
from datetime import datetime, timezone, timedelta
from pathlib import Path
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.error import HTTPError
import hashlib
import hmac
import ipaddress
import json
import math
import os
import re
import sqlite3
import threading
import trial

ROOT = '/dream-api/v1'
SLOTS = threading.BoundedSemaphore(6)
CST = timezone(timedelta(hours=8))
# install/day, address/day, site/day, site/month
CAPS = {'text': (12, 96, 240, 3000), 'audio': (4, 24, 60, 600)}
PROMPTS = json.loads(Path(__file__).with_name('experience_prompts.json').read_bytes())
TOKEN = re.compile(r'Bearer da1_[a-f0-9]{64}')
DB = '/var/lib/dream-trial/usage.db'
PEPPER = None

def setup():
    global PEPPER
    creds = Path(os.environ['CREDENTIALS_DIRECTORY'])
    PEPPER = (creds/'pepper').read_bytes()
    assert len(PEPPER) >= 32
    # The upstream options are fixed here, never taken from a request.
    for kind, endpoint, model in [('CHAT','https://api.deepseek.com/v1','deepseek-flash'),
                                   ('ASR','https://api.siliconflow.cn/v1','FunAudioLLM/SenseVoiceSmall')]:
        os.environ[kind+'_BASE'] = endpoint
        os.environ[kind+'_MODEL'] = model
        key = (creds/kind.lower()).read_text().strip()
        if not key: raise RuntimeError("Missing credential")
        os.environ[kind+'_KEY'] = key
    init_db()

def init_db():
    with closing(sqlite3.connect(DB, timeout=5)) as db:
        db.execute('CREATE TABLE IF NOT EXISTS counts (period TEXT, grp TEXT, kind TEXT, n INTEGER NOT NULL, PRIMARY KEY(period,grp,kind))')

def pseudonym(scope, value):
    return hmac.new(PEPPER,(scope+':'+value).encode(),hashlib.sha256).hexdigest()

class Empty(Exception):
    pass

def usage(device, ip, spend=None, now=None):
    date=(now or datetime.now(CST)).date().isoformat()
    month=date[:7]
    keys=[(date,pseudonym('install',device)),(date,pseudonym('ip',ip)),(date,'all'),(month,'all')]
    # All counters advance together. A refused request is never forwarded.
    with closing(sqlite3.connect(DB,timeout=4,isolation_level=None)) as db:
        db.execute('BEGIN IMMEDIATE' if spend else 'BEGIN')
        result={'day':date}
        for kind, caps in CAPS.items():
            counts=[]
            for (period,who),cap in zip(keys,caps):
                row=db.execute('SELECT n FROM counts WHERE period=? AND grp=? AND kind=?',(period,who,kind)).fetchone()
                counts.append(max(0,cap-(row[0] if row else 0)))
            left=min(counts)
            if kind==spend:
                if not left: raise Empty()
                for period,who in keys:
                    db.execute('INSERT INTO counts VALUES (?,?,?,1) ON CONFLICT(period,grp,kind) DO UPDATE SET n=n+1',(period,who,kind))
                left-=1
            result[kind]=left
            result[kind+'_cap']=caps[0]
        if spend:
            db.execute('DELETE FROM counts WHERE (length(period)=10 AND period<?) OR (length(period)=7 AND period<?)',(date,month))
        db.commit()
        return result

def chat_body(body, op):
    if op not in PROMPTS: raise ValueError()
    raw=json.loads(body)
    msgs=raw['messages']
    if not isinstance(msgs,list) or len(msgs)!=2 or [m['role'] for m in msgs]!=['system','user']: raise ValueError()
    # Reject custom system roles and rebuild the upstream request from the
    # server's own allowlist. Never forward arbitrary tools, URLs or models.
    if msgs[0]['content'].strip().replace('\r\n','\n')!=PROMPTS[op].strip(): raise ValueError()
    user=msgs[1]['content']
    if not isinstance(user,str) or not 1<=len(user)<=10000: raise ValueError()
    if op=='verify' and user!='OK': raise ValueError()
    if op in ('reading_check','personal_reading'):
        data=json.loads(user)
        sources=data if op=='reading_check' else data['材料']
        if not isinstance(sources,dict) or not sources or len(sources)>16: raise ValueError()
        if not all(re.fullmatch('[PAHDKB][0-9]+',k) and isinstance(v,dict) and isinstance(v.get('片段'),str) for k,v in sources.items()): raise ValueError()
        if op=='personal_reading':
            if not 1<=len(data['任务'])<=15: raise ValueError()
            for task in data['任务']:
                if not re.fullmatch('story|past|pattern|day|contrast|link|view_K[0-9]+|ask(_B[0-9]+)?',task['id']):raise ValueError()
    temp=float(raw.get('temperature',.3))
    if not math.isfinite(temp):raise ValueError()
    limit={'verify':16,'classify':180,'reading_check':180,'reflection':480}.get(op,1600)
    safe=dict(messages=[{'role':'system','content':PROMPTS[op]},{'role':'user','content':user}],
              temperature=min(1,max(0,temp)),max_tokens=min(limit,max(1,int(raw.get('max_tokens',1000)))))
    if op!='verify':safe['response_format']={'type':'json_object'}
    return json.dumps(safe,ensure_ascii=False).encode()

def check_audio(data):
    if len(data)>1048576: raise OverflowError()
    if data.startswith(b'RIFF') and data[8:12]==b'WAVE':
        rate=int.from_bytes(data[28:32],'little')
        if not rate or len(data) > 90*rate+1024: raise OverflowError()
    elif data[4:8]==b'ftyp':
        ix=data.find(b'mvhd')
        if ix<4 or ix+36>len(data): raise ValueError()
        version=data[ix+4]
        if version not in (0,1): raise ValueError()
        pos=ix+(16 if version==0 else 24)
        rate=int.from_bytes(data[pos:pos+4],'big')
        duration=int.from_bytes(data[pos+4:pos+(8 if version==0 else 12)],'big')
        if not rate or not duration or duration>rate*90:raise OverflowError()
    else: raise ValueError()

class Handler(BaseHTTPRequestHandler):
    def log_message(self,*args): pass

    def reply(self,code,obj=None):
        payload=json.dumps(obj if obj is not None else {'error':code},ensure_ascii=False).encode()
        self.send_response(code)
        self.send_header('Content-Type','application/json; charset=utf-8')
        self.send_header('Cache-Control','no-store')
        self.send_header('Content-Length',str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        if self.path==ROOT+'/health':return self.reply(200,{'service':'dream-archive','version':1})
        return self.reply(404)

    def do_POST(self):
        if not SLOTS.acquire(False):return self.reply(429)
        try:
            self.connection.settimeout(18)
            if self.path not in [ROOT+'/quota',ROOT+'/chat/completions',ROOT+'/audio/transcriptions']:return self.reply(404)
            token=self.headers.get('Authorization','')
            if not TOKEN.fullmatch(token):return self.reply(401)
            ip=str(ipaddress.ip_address(self.headers['X-Real-IP']))
            if self.path==ROOT+'/quota':return self.reply(200,usage(token,ip))
            voice=self.path.endswith('/transcriptions')
            length=int(self.headers.get('Content-Length','0'))
            if not 0<length<=(1126400 if voice else 32768):return self.reply(413)
            data=self.rfile.read(length)
            mime=self.headers.get('Content-Type','')
            if voice:
                if data.count(b'Content-Disposition:')>10 or data.lower().count(b'content-disposition:')>10:raise ValueError()
                # Validate the exact file that the adapter would forward.
                trial.encode('ASR',data,mime,os.environ['ASR_MODEL'],inspect_audio=check_audio)
            else:
                data=chat_body(data,self.headers.get('X-Dream-Op',''))
            usage(token,ip,'audio' if voice else 'text')
            try:
                result=trial.forward('ASR' if voice else 'CHAT','/v1'+self.path[len(ROOT):],data,mime)
                if not voice:
                    content=result['choices'][0]['message']['content']
                    if not isinstance(content,str) or not content.strip():raise ValueError()
                    result={'choices':[{'message':{'role':'assistant','content':content}}]}
            except HTTPError as e:
                return self.reply(429 if e.code==429 else 503)
            except Exception:
                return self.reply(502)
            return self.reply(200,result)
        except Empty:return self.reply(402)
        except OverflowError:return self.reply(413)
        except (ValueError,KeyError,TypeError,IndexError,AttributeError,RecursionError):
            return self.reply(400)
        except Exception:return self.reply(503)
        finally:SLOTS.release()

class QuietServer(ThreadingHTTPServer):
    def handle_error(self,request,client_address): pass

if __name__=='__main__':
    setup()
    QuietServer(('127.0.0.1',18754),Handler).serve_forever()
