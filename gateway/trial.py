"""Loopback-only trial gateway. Place behind an HTTPS reverse proxy."""
import argparse
import email.policy
from email.parser import BytesParser
from email.message import EmailMessage
import hashlib
import json
import os
import secrets
import sqlite3
import time
import threading
import urllib.request as http
from urllib.parse import urlsplit
from urllib.error import HTTPError
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from contextlib import closing

ROUTES = {"/v1/chat/completions": "CHAT", "/v1/audio/transcriptions": "ASR",
          "/v1/embeddings": "EMBED"}
SLOTS = threading.BoundedSemaphore(6)


def digest(code):
    return hashlib.sha256(code.encode()).hexdigest()


def db():
    c = sqlite3.connect(os.getenv("TRIAL_DB", "trial.sqlite3"), timeout=5, isolation_level=None)
    c.execute("CREATE TABLE IF NOT EXISTS codes(hash TEXT PRIMARY KEY, expires INTEGER, remaining INTEGER)")
    return c


def issue(limit, hours):
    if not 1 <= limit <= 1000 or not 1 <= hours <= 168:
        raise ValueError("limit 1..1000, hours 1..168")
    code = secrets.token_urlsafe(24)
    with closing(db()) as c:
        c.execute("INSERT INTO codes VALUES(?,?,?)", (digest(code), int(time.time()+hours*3600), limit))
    return code


def reserve(token):
    with closing(db()) as c:
        key = digest(token)
        now = int(time.time())
        changed = c.execute("UPDATE codes SET remaining=remaining-1 WHERE hash=? AND expires>? AND remaining>0",
                            (key, now)).rowcount
        if changed:
            return 200
        row = c.execute("SELECT expires FROM codes WHERE hash=?", (key,)).fetchone()
        return 401 if not row else (403 if row[0] <= now else 402)


def encode(kind, body, mime, model, inspect_audio=None):
    if kind == "ASR":
        if not mime.startswith("multipart/form-data;") or len(mime)>256:
            raise ValueError()
        msg = BytesParser(policy=email.policy.default).parsebytes(
            b"Content-Type: "+mime.encode("ascii")+b"\r\n\r\n"+body)
        files = [part for part in msg.iter_parts()
                 if part.get_param("name",header="content-disposition") == "file"]
        if len(files)!=1:
            raise ValueError()
        data = files[0].get_payload(decode=True)
        if not data:
            raise ValueError()
        if inspect_audio is not None:
            inspect_audio(data)
        ext = "wav" if data.startswith(b"RIFF") else "m4a"
        out = EmailMessage()
        out.make_mixed()
        out.replace_header("Content-Type","multipart/form-data")
        for field, value in (("model",model),("language","zh"),("response_format", os.getenv("ASR_FORMAT","verbose_json"))):
            part=EmailMessage()
            part.add_header("Content-Disposition","form-data",name=field)
            part.set_payload(value)
            out.attach(part)
        part=EmailMessage()
        part.add_header("Content-Disposition","form-data",name="file",filename="dream."+ext)
        part["Content-Type"]="audio/"+("mp4" if ext=="m4a" else "wav")
        # Build the file part in binary. MIME serializers can normalize newlines in audio.
        boundary="trial"+secrets.token_hex(16)
        out.set_boundary(boundary)
        sep=b"--"+boundary.encode()
        prefix=out.as_bytes(policy=email.policy.HTTP).split(b"\r\n\r\n",1)[1].split(sep+b"--")[0]
        raw=prefix+sep+b"\r\n"+part.as_bytes(policy=email.policy.HTTP)+data+b"\r\n"+sep+b"--\r\n"
        return raw, "multipart/form-data; boundary="+boundary
    value=json.loads(body)
    if kind=="CHAT":
        msgs=value["messages"]
        if len(msgs)!=2 or [m["role"] for m in msgs]!=["system","user"]:
            raise ValueError()
        if not all(isinstance(m["content"], str) for m in msgs):
            raise ValueError()
        obj=dict(messages=[dict(role=m["role"],content=m["content"]) for m in msgs],
                 temperature=min(1,max(0,float(value.get("temperature",.3)))),
                 max_tokens=min(1600,max(1,int(value.get("max_tokens",1200)))))
    else:
        if not isinstance(value["input"],str) or len(value["input"])>2048:
            raise ValueError()
        obj={"input":value["input"]}
    return json.dumps(dict(model=model,**obj),ensure_ascii=False).encode(), "application/json"


