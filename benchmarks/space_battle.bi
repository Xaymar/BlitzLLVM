; The battle of the space journey (local layer): two fleets around their capital ships. Fighters pick a target of the other side, turn
; towards it and fire (LinePick against spheres), frigates shoot at fighters from their turrets, the capital ships fire broadsides at
; each other (LinePick against their hulls, triangle by triangle). Fighters slide along the hulls of the capital ships (ellipsoid to
; polygon collisions in UpdateWorld). Shots are beams in one mesh, explosions single-surface particles. Ships far from the camera show
; a coarse model.
;
; The fleets stream in: when the battle comes into reach, ships jump in a few per frame (a flash where they arrive) until the fleets
; are complete, and when it falls behind they leave the same way. Destroyed ships are replaced from their side's capital ship.

Const BA_CPU# = 2.5                  ; ships: CPU per frame (times the scale)
Const BA_GPU# = 3.0                  ; the distance within which ships show their fine model (times the detail)
Const BA_BUDGET = 12                 ; ships that jump in or out per frame
Const BA_BEAMS = 1024
Const BA_FIGHTER = 21, BA_BIG = 22
Const BA_CX# = 0.0, BA_CY# = 0.0, BA_CZ# = 3200.0

Global ba_fighters, ba_frigates, ba_want, ba_live, ba_jumps, ba_left, ba_shots, ba_hits, ba_kills, ba_player_kills, ba_lodswaps
Global ba_beammesh, ba_beamsurf, ba_beamnext, ba_flash.JourneyPs, ba_boom.JourneyPs, ba_neardist#
Dim BaModel(3, 1, 1)                 ; kind, team, lod
Dim BaBeamLife(BA_BEAMS - 1), BaBeamAX#(BA_BEAMS - 1), BaBeamAY#(BA_BEAMS - 1), BaBeamAZ#(BA_BEAMS - 1)
Dim BaBeamBX#(BA_BEAMS - 1), BaBeamBY#(BA_BEAMS - 1), BaBeamBZ#(BA_BEAMS - 1), BaBeamW#(BA_BEAMS - 1)
Dim BaCapital(1)

Type BaShip
	Field ent, model, kind, team, hp   ; ent flies, collides and is picked; model is the copy of the ship drawn on it
	Field lod                         ; the level of detail that is drawn
	Field target.BaShip
	Field speed#, turn#, cool, slot
End Type

; The ten nearest enemies in front of the ship, for the brackets of the HUD (SpBrackets in space.bb). Dimmed here, before the first
; use below: the original Blitz3D only knows an array after its Dim.
Dim SpNear.BaShip(9), SpNearD#(9)

Function BattleCreate()
	panel = SpPanelTexture(128)
	For team = 0 To 1
		If team = 0 Then r = 70 : g = 120 : b = 230 Else r = 220 : g = 80 : b = 60
		For lod = 0 To 1
			BaModel(SP_FIGHTER, team, lod) = SpShipModel(SP_FIGHTER, lod, r, g, b, panel)
			BaModel(SP_FRIGATE, team, lod) = SpShipModel(SP_FRIGATE, lod, r, g, b, panel)
			BaModel(SP_CAPITAL, team, lod) = SpShipModel(SP_CAPITAL, lod, r, g, b, panel)
		Next
	Next
	ba_fighters = Int(500 * JourneyScale * BA_CPU) + 20
	ba_frigates = Int(24 * JourneyScale * BA_CPU) + 4
	ba_want = ba_fighters + ba_frigates + 2
	ba_beammesh = CreateMesh(JourneyScene)
	ba_beamsurf = CreateSurface(ba_beammesh)
	For i = 0 To BA_BEAMS - 1
		v = AddVertex(ba_beamsurf, 0, -10000, 0, 0, 0) : AddVertex ba_beamsurf, 0, -10000, 0, 1, 0
		AddVertex ba_beamsurf, 0, -10000, 0, 1, 1 : AddVertex ba_beamsurf, 0, -10000, 0, 0, 1
		AddTriangle ba_beamsurf, v, v + 1, v + 2 : AddTriangle ba_beamsurf, v, v + 2, v + 3
		BaBeamLife(i) = 0
	Next
	EntityTexture ba_beammesh, JourneyTexture(TEX_PARTICLE, 16)
	EntityFX ba_beammesh, 1 + 2 + 16 + 32
	EntityBlend ba_beammesh, 3
	MeshCullBox ba_beammesh, -100000, -100000, -100000, 200000, 200000, 200000
	ba_flash = JourneyPsCreate(4000, JourneyTexture(TEX_PARTICLE, 32), 3, 25, 6, 0.6, 0, 180, 220, 255)
	ba_boom = JourneyPsCreate(Int(12000 * JourneyScale * BA_CPU) + 500, JourneyTexture(TEX_PARTICLE, 32), 3, 45, 2.5, 0.12, 0, 255, 170, 80)
	Collisions BA_FIGHTER, BA_BIG, 2, 2
	ba_live = 0 : ba_jumps = 0 : ba_left = 0 : ba_shots = 0 : ba_hits = 0 : ba_kills = 0 : ba_player_kills = 0 : ba_lodswaps = 0
	ba_neardist = 900 * Sqr(JourneyDetail * BA_GPU)
