#!/usr/bin/env python3
"""Contrôles statiques (sans compilateur) : imports, clés de traduction, chaînes, arguments nommés.
Usage : python3 scripts/static_checks.py   (depuis la racine du projet)"""
import re,glob,os
files=sorted(glob.glob('lib/**/*.dart',recursive=True)+glob.glob('test/*.dart'))
src={f:open(f).read() for f in files}
nocomment={f:re.sub(r"//.*","",s) for f,s in src.items()}
defs={}
pc=re.compile(r'^(?:abstract\s+)?(?:class|enum|typedef|mixin)\s+(\w+)',re.M)
pv=re.compile(r'^(?:const|final)\s+(?:[\w<>?,\s{}()]+?\s+)?(\w+)\s*=',re.M)
pf=re.compile(r'^(?:Future<[\w<>?, ]+>|Future|void|String|int|bool|double|Color|Widget|List<[\w<>?, ]+>|Map<[\w<>?, ]+>|Set<[\w<>?, ]+>|[A-Z]\w*\??)\s+(\w+)\s*\(',re.M)
for f,s in src.items():
    for pat in (pc,pv,pf):
        for m in pat.finditer(s):
            if m.group(1)!='main' and not m.group(1).startswith('_'): defs.setdefault(m.group(1),set()).add(os.path.normpath(f))
imp=re.compile(r"^(import|export) '([^':]+)'",re.M)
direct={}
for f,s in src.items():
    i=[];e=[]
    for k,p in imp.findall(s):
        t=os.path.normpath(os.path.join(os.path.dirname(f),p)); (i if k=='import' else e).append(t)
    direct[os.path.normpath(f)]=(i,e)
def reach(f):
    out={f}; st=list(direct[f][0]); out|=set(st)
    while st:
        x=st.pop()
        for e in direct.get(x,([],[]))[1]:
            if e not in out: out.add(e); st.append(e)
    return out
bad=0
for f in files:
    nf=os.path.normpath(f); s=src[f]
    interp=' '.join(re.findall(r'\$\{([^}]*)\}',s))+' '+' '.join(re.findall(r'\$([A-Za-z_]\w*)',s))
    body=re.sub(r"'(?:\\.|[^'\\])*'","''",s); body=re.sub(r'"(?:\\.|[^"\\])*"','""',body); body=re.sub(r"//.*","",body)+' '+interp
    r=reach(nf)
    for w in set(re.findall(r'\b[A-Za-z]\w*\b',body)):
        if w in defs and not (defs[w]&r): print('NO IMPORT',f,w); bad+=1
    for x in direct[nf][0]+direct[nf][1]:
        if not os.path.exists(x): print('MISSING FILE',f,x); bad+=1
print('1. import/symbol problems:',bad,'(test/models_test.dart : faux positif connu)')
allsrc=''.join(s for f,s in src.items() if 'app_translations' not in f)
used=set(re.findall(r"\btr\(\s*'([a-zA-Z0-9_]+)'\s*\)",allsrc))
# clés construites dynamiquement
used|={f'cycle_{c}' for c in ['primary','middle','secondary','mixed']}|{f'cycle_{c}_sub' for c in ['primary','middle','secondary','mixed']}|{f'lang_{l}' for l in ['en','ar','fr']}|{f'period_{p}' for p in ['M1','M2','E1','E2']}|{f'period_long_{p}' for p in ['M1','M2','E1','E2']}
used|={f'ts_term_{n}' for n in (1,2,3)}|{'ts_attempt1','ts_attempt2','ts_phase_1','ts_phase_2'}
t=src['lib/utils/app_translations.dart']
for lang in ['ar','fr','en']:
    i=t.index("    '%s': {"%lang); j=t.index("    },",i)
    keys=set(re.findall(r"'([a-zA-Z0-9_]+)':",t[i:j]))
    print('2.',lang,'missing keys:',sorted(used-keys))
