#!/usr/bin/env python3
"""Writes code/runtime/source/scene/entity_entries.cpp: the _p entry points for typed entity handles of the entity commands
that are not written with BB_ENTITY_COMMAND (see scene/internal.hpp)."""
import re,glob,os,sys
sys.path.insert(0,os.path.dirname(os.path.abspath(__file__)))
import builtins_text
ROOT=os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
inc=builtins_text.read(ROOT)
fams=['Entity','CameraEntity','LightEntity','MeshEntity','SpriteEntity','TerrainEntity','MD2Entity','BSPEntity']
def is_ent(t):
    t=t.lstrip('@').rstrip('?')
    return any(a in fams for a in t.split('/'))
src=''
for f in sorted(glob.glob(ROOT+'/code/runtime/source/**/*.cpp', recursive=True)+glob.glob(ROOT+'/code/runtime/source/**/*.c', recursive=True)):
    if f.endswith('scene/entity_entries.cpp'): continue
    src+=open(f).read()+'\n'
have_p=set(re.findall(r'\b(bb_[a-z_0-9]+)_p\(',src))|set(re.findall(r'BB_ENTITY_COMMAND(?:_[A-Z]+)?\([^,]+, (bb_[a-z_0-9]+),',src))
out=[];todo=[];seen=set()
for m in re.finditer(r'\{ "([^"]+)", "(bb_[a-z_0-9]+)", \'(.)\', "([^"]*)",.*"([^"]*\|[^"]*)" \}',inc):
    name,sym,ret,codes,h=m.groups()
    rt,ps=h.split('|',1); ps=ps.split(',') if ps else []
    if not (is_ent(rt) or any(is_ent(p) for p in ps)): continue
    if sym in have_p or sym in seen: continue
    seen.add(sym)
    d=re.search(r'^[ \t]*([a-zA-Z_0-9\* ]+?)\s*\b%s\(([^)]*)\)\s*\{'%sym,src,re.M)
    if not d: todo.append(name+' (no definition)'); continue
    cret=d.group(1).strip(); params=[x.strip() for x in d.group(2).split(',') if x.strip() and x.strip()!='void']
    # vector/matrix results put an out pointer first
    offset=len(params)-len(codes)
    if offset<0: todo.append(name+' (params)'); continue
    newp=[];args=[]
    for i,pdecl in enumerate(params):
        pname=re.split(r'[\s\*&]+',pdecl)[-1]
        j=i-offset
        if 0<=j<len(ps) and is_ent(ps[j]):
            optional=ps[j].endswith('?') or j>=int(re.search(r'"%s", "%s", \'.\', "[^"]*", (\d+)'%(name,sym),inc).group(1))
            newp.append('bb_handle_header* '+pname)
            args.append('bb_entity_%s(%s, "%s")'%('maybe' if optional else 'need',pname,name))
        else:
            newp.append(pdecl); args.append(pname)
    call='%s(%s)'%(sym,', '.join(args))
    if is_ent(rt):
        body='return bb_entity_handle(%s);'%call; r='bb_handle_header*'
    else:
        r=cret; body=('' if cret=='void' else 'return ')+call+';'
    # Laid out as .clang-format lays it out (the block of extern "C" indented, the brace after the parameters).
    out.append('\t%s %s_p(%s) {\n\t\t%s\n\t}\n'%(r,sym,', '.join(newp) or 'void',body))
    decl=d.group(0)[:-1].strip()
    out[-1]=('\t%s;\n\n'%decl)+out[-1]
if todo:
    raise SystemExit('No definition found for: ' + ', '.join(todo))
HEAD = """// The entry points for typed entity handles (modern) of the entity commands that are not written with BB_ENTITY_COMMAND: each takes
// the handles themselves, gives the command the numbers its entities have (bb_entity_need reads them from the entity, a runtime
// error for Null or a freed one) and gives back a handle for an entity it gives. Made by tools/entity_entries.py from
// code/frontend/source/builtins.inc; run it again after adding an entity command, or write the command with BB_ENTITY_COMMAND.
#include <stdint.h>
#include "core/handles.hpp"

extern "C" {
	int32_t bb_entity_need(bb_handle_header* handle, const char* what);
	int32_t bb_entity_maybe(bb_handle_header* handle, const char* what);
	bb_handle_header* bb_entity_handle(int32_t number);

"""
with open(os.path.join(ROOT, 'code/runtime', 'source', 'scene/entity_entries.cpp'), 'w', newline='\n') as f:
    f.write(HEAD + '\n'.join(out) + '} // extern "C"\n')
print(len(out), 'entry points')
