; The asteroid field of the space journey (local layer, 1 unit = 1 m): where the ship flies through the belt, rocks stream in and out
; around it in chunks of 600 m. A chunk is made when it comes within reach (a few per frame at most, from a seed of its own, so that it
; is the same rocks whenever it comes back) and freed when it falls behind. Near rocks are scanned boulders (tens of thousands of
; triangles), far ones a coarse rock; every rock tumbles. The player mines the rocks ahead with a laser (LinePick): ore for the cargo
; hold.

Const FI_CPU# = 3.0                  ; tumbling rocks: CPU per frame (times the scale)
Const FI_GPU# = 2.5                  ; rocks per chunk (times the detail)
Const FI_CHUNK# = 600.0
Const FI_REACH = 3                   ; chunks within this many of the ship's (across), 1 above and below
Const FI_BUDGET = 3                  ; chunks made per frame at most
Const FI_NEAR# = 700.0               ; rocks nearer than this show the scanned model

Global fi_on, fi_made, fi_freed, fi_rocks, fi_live, fi_swaps, fi_mined, fi_shots, fi_beam
Global fi_dust.JourneyPs
Dim FiModel(2, 1)

Type FieldChunk
	Field cx, cy, cz, root, seen
End Type

Type FieldRock
	Field chunk.FieldChunk
	Field kind, ent, lod               ; which FiModel, the copy of it that is drawn and its level of detail (-1: none yet)
	Field x#, y#, z#, radius#, spin#
	Field pitch#, yaw#, high0#, high1# ; how the copy starts out: its turn, and its height in full and in coarse detail
End Type

Function FieldCreate()
	FiModel(0, 0) = JourneyScan("ph_boulder.glb", 1)
	FiModel(1, 0) = JourneyScan("ph_stone.glb", 1)
	FiModel(2, 0) = FloraBuild(FLORA_ROCK, 0, 77, 0)
	For k = 0 To 2
		FiModel(k, 1) = FloraBuild(FLORA_ROCK, 1, 91 + k * 13, 0)
		; The scans stand on the ground; rocks in space turn around their middle.
		PositionMesh FiModel(k, 0), 0, -MeshHeight(FiModel(k, 0)) / 2, 0
		FitMesh FiModel(k, 1), -0.5, -0.5, -0.5, 1, 1, 1, True
	Next
	EntityColor FiModel(2, 0), 140, 130, 120
	fi_dust = JourneyPsCreate(Int(3000 * JourneyScale * FI_CPU) + 100, JourneyTexture(TEX_PARTICLE, 16), 1, 60, 1.2, 0.05, 0, 170, 160, 150)
	fi_beam = CreateMesh(JourneyScene)
	s = CreateSurface(fi_beam)
	AddVertex s, -0.3, 0, 0, 0, 0 : AddVertex s, 0.3, 0, 0, 1, 0 : AddVertex s, 0.3, 0, 1, 1, 1 : AddVertex s, -0.3, 0, 1, 0, 1
	AddTriangle s, 0, 1, 2 : AddTriangle s, 0, 2, 3
	EntityColor fi_beam, 120, 255, 180
	EntityBlend fi_beam, 3
	EntityFX fi_beam, 1 + 16
	HideEntity fi_beam
	fi_made = 0 : fi_freed = 0 : fi_rocks = 0 : fi_swaps = 0 : fi_mined = 0 : fi_shots = 0
End Function

; A chunk: its rocks from its own seed (the random numbers of the segment go on afterwards as if it had not been made).
Function FieldMake(cx, cy, cz)
	c.FieldChunk = New FieldChunk
	c\cx = cx : c\cy = cy : c\cz = cz
	c\root = CreatePivot(JourneyScene)
	saved = BenchState
	BenchSeedRnd (cx * 73856093) Xor (cy * 19349663) Xor (cz * 83492791) Xor 12345
	; As many rocks as the belt is dense where the ship is (none far outside it, all of them inside).
	br# = Sqr(SpSX * SpSX + SpSY * SpSY + SpSZ * SpSZ)
	dens# = 1 - (Abs(br - (SY_BELTIN + SY_BELTOUT) / 2) - (SY_BELTOUT - SY_BELTIN) / 2) / 1500
	If dens > 1 Then dens = 1
	If dens < 0 Then dens = 0
	n = Int(10 * JourneyDetail * FI_GPU * dens + 0.5)
	If dens > 0.05 Then n = n + 2
	For i = 1 To n
		r.FieldRock = New FieldRock
		r\chunk = c
		r\x = (cx + BenchRnd(0, 1)) * FI_CHUNK : r\y = (cy + BenchRnd(0, 1)) * FI_CHUNK : r\z = (cz + BenchRnd(0, 1)) * FI_CHUNK
		; Few big rocks, many small ones.
		r\radius = 6 + BenchRnd(0, 1) ^ 3 * 70
		k = JourneyRndInt(0, 2)
		r\kind = k
		r\high0 = r\radius * 2 * BenchRnd(0.6, 1)
		r\high1 = r\radius * 2 * BenchRnd(0.6, 1)
		r\yaw = BenchRnd(0, 360)
		r\pitch = BenchRnd(0, 360)
		r\spin = BenchRnd(-0.3, 0.3)
		r\lod = -1
		fi_rocks = fi_rocks + 1
	Next
	BenchState = saved
	fi_made = fi_made + 1
End Function

