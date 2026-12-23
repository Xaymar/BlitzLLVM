"""python drive.py <samples folder> <out folder>: copies of Bombfinder and EPaintPlus that press their own buttons (test hooks). Not for merging."""
import os, sys
src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
read = lambda p: open(os.path.join(src, p), 'rb').read().decode('latin1').replace('\r\n', '\n')
def save(n, s): open(os.path.join(out, n), 'w', encoding='latin1', newline='\n').write(s)
def sub(s, a, b):
    assert a in s, a
    return s.replace(a, b, 1)
EV = 'SetEnv "BLITZLLVM_TEST_EVENTS",'
s = read('Birdie/bombfinder.bb')
s = sub(s, 'While WaitEvent()<>$803\n', 'Global tick=0,lg=WriteFile("log.txt")\nCreateTimer 4\nWhile WaitEvent()<>$803\n\tIf EventID()=$4001 Then Drive()\n')
s += '''
Function Drive()
	tick=tick+1
	WriteLine lg,"tick "+tick
	If tick<=12 Then ''' + EV + '''"@"+window+",p"+(16+16*((tick*5) Mod 16))+":"+(35+16*((tick*3) Mod 16))+",m1"
	;BOMB
	If tick=16 Then WriteLine lg,"survived":End
End Function
'''
save('numbers.bb', s)
save('crash.bb', sub(s, '\t;BOMB\n', '''	If tick=13
		For b.point=Each point
			If b\\bomb Then hx=b\\x:hy=b\\y
		Next
		WriteLine lg,"clicking a bomb"
		''' + EV + '''"@"+window+",p"+(13+16*hx)+":"+(35+16*hy)+",m1"
	EndIf
'''))
s = read('EdzUp/EPaintPlus.bb')
s = sub(s, 'While WaitEvent()<>$803 \n', 'Global tick=0,lg=WriteFile("log.txt")\nCreateTimer 4\nWhile WaitEvent()<>$803\n\tIf EventID()=$4001\n\t\ttick=tick+1\n\t\tIf tick=3 Then ActivateWindow ColorWindow:' + EV + '"@"+ColorWindow+",p50:"+(ClientHeight(ColorWindow)-8)+",m1"\n\t\tIf tick=12 Then WriteLine lg,"survived":End\n\tEndIf\n')
s = sub(s, 'Case ColorChanger: RequestColor PenR, PenG, PenB', 'Case ColorChanger: ' + EV + '"@"+OwnWindow()+",p208:168,m1":WriteLine lg,"answer "+RequestColor(PenR,PenG,PenB)')
s = sub(s, 'Function createant', 'Function OwnWindow()\n\tt=CreateWindow("t",0,0,50,50,0,0):FreeGadget t\n\tReturn t+1\nEnd Function\nFunction createant')
save('epaint.bb', s)