End Function

; Where a ship of team comes in: around its capital ship's side of the battle.
Function BaSpawnPlace(s.BaShip)
	side# = s\team * 2 - 1
	If s\kind = SP_CAPITAL Then
		PositionEntity s\ent, BA_CX + side * 1100, BA_CY + side * 120, BA_CZ + side * 400
		RotateEntity s\ent, 0, 90 * side, 0
	Else
		PositionEntity s\ent, BA_CX + side * BenchRnd(600, 1300), BA_CY + BenchRnd(-500, 500), BA_CZ + BenchRnd(-900, 900)
		RotateEntity s\ent, 0, 90 * side + BenchRnd(-30, 30), 0
	EndIf
	ResetEntity s\ent
	s\hp = 3
	If s\kind = SP_FRIGATE Then s\hp = 25
	If s\kind = SP_CAPITAL Then s\hp = 1000000
	s\target = Null
End Function

; Ship s is drawn at level lod (0 full, 1 coarse): a copy of that model takes the place of the one before, which is freed.
Function BaLod(s.BaShip, lod)
	If s\model <> 0 Then FreeEntity s\model : s\model = 0
	s\lod = lod
	If s\kind = SP_CAPITAL Then
		EntityAlpha s\ent, 1 - lod
		If lod = 0 Then Return
	EndIf
	s\model = CopyEntity(BaModel(s\kind, s\team, lod), s\ent)
	ShowEntity s\model
End Function

; A ship jumps in: its models, its place, a flash.
Function BaJumpIn(slot)
	s.BaShip = New BaShip
	s\slot = slot
	If slot < 2 Then
		s\kind = SP_CAPITAL : s\team = slot
	ElseIf slot < 2 + ba_frigates Then
		s\kind = SP_FRIGATE : s\team = slot And 1
	Else
		s\kind = SP_FIGHTER : s\team = slot And 1
	EndIf
	; A capital ship is hit on its polygons, so its full model always stays; the others are hit as spheres, which needs no mesh.
	If s\kind = SP_CAPITAL Then
		s\ent = CopyEntity(BaModel(s\kind, s\team, 0), JourneyScene)
		ShowEntity s\ent
	Else
		s\ent = CreatePivot(JourneyScene)
	EndIf
	BaLod s, 1
	NameEntity s\ent, Handle(s)
	Select s\kind
		Case SP_FIGHTER
			EntityType s\ent, BA_FIGHTER : EntityRadius s\ent, 5 : EntityPickMode s\ent, 1
			s\speed = BenchRnd(5, 7) : s\turn = 0.06
		Case SP_FRIGATE
			EntityRadius s\ent, 30 : EntityPickMode s\ent, 1
			s\speed = 1.2 : s\turn = 0.01
		Default
			EntityType s\ent, BA_BIG : EntityPickMode s\ent, 2
			s\speed = 0.3 : s\turn = 0
			BaCapital(s\team) = s\ent
	End Select
	BaSpawnPlace s
	JourneyPsEmit ba_flash, 6, EntityX(s\ent), EntityY(s\ent), EntityZ(s\ent), 0.5, 0
	ba_live = ba_live + 1 : ba_jumps = ba_jumps + 1
End Function

Function BaJumpOut(s.BaShip)
	For o.BaShip = Each BaShip
		If o\target = s Then o\target = Null
	Next
	For i = 0 To 9
		If SpNear(i) = s Then SpNear(i) = Null
	Next
	JourneyPsEmit ba_flash, 4, EntityX(s\ent), EntityY(s\ent), EntityZ(s\ent), 0.5, 0
	FreeEntity s\ent
	Delete s
	ba_live = ba_live - 1 : ba_left = ba_left + 1
End Function

