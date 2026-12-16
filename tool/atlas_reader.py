"""Export the bundled public snapshot as an offline, searchable reading copy."""
from pathlib import Path
import html
import json
import sys

data = json.loads((Path(__file__).resolve().parent.parent /
                   'assets/kb/kb_snapshot.json').read_text(encoding='utf-8'))
labels = dict(image='意象', action='动作', role='人物角色', place='地点',
              sensation='身体感受', emotion='情绪', plot='情节')
lanes = dict(guide='情境解读', science='睡眠研究', psych_history='心理学与思想史',
             dream_book='民俗与历史梦书', religion_lit='宗教、文学与民族志',
             astrology='星座与象征传统', reflection='自我提问')


def idx(table, key="id"):
    return {r[key]: r for r in data[table]}


names, cards = idx('concepts'), idx('cards')
sources, versions, passages = idx('sources'), idx('source_versions'), idx('passages')
content = idx('card_revisions', 'card_id')
aliases = {i: [] for i in names}
links = {i: set() for i in names}
references = {i: [] for i in cards}
for a in data['aliases']:
    aliases[a['concept_id']].append(a['alias'])
for edge in data['edges']:
    a, b = edge['from_id'], edge['to_id']
    links[a].add(b)
    links[b].add(a)
for ev in data['card_evidence']:
    if content[ev['card_id']]['revision'] != ev['revision']:
        continue
    p = passages[ev['passage_id']]
    v = versions[p['source_version_id']]
    source = sources[v['source_id']]
    references[ev['card_id']].append((p, v, source))

esc = html.escape


def card_html(cid):
    c, r = cards[cid], content[cid]
    lane = 'guide' if cid.startswith('guide_') else c['kind']
    refs = references[cid]
    level = ('个人联想 · AI 辅助编写' if lane == 'guide' else '记录练习' if lane == 'reflection' else
             '原文已核' if any(p['evidence_state'] == 'verbatim' for p, _, _ in refs) else
             '仅目录' if cid.startswith('card_catalog') else '背景导读')
    body = esc(r['statement'])
    if lane == 'guide':
        body = body.replace('。', '。</p><p>', 1)
    out = f'<article data-lane="{lane}"><small>{lanes[lane]}　·　{level}</small><h3>{esc(r["title"])}</h3><p>{body}</p>'
    if lane not in ['guide', 'reflection']:
        out += '<aside>' + esc(r.get('limits') or '') + '</aside>'
        for p, v, s in refs:
            url = v.get('url') or ''
            title = esc(' · '.join(x for x in (v.get('authors'), s['title'], p.get('locator')) if x))
            if p.get('quote'):
                out += '<blockquote>' + esc(p['quote'][:150]) + ('…' if len(p['quote']) > 150 else '') + '</blockquote>'
            if url.startswith('https://'):
                title = f'<a target="_blank" rel="noopener noreferrer" href="{esc(url)}">{title} ↗</a>'
            out += f'<footer>{title}</footer>'
    return out + '</article>'


def section(cid):
    name = names[cid]['name']
    group = names[cid]['kind']
    ids = [x for x, c in cards.items() if c['concept_id'] == cid and c['status']=='published']
    ids.sort(key=lambda x: 0 if x.startswith('guide_') else 3 if x.startswith('card_catalog_') else
             2 if cards[x]['kind']=='reflection' else 1)
    tags = ' '.join(aliases[cid])
    edges = ''.join(f'<button data-to="{esc(k)}">{esc(names[k]["name"])} ↗</button>' for k in sorted(links[cid]))
    return (f'<section id="{esc(cid)}" data-cat="{group}" data-tags="{esc(tags)}"><h2>{esc(name)}'
            f'<em>{labels[group]}</em></h2>' + ''.join(card_html(i) for i in ids)
            + f'<nav>关联阅读　{edges}</nav></section>')


