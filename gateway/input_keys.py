"""Run interactively as root, only on the host. Never accepts arguments."""
import getpass
import os
import re
import secrets
import tempfile
from pathlib import Path

base=Path('/etc/dream-trial')
os.umask(0o077)
def provision(name, data):
    with tempfile.NamedTemporaryFile(dir=base,delete=False) as out:
        out.write(data)
        out.flush()
        os.fsync(out.fileno())
    os.replace(out.name,base/name)

if __name__=='__main__':
    if os.geteuid()!=0 or not os.isatty(0):
        raise SystemExit('Run from a root terminal')
    chat=getpass.getpass('WAIT_CHAT: ').strip()
    asr=getpass.getpass('WAIT_ASR: ').strip()
    for val in (chat,asr):
        if not re.fullmatch(r'sk-[a-zA-Z0-9_-]{25,180}',val):
            raise SystemExit('Invalid format')
    if not (base/'pepper').exists():provision('pepper',secrets.token_bytes(32))
    provision('chat',chat.encode())
    provision('asr',asr.encode())
    print('Provisioned')