; A beam from a to b, w wide, for a few frames.
Function BaBeam(ax#, ay#, az#, bx#, by#, bz#, w#)
	i = ba_beamnext
	ba_beamnext = (ba_beamnext + 1) Mod BA_BEAMS
	BaBeamAX(i) = ax : BaBeamAY(i) = ay : BaBeamAZ(i) = az : BaBeamBX(i) = bx : BaBeamBY(i) = by : BaBeamBZ(i) = bz
	BaBeamW(i) = w : BaBeamLife(i) = 6
End Function

; The beams that live, as quads from a to b turned to the camera.
Function BaBeams()
	cx# = EntityX(sp_cam, True) : cy# = EntityY(sp_cam, True) : cz# = EntityZ(sp_cam, True)
	For i = 0 To BA_BEAMS - 1
		If BaBeamLife(i) > 0 Then
			BaBeamLife(i) = BaBeamLife(i) - 1
			ax# = BaBeamAX(i) : ay# = BaBeamAY(i) : az# = BaBeamAZ(i)
			dx# = BaBeamBX(i) - ax : dy# = BaBeamBY(i) - ay : dz# = BaBeamBZ(i) - az
			vx# = cx - ax : vy# = cy - ay : vz# = cz - az
			; Across the beam and the direction to the camera.
			sx# = dy * vz - dz * vy : sy# = dz * vx - dx * vz : sz# = dx * vy - dy * vx
			l# = Sqr(sx * sx + sy * sy + sz * sz) + 0.0001
			w# = BaBeamW(i) * BaBeamLife(i) / 6.0 / l
			sx = sx * w : sy = sy * w : sz = sz * w
			v = i * 4
			VertexCoords ba_beamsurf, v, ax - sx, ay - sy, az - sz
			VertexCoords ba_beamsurf, v + 1, ax + sx, ay + sy, az + sz
			VertexCoords ba_beamsurf, v + 2, ax + dx + sx, ay + dy + sy, az + dz + sz
			VertexCoords ba_beamsurf, v + 3, ax + dx - sx, ay + dy - sy, az + dz - sz
			If BaBeamLife(i) = 0 Then
				For k = 0 To 3
					VertexCoords ba_beamsurf, v + k, 0, -10000, 0
				Next
			EndIf
		EndIf
	Next
End Function

; A random ship of the other side (a few tries).
Function BaPick.BaShip(s.BaShip)
	For tries = 1 To 6
		k = JourneyRndInt(0, ba_live - 1)
		t.BaShip = First BaShip
		; Walking k ships down the list is what a game without an index would do; most are near the start.
		For j = 1 To k Mod 64
			t = After t
			If t = Null Then t = First BaShip
		Next
		If t\team <> s\team And (t\kind = SP_FIGHTER Or s\kind <> SP_FIGHTER Or JourneyRndInt(0, 3) = 0) Then Return t
	Next
	Return Null
End Function

; A shot of s along its nose (or at its target for turrets): LinePick; a hit costs the ship hit points, and destroys it at 0.
Function BaFire(s.BaShip, range#, width#)
	ba_shots = ba_shots + 1
	If s\kind = SP_FIGHTER Then
		TFormVector 0, 0, range, s\ent, 0
		dx# = TFormedX() : dy# = TFormedY() : dz# = TFormedZ()
		TFormPoint 0, 0, 8, s\ent, 0
	Else
		t = s\target\ent
		dx# = EntityX(t) - EntityX(s\ent) : dy# = EntityY(t) - EntityY(s\ent) : dz# = EntityZ(t) - EntityZ(s\ent)
		l# = Sqr(dx * dx + dy * dy + dz * dz) + 0.001
		dx = dx / l * range : dy = dy / l * range : dz = dz / l * range
		TFormPoint 0, 0, 40, s\ent, 0
		If s\kind = SP_CAPITAL Then TFormPoint BenchRnd(-30, 30), 22, BenchRnd(-140, 140), s\ent, 0
	EndIf
	x# = TFormedX() : y# = TFormedY() : z# = TFormedZ()
	hit = LinePick(x, y, z, dx, dy, dz)
	If hit = 0 Then
		BaBeam x, y, z, x + dx, y + dy, z + dz, width
		Return
	EndIf
	BaBeam x, y, z, PickedX(), PickedY(), PickedZ(), width
	name$ = EntityName(hit)
	If name$ = "" Then Return
	v.BaShip = Object.BaShip(Int(name$))
	If v = Null Then Return
	If v\team = s\team Then Return
	ba_hits = ba_hits + 1
	v\hp = v\hp - 1
	JourneyPsEmit ba_boom, 3, PickedX(), PickedY(), PickedZ(), 0.3, 0.1
	If v\hp <= 0 Then
		ba_kills = ba_kills + 1
		JourneyPsEmit ba_boom, 30 + 60 * (v\kind = SP_FRIGATE), EntityX(v\ent), EntityY(v\ent), EntityZ(v\ent), 1.2, 0.3
		JourneyEmit sp_boom, v\ent
		BaSpawnPlace v
	EndIf
End Function

; One frame of the battle; on: it is in reach (ships jump in), otherwise they jump out.
Function BattleUpdate(on, frame)
	If on Then
		n = 0
		While ba_live < ba_want And n < BA_BUDGET
			BaJumpIn ba_live
			n = n + 1
		Wend
	Else
		n = 0
		For s.BaShip = Each BaShip
			If n < BA_BUDGET * 2 Then BaJumpOut s : n = n + 1
		Next
	EndIf
	cx# = EntityX(sp_cam, True) : cy# = EntityY(sp_cam, True) : cz# = EntityZ(sp_cam, True)
	near2# = ba_neardist * ba_neardist
	i = 0
	For s.BaShip = Each BaShip
		If s\kind <> SP_CAPITAL Then
			If s\target = Null Or ((frame + i) Mod 150) = 0 Then s\target = BaPick(s)
			If s\target <> Null Then
				t = s\target\ent
				dx# = EntityX(t) - EntityX(s\ent) : dy# = EntityY(t) - EntityY(s\ent) : dz# = EntityZ(t) - EntityZ(s\ent)
				d2# = dx * dx + dy * dy + dz * dz
				If s\kind = SP_FIGHTER Then
					; Turn towards the target, break off when too close.
					If d2 > 60 * 60 Then AlignToVector s\ent, dx, dy, dz, 3, s\turn Else AlignToVector s\ent, -dz, dy + 50, dx, 3, s\turn
					If ((frame + i) Mod 20) = 0 And d2 < 700 * 700 Then BaFire s, 800, 0.8
				ElseIf ((frame + i) Mod 30) = 0 And d2 < 1500 * 1500 Then
					BaFire s, 1600, 1.6
				EndIf
			EndIf
			MoveEntity s\ent, 0, 0, s\speed
		Else
			; Broadsides at the other capital ship.
			If ((frame + i) Mod 45) = 0 And BaCapital(1 - s\team) <> 0 Then
				For o.BaShip = Each BaShip
					If o\kind = SP_CAPITAL And o\team <> s\team Then s\target = o : Exit
				Next
				If s\target <> Null Then BaFire s, 3000, 4
			EndIf
			MoveEntity s\ent, 0, 0, s\speed
		EndIf
		; The fine model near the camera, the coarse one far away.
		dx# = EntityX(s\ent) - cx : dy# = EntityY(s\ent) - cy : dz# = EntityZ(s\ent) - cz
		lod = (dx * dx + dy * dy + dz * dz) > near2 * (1 + 20 * (s\kind = SP_CAPITAL))
		If lod <> s\lod Then
			BaLod s, lod
			ba_lodswaps = ba_lodswaps + 1
		EndIf
		i = i + 1
	Next
	BaBeams()
	JourneyPsUpdate ba_flash, sp_cam
	JourneyPsUpdate ba_boom, sp_cam
End Function

; The player's guns: at the nearest enemy fighter ahead, every few frames. Returns True when it destroyed one.
Function BattlePlayerFire()
	best.BaShip = Null
	bd# = 600 * 600
	For s.BaShip = Each BaShip
		If s\team = 1 And s\kind = SP_FIGHTER Then
			TFormPoint EntityX(s\ent), EntityY(s\ent), EntityZ(s\ent), 0, sp_ship
			If TFormedZ() > 0 Then
				d# = TFormedX() * TFormedX() + TFormedY() * TFormedY() + TFormedZ() * TFormedZ()
				If d < bd And Abs(TFormedX()) < TFormedZ() * 0.6 Then bd = d : best = s
			EndIf
		EndIf
	Next
	If best = Null Then Return False
	TFormPoint 0, 0, 8, sp_ship, 0
	x# = TFormedX() : y# = TFormedY() : z# = TFormedZ()
	BaBeam x, y, z, EntityX(best\ent), EntityY(best\ent), EntityZ(best\ent), 1.0
	JourneyEmit sp_shot, sp_ship
	best\hp = best\hp - 1
	GameFloatWorld "-" + (10 + JourneyRndInt(0, 30)), EntityX(best\ent), EntityY(best\ent), EntityZ(best\ent), 255, 230, 120
	If best\hp <= 0 Then
		ba_kills = ba_kills + 1 : ba_player_kills = ba_player_kills + 1
		JourneyPsEmit ba_boom, 40, EntityX(best\ent), EntityY(best\ent), EntityZ(best\ent), 1.2, 0.3
		JourneyEmit sp_boom, best\ent
		BaSpawnPlace best
		Return True
	EndIf
	Return False
End Function

Function BattleResult$()
	Return " ships=" + ba_want + " jumps=" + ba_jumps + " left=" + ba_left + " shots=" + ba_shots + " hits=" + ba_hits + " kills=" + ba_kills + " player_kills=" + ba_player_kills + " ship_swaps=" + ba_lodswaps
End Function

Function BattleFree()
	Delete Each BaShip
End Function
