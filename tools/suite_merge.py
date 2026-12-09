#!/usr/bin/env python3
# Merges programs of tests/suite into one program of several parts (sections, see tests/suite/check.bb), for #1131: fewer programs to
# compile and start. Each program becomes a Function Test_<name>() with Section "<program>" first; its types, functions, Consts and
# Globals stay at the top level right above it. Every Global, Const, Dim and label, and any type or function name that two programs
# declare, gets the program's name (without its area) as a suffix. A Global is declared at the top and gets its value where the
# program gave it; a Dim is declared at the top and stays where it was; Data and the labels in front of it stay at the top level,
# where Restore finds them; a top-level End becomes Return; other Includes go to the top once.
#
#   python3 tools/suite_merge.py <merged.bb> "<first comment line>" <program.bb>...
#
# Then make <merged>.out from the old programs: their stdout one after the other, and the merged program's own lines for the programs
# that printed no "N checks passed" line (see tests/suite/expect_output.cmake). What does not merge as it is: Gosub (not allowed in
# a function), ;#pragma compatibility (only for a whole program), programs that only pass in a fresh process (handles, global
# state), and programs that ctest runs with their own environment or locks (code/compiler/CMakeLists.txt).
import re,sys,os,collections
out_name=sys.argv[1]; title=sys.argv[2]; files=sys.argv[3:]
DECL=re.compile(r'^\s*(type|function|global|const|dim)\s+(.*)',re.I)
def declared(text,kinds=('type','function','global','const','dim')):
	names=set()
	for l in text.split('\n'):
		code=l.split(';')[0]
		m=DECL.match(code)
		if not m: continue
		kw=m.group(1).lower(); rest=m.group(2)
		if kw not in kinds: continue
		if kw in('type','function'):
			names.add(re.match(r'[A-Za-z_]\w*',rest).group(0).lower())
		else:
			# split on commas outside parentheses
			depth=0;cur='';parts=[]
			for ch in rest:
				if ch=='(' :depth+=1
				if ch==')':depth-=1
				if ch==',' and depth==0: parts.append(cur);cur=''
				else: cur+=ch
			parts.append(cur)
			for p in parts:
				mm=re.match(r'\s*([A-Za-z_]\w*)',p)
				if mm: names.add(mm.group(1).lower())
	return names
def split_top(rest):
	depth=0;cur='';parts=[];q=False
	for ch in rest:
		if ch=='"': q=not q
		if not q and ch=='(' :depth+=1
		if not q and ch==')':depth-=1
		if ch==',' and depth==0 and not q: parts.append(cur);cur=''
		else: cur+=ch
	parts.append(cur)
	return parts
texts={f:open(f,encoding='utf-8').read() for f in files}
count=collections.Counter()
for f in files:
	for n in declared(texts[f]): count[n]+=1
for n in declared(open(os.path.join(os.path.dirname(files[0]) or '.','check.bb')).read()): count[n]+=1
def rename(text,names,suffix):
	# whole words outside string literals
	out=[]
	for line in text.split('\n'):
		parts=re.split(r'("[^"]*")',line)
		for i in range(0,len(parts),2):
			# don't touch comments
			seg=parts[i]
			c=seg.find(';')
			code,com=(seg,'') if c<0 else (seg[:c],seg[c:])
			for n in names:
				code=re.sub(r'(?<![\w\\])('+re.escape(n)+r')(?=[\W]|$)',lambda m:m.group(1)+'_'+suffix,code,flags=re.I)
			parts[i]=code+com
			if c>=0:
				parts[i+1:]=[''.join(parts[i+1:])] if i+1<len(parts) else []
				break
		out.append(''.join(parts))
	return '\n'.join(out)
decls=[];bodies=[];calls=[];includes=[]
for f in files:
	case=os.path.basename(f)[:-3]
	short=re.sub(r'^[a-z0-9]+_','',case)
	text=texts[f]
	dup={n for n in declared(text) if count[n]>1}|declared(text,('global','const','dim'))|{m.lower() for m in re.findall(r'^\s*\.(\w+)',text,re.M)}
	if dup: text=rename(text,dup,short)
	lines=text.split('\n')
	i=0;hdr=[]
	while i<len(lines) and lines[i].startswith(';'):
		if 'COPYRIGHT' not in lines[i] and not lines[i].startswith('; Copyright'): hdr.append(lines[i])
		i+=1
	body=[];dec=[];block=None;dimmed=set()
	rest=lines[i:]
	data_labels=set()
	for k,l in enumerate(rest):
		if re.match(r'\s*\.\w+',l):
			nxt=next((x for x in rest[k+1:] if x.strip() and not x.strip().startswith(';')),'')
			if re.match(r'\s*data\b',nxt,re.I): data_labels.add(k)
	for k,l in enumerate(rest):
		s=l.strip(); low=s.lower()
		if not block and (k in data_labels or re.match(r'data\b',low)):
			# Data and the labels that Restore names stay at the top level, where Restore finds them.
			dec.append(s); continue
		if block:
			dec.append(l)
			if re.match(r'end\s*'+block+r'\b',low): block=None
			continue
		if re.match(r'(type|function)\s',low):
			block=low.split()[0]; dec.append(l); continue
		if re.match(r'include\s+"check\.bb"',low): continue
		if re.match(r'include\s',low):
			if s not in includes: includes.append(s)
			continue
		if re.match(r'end\s*(;.*)?$',low):
			body.append(l.replace(s.split(';')[0].strip(),'Return',1)); continue
		if re.match(r'const\s',low): dec.append(l); continue
		if re.match(r'global\s',low):
			# Declared at the top, given its value where it was: a value such as CreatePivot() has to come after this part's Graphics3D.
			code,_,com=s.partition(';')
			names=[];sets=[]
			for part in split_top(code.strip()[6:].strip()):
				if '=' in part:
					lhs,rhs=part.split('=',1); lhs=lhs.strip()
					names.append(lhs); sets.append(re.match(r'[A-Za-z_]\w*',lhs).group(0)+' = '+rhs.strip())
				else: names.append(part.strip())
			dec.append('Global '+', '.join(names)+((' ;'+com) if com else ''))
			for st in sets: body.append(st)
			continue
		if re.match(r'dim\s',low):
			# Declared once at the top (functions may use it), and Dim again where it was, which may size or clear it.
			nm=re.match(r'dim\s+(\w+)',low).group(1)
			if nm not in dimmed: dimmed.add(nm); dec.append(l.strip())
			body.append(l); continue
		if re.match(r'done\s*\(?\s*"',low): continue
		body.append(l)
	while body and not body[0].strip(): body.pop(0)
	while body and not body[-1].strip(): body.pop()
	while dec and not dec[0].strip(): dec.pop(0)
	decls.append(f'; --- {short} ---\n'+'\n'.join(hdr+dec).rstrip())
	bodies.append(f'Function Test_{short}()\n\tSection "{case}"\n'+'\n'.join(('\t'+x if x.strip() else x) for x in body)+'\nEnd Function\n')
	calls.append(f'Test_{short}()')
name=os.path.basename(out_name)[:-3]
parts=[d+'\n\n'+b for d,b in zip(decls,bodies)]
src=(f'; {title}\n; Each part was a program of its own, and its section has its name: a failure names it ("<section>: <check>: ...") and\n; {name}.out holds what every part has to print.\nInclude "check.bb"\n'+''.join(i+'\n' for i in includes)+'\n'
	 +'\n'.join(parts)+'\n'+'\n'.join(calls)+f'\nDone("{name}")\n')
open(out_name,'w',encoding='utf-8').write(src)
print('renamed:',sorted(n for n in count if count[n]>1))