def lex(s,fn):
    i=0;n=len(s);line=1;errs=[]
    def skip():
        nonlocal i,line
        raw=False
        if s[i] in 'rR' and i+1<n and s[i+1] in '\'"': raw=True; i+=1
        q=s[i]; tri=s[i:i+3]==q*3; st=line
        i+=3 if tri else 1
        while i<n:
            c=s[i]
            if c=='\n':
                line+=1
                if not tri: errs.append((fn,st)); i+=1; return
            if not raw and c=='\\':
                if s[i+1]=='\n': line+=1
                i+=2; continue
            if not raw and c=='$' and i+1<n and s[i+1]=='{':
                i+=2; d=1
                while i<n and d>0:
                    ch=s[i]
                    if ch=='\n': line+=1
                    if ch in '\'"': skip(); continue
                    if ch=='{': d+=1
                    elif ch=='}': d-=1
                    i+=1
                continue
            if tri:
                if s[i:i+3]==q*3: i+=3; return
            elif c==q: i+=1; return
            i+=1
        errs.append((fn,st))
    while i<n:
        c=s[i]
        if c=='\n': line+=1; i+=1
        elif s[i:i+2]=='//':
            while i<n and s[i]!='\n': i+=1
        elif c in '\'"': skip()
        elif c in 'rR' and i+1<n and s[i+1] in '\'"' and (i==0 or not (s[i-1].isalnum() or s[i-1]=='_')): skip()
        else: i+=1
    return errs
errs=[]
for f,s in src.items(): errs+=lex(s,f)
print('3. string errors:',errs)
def mp(s,i):
    d=0;j=i;q=None;n=len(s)
    while j<n:
        ch=s[j]
        if q:
            if ch=='\\': j+=2; continue
            if ch==q: q=None
        else:
            if ch in "'\"": q=ch
            elif ch=='(': d+=1
            elif ch==')':
                d-=1
                if d==0: return j
        j+=1
    return -1
def sp(s):
    parts=[];d=0;cur='';q=None;i=0
    while i<len(s):
        c=s[i]
        if q:
            cur+=c
            if c=='\\' and i+1<len(s): cur+=s[i+1]; i+=2; continue
            if c==q: q=None
        else:
            if c in "'\"": q=c; cur+=c
            elif c in '([{': d+=1; cur+=c
            elif c in ')]}': d-=1; cur+=c
            elif c=='>' and i>0 and s[i-1]=='=': cur+=c
            elif c==',' and d==0: parts.append(cur); cur=''
            else: cur+=c
        i+=1
    if cur.strip(): parts.append(cur)
    return parts
def ci(s,name,bs):
    cm=re.search(r'\n  (?:const\s+)?%s\s*\('%re.escape(name),s[bs:])
    if not cm: return None
    i=bs+cm.end()-1; j=mp(s,i); inner=s[i+1:j]
    nb=re.search(r'\{(.*)\}',inner,re.S)
    pos=len([p for p in sp(inner[:nb.start()] if nb else inner) if p.strip()])
    named=set();req=set()
    if nb:
        for p in sp(nb.group(1)):
            p=p.strip()
            if not p: continue
            mm=re.search(r'(\w+)\s*$',p.split('=')[0].strip())
            if mm:
                named.add(mm.group(1))
                if p.startswith('required'): req.add(mm.group(1))
    return (named,req,pos)
pub={};priv={}
for f,s in nocomment.items():
    for m in re.finditer(r'^(?:abstract\s+)?class\s+(\w+)',s,re.M):
        info=ci(s,m.group(1),m.end())
        if info is None: continue
        (priv.setdefault(f,{}) if m.group(1).startswith('_') else pub).__setitem__(m.group(1),info)
pr=0
for f,s in nocomment.items():
    table=dict(pub); table.update(priv.get(f,{}))
    for name,(named,req,pos) in table.items():
        for m in re.finditer(r'(?<![\w.])%s\s*\('%re.escape(name),s):
            ls=s.rfind('\n',0,m.start())+1
            if re.match(r'^  (?:const\s+)?%s\s*\($'%re.escape(name),s[ls:m.end()]): continue
            if re.search(r'(class|extends|implements|with)\s+$',s[max(0,m.start()-14):m.start()]): continue
            i=m.end()-1; j=mp(s,i)
            if j<0: continue
            used=set();npos=0
            for a in sp(s[i+1:j]):
                a=a.strip()
                if not a: continue
                mm=re.match(r'^(\w+)\s*:(?!:)',a)
                if mm: used.add(mm.group(1))
                else: npos+=1
            b=[u for u in used if u not in named]; ms=[r for r in req if r not in used]
            if b or ms or npos>pos:
                print(f"4. {f}:{s[:m.start()].count(chr(10))+1} {name}(  unknown={b} missing={ms} pos={npos}/{pos}"); pr+=1
print('4. constructor problems:',pr)