class NoRedirect(http.HTTPRedirectHandler):
    def redirect_request(self,*args,**kwargs):
        return None


def forward(kind,path,body,mime):
    base=os.environ[kind+"_BASE"].rstrip("/")
    url=urlsplit(base)
    if (not url.hostname or url.username or url.query or url.fragment or
        (url.scheme!="https" and not(url.scheme=="http" and url.hostname=="127.0.0.1"))):
        raise RuntimeError("invalid upstream")
    raw,ct=encode(kind,body,mime,os.environ[kind+"_MODEL"])
    if kind=="CHAT" and url.hostname=="api.deepseek.com" and os.environ["CHAT_MODEL"]=="deepseek-flash":
        obj=json.loads(raw)
        obj["thinking"]={"type":"disabled"}
        if json.loads(body).get("response_format")=={"type":"json_object"}:
            obj["response_format"]={"type":"json_object"}
        raw=json.dumps(obj,ensure_ascii=False).encode("utf-8")
    req=http.Request(base+path[3:],raw,{"Content-Type":ct,"Authorization":"Bearer "+os.environ[kind+"_KEY"]})
    with http.build_opener(NoRedirect).open(req,timeout=85 if kind=="ASR" else 48) as r:
        data=json.loads(r.read(2_000_000))
        keys={"ASR":["text","duration","segments"],"CHAT":["choices"],"EMBED":["data"]}[kind]
        if keys[0] not in data:
            raise RuntimeError("bad reply")
        return {k:data[k] for k in keys if k in data}


class Gateway(BaseHTTPRequestHandler):
    def log_message(self,*_):
        pass

    def reply(self,status,payload=None):
        body=json.dumps(payload or {"error":status}).encode()
        self.send_response(status)
        self.send_header("Content-Type","application/json")
        self.send_header("Content-Length",str(len(body)))
        self.send_header("Cache-Control","no-store")
        self.end_headers()
        self.wfile.write(body)

    def do_POST(self):
        kind=ROUTES.get(self.path)
        if not kind:
            return self.reply(404)
        if not all(os.getenv(kind+"_"+v) for v in ["MODEL","BASE","KEY"]):
            return self.reply(503)
        if not SLOTS.acquire(False):
            return self.reply(429)
        try:
            self.connection.settimeout(15)
            length=int(self.headers.get("Content-Length","0"))
            if length<=0 or length>(8_388_608 if kind=="ASR" else 32768):
                return self.reply(413)
            header=self.headers.get("Authorization","")
            if not header.startswith("Bearer "):
                return self.reply(401)
            status=reserve(header[7:])
            if status!=200:
                return self.reply(status)
            body=self.rfile.read(length)
            if len(body)!=length:
                return self.reply(400)
            self.reply(200,forward(kind,self.path,body,self.headers.get("Content-Type","")))
        except HTTPError as e:
            self.reply(429 if e.code==429 else 502)
        except (ValueError,KeyError,TypeError,IndexError):
            self.reply(400)
        except Exception:
            self.reply(502)
        finally:
            SLOTS.release()


if __name__=="__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("action",choices=["issue","serve"])
    parser.add_argument("--hours",type=int,default=24)
    parser.add_argument("--limit",type=int,default=40)
    parser.add_argument("--port",type=int,default=8787)
    args=parser.parse_args()
    if args.action=="issue":
        print(issue(args.limit,args.hours))
    else:
        ThreadingHTTPServer(("127.0.0.1",args.port),Gateway).serve_forever()