; Rock r is drawn at level lod (0 full, 1 coarse): a copy of that model takes the place of the one before, which is freed. Only the
; full one can be hit by the laser.
Function FieldLod(r.FieldRock, lod)
	pitch# = r\pitch : yaw# = r\yaw : roll# = 0
	If r\ent <> 0 Then
		pitch = EntityPitch(r\ent) : yaw = EntityYaw(r\ent) : roll = EntityRoll(r\ent)
		FreeEntity r\ent
	EndIf
	r\ent = CopyEntity(FiModel(r\kind, lod), r\chunk\root)
	r\lod = lod
	high# = r\high0
	If lod Then high = r\high1
	ScaleEntity r\ent, r\radius * 2, high, r\radius * 2
	PositionEntity r\ent, r\x, r\y, r\z
	RotateEntity r\ent, pitch, yaw, roll
	If lod = 0 Then EntityRadius r\ent, r\radius : EntityPickMode r\ent, 1
	ShowEntity r\ent
	fi_swaps = fi_swaps + 1
End Function

Function FieldDrop(c.FieldChunk)
	For r.FieldRock = Each FieldRock
		If r\chunk = c Then Delete r : fi_rocks = fi_rocks - 1
	Next
	FreeEntity c\root
	Delete c
	fi_freed = fi_freed + 1
End Function

; One frame: chunks in reach are made (at most FI_BUDGET), the ones out of reach (or all, when the field is off) freed; the rocks of
; the chunks tumble and swap their level of detail.
Function FieldUpdate(on)
	fi_on = on
	sx# = EntityX(sp_ship, True) : sy# = EntityY(sp_ship, True) : sz# = EntityZ(sp_ship, True)
	hx = Int(Floor(sx / FI_CHUNK)) : hy = Int(Floor(sy / FI_CHUNK)) : hz = Int(Floor(sz / FI_CHUNK))
	For c.FieldChunk = Each FieldChunk
		c\seen = False
		If on And Abs(c\cx - hx) <= FI_REACH And Abs(c\cy - hy) <= 1 And Abs(c\cz - hz) <= FI_REACH Then c\seen = True
	Next
	freed = 0
	For c.FieldChunk = Each FieldChunk
		If c\seen = False And freed < FI_BUDGET * 2 Then FieldDrop c : freed = freed + 1
	Next
	If on Then
		budget = FI_BUDGET
		; Nearest first: the rings of chunks around the ship's, from the inside out.
		For ring = 0 To FI_REACH
			For oz = -ring To ring
				For oy = -1 To 1
					For ox = -ring To ring
						If budget > 0 And (Abs(ox) = ring Or Abs(oz) = ring) Then
							found = False
							For c.FieldChunk = Each FieldChunk
								If c\cx = hx + ox And c\cy = hy + oy And c\cz = hz + oz Then found = True : Exit
							Next
							If found = False Then FieldMake hx + ox, hy + oy, hz + oz : budget = budget - 1
						EndIf
					Next
				Next
			Next
		Next
	EndIf
	fi_live = 0
	For r.FieldRock = Each FieldRock
		dx# = r\x - sx : dy# = r\y - sy : dz# = r\z - sz
		lod = (dx * dx + dy * dy + dz * dz) > FI_NEAR * FI_NEAR
		If lod <> r\lod Then FieldLod r, lod
		TurnEntity r\ent, r\spin * FI_CPU, r\spin * 0.5, 0
		fi_live = fi_live + 1
	Next
	JourneyPsUpdate fi_dust, sp_cam
End Function

; The mining laser: a pick along the ship's nose; a rock hit gives ore and breaks off dust. Returns True on a hit.
Function FieldMine()
	fi_shots = fi_shots + 1
	TFormPoint 0, 0, 8, sp_ship, 0
	x# = TFormedX() : y# = TFormedY() : z# = TFormedZ()
	; The laser turns to the nearest rock ahead (within 60 degrees of the nose) and picks along that line.
	TFormVector 0, 0, 1, sp_ship, 0
	fx# = TFormedX() : fy# = TFormedY() : fz# = TFormedZ()
	best.FieldRock = Null : bestd# = FI_NEAR * FI_NEAR
	For r.FieldRock = Each FieldRock
		If r\lod = 0 Then
			dx# = r\x - x : dy# = r\y - y : dz# = r\z - z
			d# = dx * dx + dy * dy + dz * dz
			If d < bestd And dx * fx + dy * fy + dz * fz > 0.5 * Sqr(d) Then best = r : bestd = d
		EndIf
	Next
	If best = Null Then Return False
	dx = best\x - x : dy = best\y - y : dz = best\z - z
	d = Sqr(bestd) : reach# = (d + best\radius * 2) / d
	hit = LinePick(x, y, z, dx * reach, dy * reach, dz * reach)
	If hit = 0 Then Return False
	fi_mined = fi_mined + 1
	JourneyPsEmit fi_dust, 30, PickedX(), PickedY(), PickedZ(), 0.6, 0.2
	; The beam from the nose to the rock.
	ShowEntity fi_beam
	PositionEntity fi_beam, x, y, z
	PointEntity fi_beam, hit
	ScaleEntity fi_beam, 1, 1, Sqr((PickedX() - x) ^ 2 + (PickedY() - y) ^ 2 + (PickedZ() - z) ^ 2)
	If (fi_mined Mod 3) = 0 Then
		item = ITEM_ORE
		If (fi_mined Mod 9) = 0 Then item = ITEM_PLATINUM
		GameGive item, 1
		GameFloatWorld "+1 " + ItemName(item), PickedX(), PickedY(), PickedZ(), 200, 255, 200
		GameXp 15
	EndIf
	Return True
End Function

Function FieldResult$()
	Return " field_made=" + fi_made + " field_freed=" + fi_freed + " rocks=" + fi_rocks + " rock_swaps=" + fi_swaps + " shots=" + fi_shots + " mined=" + fi_mined
End Function

Function FieldFree()
	Delete Each FieldRock
	Delete Each FieldChunk
End Function