page = """<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>梦境档案员 · 离线意象手册</title>
<style>
*{box-sizing:border-box}body{background:#0e1224;color:#e9ebfc;margin:0;font:16px/1.8 system-ui,"Microsoft Yahei",sans-serif}
main,header{max-width:980px;padding:0 5vw;margin:auto}header{padding-top:40px;background:radial-gradient(ellipse at 75% 0%,#373969,transparent 65%)}
h1,h2,h3{line-height:1.5;margin:6px 0}h1{font-size:clamp(26px,4vw,42px);letter-spacing:.05em}h2{font-size:25px}h3{font-size:18px}
p{margin:8px 0}small,em,a{color:#86ddd1}small{font-size:13px}em{margin-left:14px;font:14px system-ui}
section{margin:24px 0 36px;scroll-margin-top:185px}article{margin:12px 0;background:#1a213b;padding:18px 22px;border-radius:17px;overflow-wrap:anywhere}
article[data-lane=guide]{background:linear-gradient(125deg,#282852,#1b273f)}nav,aside,footer,header p{color:#bbc2df;font-size:14px}
aside{margin-top:14px}footer{line-height:1.5;border-top:1px solid #414964;padding-top:12px;margin-top:12px}
blockquote{color:#dfd2ff;margin:12px 0;border-left:3px solid #927ff2;padding-left:12px;font-family:serif}
#controls{position:sticky;top:0;background:#0e1224f5;padding:14px 0 9px;box-shadow:0 1px #3c425e}
select,button,input{font:inherit;background:#202942;color:inherit;border:1px solid #475475;border-radius:12px;padding:7px 11px;min-width:0}
button{cursor:pointer;margin:2px;font-size:14px}button:hover,button:focus{background:#49477d}input{width:100%;margin-bottom:9px}
.row{display:grid;grid-template-columns:1fr 1.3fr auto;gap:6px;font-size:14px}
#status{font-size:13px;color:#bbbce5;margin-top:8px}#intro{padding-top:16px}a{text-decoration:none}a:hover{text-decoration:underline}
@media(max-width:480px){main,header{padding-left:16px;padding-right:16px}article{padding:16px}select{padding:9px 4px}}
</style></head><body><header><small>梦境档案员　/　0.5.1　·　离线阅读版</small><h1>梦里的事，有几种读法？</h1>
<p>从一个画面、一种感觉或一句原话出发。个人联想只供回想，文学和梦书保留各自的时代背景。点击出处会联网打开资料页。</p></header><main>
<div id="controls"><input type="search" placeholder="试试搜索被追、鲸鱼、李清照、P.3908" aria-label="查找" id="query">
<div class="row"><select aria-label="主题" id="topic"><option value="">全部主题</option>"""
page += ''.join(f'<option value="{k}">{v}</option>' for k,v in labels.items())
page += '</select><select id="lane" aria-label="资料"><option value="">全部资料类型</option>'
page += ''.join(f'<option value="{k}">{v}</option>' for k,v in lanes.items())
page += '</select><button id="reset">重置</button></div><div id="status"></div></div><div id="intro">常用词条　'
page += ''.join(f'<button data-to="{i}">{names[i]["name"]}</button>' for i in ('snake','water','chaseplay','catchup','lighthouse','teeth'))
page += '</div><div id="list">'
first = ['snake','water','stairs','chaseplay','catchup']
page += ''.join(section(k) for k in first + [k for k in names if k not in first])
page += """</div><script>
const el=id=>document.getElementById(id), parts=Array.from(document.querySelectorAll('section'));
const norm=x=>x.toLowerCase().replace(/[ ，。？！、]/g,'');
const rows=parts.map(s=>({s,tags:s.dataset.tags.split(' ').map(norm),items:Array.from(s.querySelectorAll('article')).map(a=>[a,norm(a.textContent)])}));
function show(target){
 const q=norm(el('query').value), t=el('topic').value,l=el('lane').value;
 let total=0, n=0;
 for(const {s,tags,items} of rows){
  const matched=tags.includes(q), ok=(!t||t===s.dataset.cat)&&(!target||target===s.id);
  let found=0;
  for(const [a,txt] of items){
   const pass=ok&&(!l||l===a.dataset.lane)&&(!q||matched||txt.includes(q));
   a.hidden=!pass;
   if(pass){total++;found++}
  }
  s.hidden=found===0;
  if(found){n++;el('list').append(s)}
 }
 if(q)for(const {s,tags} of rows)if(!s.hidden&&tags.includes(q))el('list').prepend(s);
 el('status').textContent=n?n+' 个词条　·　'+total+' 张卡　·　仅搜索本机内容':'未找到匹配内容，可以换用短词或重置筛选。';
}
function reset(id){for(const k of ['topic','lane','query'])el(k).value='';show(id);window.scrollTo(0,0)}
document.addEventListener('click',e=>{if(e.target.dataset.to)reset(e.target.dataset.to)});
for(const k of ['query','topic','lane'])el(k).oninput=()=>{show();window.scrollTo(0,0)};
el('reset').onclick=()=>reset();show();
</script></main></body></html>"""
Path(sys.argv[1] if len(sys.argv)>1 else 'atlas.html').write_text(page,encoding='utf-8')
