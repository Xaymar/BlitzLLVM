; RPG segment 5, the dungeon: a map of rooms and corridors on a grid of 64 x 64 cells, lit by torches on the walls (only the nearest
; eight have a light, as a game would do with its light budget), with guards that walk between rooms on paths found with A* and look
; out for the player: a view cone, a line pick from their eyes to the player, and how much light falls on the player (the torches
; shine in a cone away from their wall, each one checked with a line pick as well). The player sneaks from the first room to the
; last on a path of its own (A* as well), is caught there and thrown into a cell.

Const DG_W = 64, DG_H = 64, DG_N = 4096
Const DG_CELL# = 4.0, DG_WALL# = 4.0
Const DG_ROOMS = 16
Const DG_GUARDMAX = 2048, DG_ROUTE = 256
Const DG_LIGHTS = 8, DG_TORCHMAX = 512
Const DG_TORCHRANGE# = 14.0, DG_VIEW# = 28.0
; Scale and detail are multiplied by these, tuned on Areldir (7 Dec 2026, third run: CPU 6.8 ms, GPU 1.5 ms) toward 8 ms each.
; DG_GPU sizes the props (which also hide the player, so they cost picks too).
Const DG_CPU# = 9.0, DG_GPU# = 1.0
Const DG_AIR# = 3.0                    ; the dust in the air around the player: detail times this (GPU only, overdraw)
Const DG_DEBRIS# = 6.0                 ; the rubble: detail times this (GPU only, nothing picks it)
Const DG_CELLX# = -46.0                  ; the prison cell, outside the map

Global dg_haze.JourneyPs, dg_camera, dg_captor, dg_door, dg_flames.JourneyPs, dg_step, dg_clank
Global dg_props, dg_rubble, dg_floors, dg_torches, dg_guards, dg_lit, dg_searches, dg_expanded, dg_checks, dg_seen
Global dg_stamp, dg_heapn, dg_light#, dg_goal, dg_endx#, dg_endz#, dg_dirx#, dg_dirz#
Dim DgMap(DG_N - 1), DgG(DG_N - 1), DgFrom(DG_N - 1), DgOpen(DG_N - 1), DgDone(DG_N - 1)
Dim DgHeap(DG_N * 4), DgHeapF(DG_N * 4), DgPathTmp(DG_N), DgFloor(DG_N - 1)
Dim DgNext(3), DungeonModel(3)
Dim DgRoomX0(DG_ROOMS - 1), DgRoomZ0(DG_ROOMS - 1), DgRoomX1(DG_ROOMS - 1), DgRoomZ1(DG_ROOMS - 1)
Dim DgRoute(DG_GUARDMAX - 1, DG_ROUTE - 1)
Dim DgTorchX#(DG_TORCHMAX - 1), DgTorchZ#(DG_TORCHMAX - 1), DgTorchNX#(DG_TORCHMAX - 1), DgTorchNZ#(DG_TORCHMAX - 1)
Dim DgLight(DG_LIGHTS - 1), DgLightTorch(DG_LIGHTS - 1), DgNear(DG_LIGHTS - 1), DgNearD#(DG_LIGHTS - 1)

Type DungeonGuard
	Field ent, id, x#, z#, fx#, fz#
	Field length, at, speed#, wait, alert#, moving, goal
End Type

; ---------------------------------------------------------------------------------------------------------------------------------
; The map: one room in each of 4 x 4 slots of 16 x 16 cells, each joined to the next room to the right and below by a corridor that
; turns once.

Function DungeonCarve(x0, z0, x1, z1)
	If x1 < x0 Then t = x0 : x0 = x1 : x1 = t
	If z1 < z0 Then t = z0 : z0 = z1 : z1 = t
	For z = z0 To z1
		For x = x0 To x1
			DgMap(z * DG_W + x) = 1
		Next
	Next
End Function

Function DungeonRoomX(r)
	Return (DgRoomX0(r) + DgRoomX1(r)) / 2
End Function

Function DungeonRoomZ(r)
	Return (DgRoomZ0(r) + DgRoomZ1(r)) / 2
End Function

Function DungeonCorridor(a, b)
	ax = DungeonRoomX(a) : az = DungeonRoomZ(a) : bx = DungeonRoomX(b) : bz = DungeonRoomZ(b)
	DungeonCarve ax, az, bx, az
	DungeonCarve bx, az, bx, bz
End Function

Function DungeonMap()
	For i = 0 To DG_N - 1
		DgMap(i) = 0
	Next
	For sz = 0 To 3
		For sx = 0 To 3
			r = sz * 4 + sx
			w = JourneyRndInt(6, 11) : h = JourneyRndInt(6, 11)
			DgRoomX0(r) = sx * 16 + 1 + JourneyRndInt(0, 14 - w)
			DgRoomZ0(r) = sz * 16 + 1 + JourneyRndInt(0, 14 - h)
			DgRoomX1(r) = DgRoomX0(r) + w - 1 : DgRoomZ1(r) = DgRoomZ0(r) + h - 1
			DungeonCarve DgRoomX0(r), DgRoomZ0(r), DgRoomX1(r), DgRoomZ1(r)
		Next
	Next
	For sz = 0 To 3
		For sx = 0 To 3
			r = sz * 4 + sx
			If sx < 3 Then DungeonCorridor r, r + 1
			If sz < 3 Then DungeonCorridor r, r + 4
		Next
	Next
	dg_floors = 0
	For i = 0 To DG_N - 1
		If DgMap(i) Then DgFloor(dg_floors) = i : dg_floors = dg_floors + 1
	Next
	DgNext(0) = 1 : DgNext(1) = -1 : DgNext(2) = DG_W : DgNext(3) = -DG_W
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; A* on the grid: four neighbours, cost 10 a step, the Manhattan distance as the estimate, a binary heap as the open list (a cell can be
; in it more than once; the stale entries are skipped when they come out). DgPathTmp holds the path backwards, the goal first.

Function DungeonPush(node, f)
	i = dg_heapn
	dg_heapn = dg_heapn + 1
	While i > 0
		p = (i - 1) / 2
		If DgHeapF(p) <= f Then Exit
		DgHeap(i) = DgHeap(p) : DgHeapF(i) = DgHeapF(p)
		i = p
	Wend
	DgHeap(i) = node : DgHeapF(i) = f
End Function

Function DungeonPop()
	node = DgHeap(0)
	dg_heapn = dg_heapn - 1
	If dg_heapn > 0 Then
		f = DgHeapF(dg_heapn) : moved = DgHeap(dg_heapn)
		i = 0
		Repeat
			c = i * 2 + 1
			If c >= dg_heapn Then Exit
			If c + 1 < dg_heapn Then
				If DgHeapF(c + 1) < DgHeapF(c) Then c = c + 1
			EndIf
			If DgHeapF(c) >= f Then Exit
			DgHeap(i) = DgHeap(c) : DgHeapF(i) = DgHeapF(c)
			i = c
		Forever
		DgHeap(i) = moved : DgHeapF(i) = f
	EndIf
	Return node
End Function

Function DungeonEstimate(a, b)
	Return (Abs((a Mod DG_W) - (b Mod DG_W)) + Abs(a / DG_W - b / DG_W)) * 10
End Function

; The number of steps from start to goal (0 if there is no way or start is goal).
Function DungeonSearch(start, goal)
	dg_stamp = dg_stamp + 1
	dg_searches = dg_searches + 1
	dg_heapn = 0
	DgOpen(start) = dg_stamp : DgG(start) = 0 : DgFrom(start) = -1
	DungeonPush start, DungeonEstimate(start, goal)
	While dg_heapn > 0
		n = DungeonPop()
		If DgDone(n) <> dg_stamp Then
			DgDone(n) = dg_stamp
			dg_expanded = dg_expanded + 1
			If n = goal Then Exit
			g = DgG(n) + 10
			For d = 0 To 3
				m = n + DgNext(d)
				If DgMap(m) Then
					If DgDone(m) <> dg_stamp Then
						If DgOpen(m) <> dg_stamp Or g < DgG(m) Then
							DgOpen(m) = dg_stamp : DgG(m) = g : DgFrom(m) = n
							DungeonPush m, g + DungeonEstimate(m, goal)
						EndIf
					EndIf
				EndIf
			Next
		EndIf
	Wend
	If DgDone(goal) <> dg_stamp Then Return 0
	count = 0
	n = goal
	While n <> start
		DgPathTmp(count) = n
		count = count + 1
		n = DgFrom(n)
	Wend
	Return count
End Function

Function DungeonCellX#(n)
	Return ((n Mod DG_W) + 0.5) * DG_CELL
End Function

Function DungeonCellZ#(n)
	Return ((n / DG_W) + 0.5) * DG_CELL
End Function

Function DungeonCellAt(x#, z#)
	cx = Int(Floor(x / DG_CELL)) : cz = Int(Floor(z / DG_CELL))
	If cx < 0 Or cz < 0 Or cx >= DG_W Or cz >= DG_H Then Return -1
	Return cz * DG_W + cx
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; The meshes: per slot one mesh of walls (pickable, for the line picks) and one of floor and ceiling.

; A wall from a to b on the ground (its front is to the right of a to b, seen from above), DG_WALL high.
Function DungeonWall(surf, ax#, az#, bx#, bz#)
	nx# = (bz - az) / DG_CELL : nz# = -(bx - ax) / DG_CELL
	v = AddVertex(surf, ax, 0, az, 0, 1)
	AddVertex surf, ax, DG_WALL, az, 0, 0
	AddVertex surf, bx, DG_WALL, bz, 1, 0
	AddVertex surf, bx, 0, bz, 1, 1
	For k = 0 To 3
		VertexNormal surf, v + k, nx, 0, nz
	Next
	AddTriangle surf, v, v + 1, v + 2
	AddTriangle surf, v, v + 2, v + 3
End Function

Function DungeonFlat(surf, x0#, z0#, x1#, z1#, y#, up)
	v = AddVertex(surf, x0, y, z0, 0, 0)
	AddVertex surf, x0, y, z1, 0, 1
	AddVertex surf, x1, y, z1, 1, 1
	AddVertex surf, x1, y, z0, 1, 0
	ny# = 1
	If up = False Then ny = -1
	For k = 0 To 3
		VertexNormal surf, v + k, 0, ny, 0
	Next
	If up Then
		AddTriangle surf, v, v + 1, v + 2
		AddTriangle surf, v, v + 2, v + 3
	Else
		AddTriangle surf, v, v + 2, v + 1
		AddTriangle surf, v, v + 3, v + 2
	EndIf
End Function

Function DungeonTorch(x#, z#, nx#, nz#)
	If dg_torches >= DG_TORCHMAX Then Return
	DgTorchX(dg_torches) = x : DgTorchZ(dg_torches) = z : DgTorchNX(dg_torches) = nx : DgTorchNZ(dg_torches) = nz
	holder = JourneyBox(0, x, 2.2, z, 0.12, 0.5, 0.12, 70, 50, 30)
	JourneyFace holder, nx, nz, -25
	dg_torches = dg_torches + 1
End Function

Function DungeonMeshes(brick, stone)
	For sz = 0 To 3
		For sx = 0 To 3
			walls = CreateMesh() : ws = CreateSurface(walls)
			flats = CreateMesh() : fs = CreateSurface(flats)
			For cz = sz * 16 To sz * 16 + 15
				For cx = sx * 16 To sx * 16 + 15
					n = cz * DG_W + cx
					If DgMap(n) Then
						x0# = cx * DG_CELL : z0# = cz * DG_CELL : x1# = x0 + DG_CELL : z1# = z0 + DG_CELL
						DungeonFlat fs, x0, z0, x1, z1, 0, True
						DungeonFlat fs, x0, z0, x1, z1, DG_WALL, False
						If DgMap(n + 1) = 0 Then DungeonWall ws, x1, z1, x1, z0
						If DgMap(n - 1) = 0 Then DungeonWall ws, x0, z0, x0, z1
						If DgMap(n + DG_W) = 0 Then DungeonWall ws, x0, z1, x1, z1
						If DgMap(n - DG_W) = 0 Then DungeonWall ws, x1, z0, x0, z0
						; A torch on some of the walls, facing away from it.
						If ((cx * 7 + cz * 13) Mod 5) = 0 Then
							If DgMap(n + 1) = 0 Then
								DungeonTorch x1 - 0.15, z0 + 2, -1, 0
							ElseIf DgMap(n - 1) = 0 Then
								DungeonTorch x0 + 0.15, z0 + 2, 1, 0
							ElseIf DgMap(n + DG_W) = 0 Then
								DungeonTorch x0 + 2, z1 - 0.15, 0, -1
							ElseIf DgMap(n - DG_W) = 0 Then
								DungeonTorch x0 + 2, z0 + 0.15, 0, 1
							EndIf
						EndIf
					EndIf
				Next
			Next
			JourneyMaterialApply walls, TEX_BRICK, 128, 1, 1
			EntityPickMode walls, 2
			JourneyMaterialApply flats, TEX_ROCK, 128, 1, 1
		Next
	Next
End Function

; Barrels, crates and jars (models) along the walls of the rooms (not in front of a corridor), pickable as boxes so that they hide the
; player, and columns in the rooms.
Function DungeonProps(wood, metal)
	DungeonModel(0) = JourneyModel("barrel.glb", False)
	DungeonModel(1) = JourneyModel("smallbarrel.glb", False)
	DungeonModel(2) = JourneyModel("jar1.glb", False)
	DungeonModel(3) = JourneyModel("jar2.glb", False)
	column = JourneyModel("column.glb", False)
	ScaleEntity column, 0.8, 0.8, 0.8
	ScaleEntity DungeonModel(2), 0.5, 0.5, 0.5
	ScaleEntity DungeonModel(3), 0.45, 0.45, 0.45
	dg_props = 0
	n = Int(60 * JourneyDetail * DG_GPU) + 2
	For r = 0 To DG_ROOMS - 1
		For k = 1 To n
			side = JourneyRndInt(0, 3)
			If side < 2 Then
				cx = JourneyRndInt(DgRoomX0(r), DgRoomX1(r))
				If side = 0 Then cz = DgRoomZ0(r) : out = (cz - 1) * DG_W + cx Else cz = DgRoomZ1(r) : out = (cz + 1) * DG_W + cx
				x# = cx * DG_CELL + BenchRnd(0.5, DG_CELL - 0.5)
				z# = cz * DG_CELL + 0.45
				If side = 1 Then z = (cz + 1) * DG_CELL - 0.45
			Else
				cz = JourneyRndInt(DgRoomZ0(r), DgRoomZ1(r))
				If side = 2 Then cx = DgRoomX0(r) : out = cz * DG_W + cx - 1 Else cx = DgRoomX1(r) : out = cz * DG_W + cx + 1
				z# = cz * DG_CELL + BenchRnd(0.5, DG_CELL - 0.5)
				x# = cx * DG_CELL + 0.45
				If side = 3 Then x = (cx + 1) * DG_CELL - 0.45
			EndIf
			If DgMap(out) = 0 Then
				kind = JourneyRndInt(0, 4)
				If kind = 4 Then
					size# = BenchRnd(0.5, 0.8)
					e = JourneyBox(0, x, 0, z, size, size, size, 150, 110, 70) : EntityTexture e, wood
				Else
					e = CopyEntity(DungeonModel(kind)) : ShowEntity e
					PositionEntity e, x, 0, z
				EndIf
				TurnEntity e, 0, BenchRnd(0, 360), 0
				EntityPickMode e, 3
				dg_props = dg_props + 1
			EndIf
		Next
		; Four columns in rooms big enough for them.
		If DgRoomX1(r) - DgRoomX0(r) >= 7 And DgRoomZ1(r) - DgRoomZ0(r) >= 7 Then
			For c = 0 To 3
				cx = DgRoomX0(r) + 2 + (c And 1) * (DgRoomX1(r) - DgRoomX0(r) - 4)
				cz = DgRoomZ0(r) + 2 + (c / 2) * (DgRoomZ1(r) - DgRoomZ0(r) - 4)
				e = CopyEntity(column) : ShowEntity e
				PositionEntity e, cx * DG_CELL, 0, cz * DG_CELL
				EntityPickMode e, 3
				dg_props = dg_props + 1
			Next
		EndIf
	Next
End Function

; The prison cell, away from the map: stone walls on three sides, bars with a door on the fourth, a corridor with a torch outside.
Function DungeonCell(brick, stone, metal)
	x# = DG_CELLX
	f = JourneyBox(0, x, -0.1, 4, 20, 0.1, 12, 90, 90, 90) : JourneyMaterialApply f, TEX_ROCK, 128, 1, 1
	c = JourneyBox(0, x, DG_WALL, 4, 20, 0.1, 12, 90, 90, 90) : JourneyMaterialApply c, TEX_ROCK, 128, 1, 1
	w = JourneyBox(0, x, 0, -0.1, 6, DG_WALL, 0.2, 150, 140, 130) : JourneyMaterialApply w, TEX_BRICK, 128, 1, 1
	w = JourneyBox(0, x - 3, 0, 2, 0.2, DG_WALL, 4, 150, 140, 130) : JourneyMaterialApply w, TEX_BRICK, 128, 1, 1
	w = JourneyBox(0, x + 3, 0, 2, 0.2, DG_WALL, 4, 150, 140, 130) : JourneyMaterialApply w, TEX_BRICK, 128, 1, 1
	w = JourneyBox(0, x, 0, 9.1, 20, DG_WALL, 0.2, 150, 140, 130) : JourneyMaterialApply w, TEX_BRICK, 128, 1, 1
	For i = 0 To 6
		b = JourneyBox(0, x - 3 + i * 0.5, 0, 4, 0.08, DG_WALL, 0.08, 60, 60, 65) : EntityTexture b, metal
	Next
	JourneyBox 0, x, 3.6, 4, 6, 0.12, 0.12, 60, 60, 65
	w = JourneyBox(0, x - 6.5, 0, 4, 7, DG_WALL, 0.2, 150, 140, 130) : JourneyMaterialApply w, TEX_BRICK, 128, 1, 1
	w = JourneyBox(0, x + 6.5, 0, 4, 7, DG_WALL, 0.2, 150, 140, 130) : JourneyMaterialApply w, TEX_BRICK, 128, 1, 1
	dg_door = CreatePivot() : PositionEntity dg_door, x + 0.3, 0, 4
	For i = 0 To 4
		b = JourneyBox(dg_door, 0.2 + i * 0.5, 0, 0, 0.08, 3.6, 0.08, 60, 60, 65) : EntityTexture b, metal
	Next
	JourneyBox dg_door, 1.2, 1.6, 0, 2.4, 0.12, 0.12, 60, 60, 65
	DungeonTorch x - 1, 8.85, 0, -1
End Function

; ---------------------------------------------------------------------------------------------------------------------------------

; A new route for guard g: to the player when alert, else to a cell anywhere on the map (or, with again, to the same cell as before:
; the guards check their way every two seconds, as a game does when doors and other walkers can block it).
Function DungeonPlan(g.DungeonGuard, again)
	start = DungeonCellAt(g\x, g\z)
	If again Then
		goal = g\goal
	ElseIf g\alert > 0.6 Then
		goal = DungeonCellAt(EntityX(dg_camera), EntityZ(dg_camera))
		If goal < 0 Then goal = start
		If DgMap(goal) = 0 Then goal = start
	Else
		goal = DgFloor(JourneyRndInt(0, dg_floors - 1))
	EndIf
	g\goal = goal
	count = DungeonSearch(start, goal)
	If count > DG_ROUTE Then count = DG_ROUTE
	For k = 0 To count - 1
		DgRoute(g\id, k) = DgPathTmp(count - 1 - k)
	Next
	g\length = count : g\at = 0
	If count = 0 Then g\wait = 20
End Function

Function DungeonCreate()
	dg_camera = JourneyCamera(6, 5, 4, 60)
	JourneyFog dg_camera, 6, 5, 4, 12, 58
	AmbientLight 45, 40, 38
	JourneyListener dg_camera
	UiAttach dg_camera
	JourneyKeepFx JourneyReverb(0.6, 0.3)
	dg_step = JourneyLoadSound(JOURNEY_STEP$, False)
	dg_clank = JourneyLoadSound(JOURNEY_DRIP$, False)
	brick = JourneyTexture(TEX_BRICK, 128)
	stone = JourneyTexture(TEX_ROCK, 64)
	metal = JourneyTexture(TEX_METAL, 32)

	dg_torches = 0
	DungeonMap()
	DungeonMeshes brick, stone
	DungeonProps JourneyTexture(TEX_BARK, 64), metal
	; Rubble (scans) on the floors: stones, branches and mossy rocks, not pickable, so they hide no one.
	rock = JourneyScan("ph_stone.glb", 0.5) : twigs = JourneyScan("ph_branches.glb", 1.1) : moss = JourneyScan("ph_mossrocks2.glb", 1.2)
	dg_rubble = Int(300 * JourneyDetail * DG_DEBRIS) + 2
	For i = 1 To dg_rubble
		Select JourneyRndInt(0, 2)
			Case 0 : e = CopyEntity(rock)
			Case 1 : e = CopyEntity(twigs)
			Default : e = CopyEntity(moss)
		End Select
		c = DgFloor(JourneyRndInt(0, dg_floors - 1))
		PositionEntity e, (c Mod DG_W) * DG_CELL + BenchRnd(0.4, DG_CELL - 0.4), 0, (c / DG_W) * DG_CELL + BenchRnd(0.4, DG_CELL - 0.4)
		TurnEntity e, 0, BenchRnd(0, 360), 0
		size# = BenchRnd(0.6, 1.3)
		ScaleEntity e, size, size, size
		ShowEntity e
	Next
	DungeonCell brick, stone, metal
	For i = 0 To DG_LIGHTS - 1
		DgLight(i) = CreateLight(3)
		LightRange DgLight(i), DG_TORCHRANGE
		LightConeAngles DgLight(i), 40, 130
		DgLightTorch(i) = -1
	Next
	dg_haze = JourneyHazeCreate(Int(1000 * JourneyDetail * DG_AIR) + 20, 1.6, 110, 100, 90, 0.05)
	dg_flames = JourneyPsCreate(Int(2000 * JourneyScale * DG_CPU) + 300, JourneyTexture(TEX_PARTICLE, 16), 3, 24, 0.09, -0.002, -0.0008, 255, 140, 50)
	hum = CreatePivot() : PositionEntity hum, 32 * DG_CELL, 2, 32 * DG_CELL
	JourneyEmit JourneyLoadSound(JOURNEY_HUM$, True), hum
	JourneyLoading "Waking the guards...", 0.5

	; The player's way, from the first room to the one in the third row and column: a key at every turn (one on arrival, one turned to
	; the new way), the time between them by the distance.
	start = DungeonRoomZ(0) * DG_W + DungeonRoomX(0)
	dg_goal = DungeonRoomZ(10) * DG_W + DungeonRoomX(10)
	count = DungeonSearch(start, dg_goal)
	PathClear()
	px# = DungeonCellX(start) : pz# = DungeonCellZ(start)
	total# = count * DG_CELL
	walked# = 0
	dx = 0 : dz = 0
	prev = start
	For k = count - 1 To 0 Step -1
		n = DgPathTmp(k)
		ndx = (n Mod DG_W) - (prev Mod DG_W) : ndz = n / DG_W - prev / DG_W
		If ndx <> dx Or ndz <> dz Then
			x# = DungeonCellX(prev) : z# = DungeonCellZ(prev)
			walked = walked + Sqr((x - px) * (x - px) + (z - pz) * (z - pz))
			u# = 0.02 + 0.76 * walked / total
			If dx <> 0 Or dz <> 0 Then PathKey u, x, 1.7, z, -ATan2(dx, dz), 0
			PathKey u + 0.006, x, 1.7, z, -ATan2(ndx, ndz), 0
			px = x : pz = z
			dx = ndx : dz = ndz
		EndIf
		prev = n
	Next
	dg_endx = DungeonCellX(dg_goal) : dg_endz = DungeonCellZ(dg_goal)
	dg_dirx = dx : dg_dirz = dz
	PathKey 0.78, dg_endx, 1.7, dg_endz, -ATan2(dx, dz), 0
	PathKey 0.84, dg_endx, 1.7, dg_endz, -ATan2(dx, dz), -8
	dg_searches = 0 : dg_expanded = 0

	; The guards, anywhere away from the start, each on its way somewhere.
	walker = JourneyWalker()
	dg_guards = Int(160 * JourneyScale * DG_CPU) + 4
	If dg_guards > DG_GUARDMAX Then dg_guards = DG_GUARDMAX
	For i = 0 To dg_guards - 1
		g.DungeonGuard = New DungeonGuard
		g\id = i
		g\ent = CopyEntity(walker)
		ShowEntity g\ent
		JourneyTint g\ent, JourneyRndInt(90, 120), JourneyRndInt(90, 110), JourneyRndInt(110, 140)
		Repeat
			n = DgFloor(JourneyRndInt(0, dg_floors - 1))
			gx# = DungeonCellX(n) : gz# = DungeonCellZ(n)
		Until (gx - DungeonCellX(start)) * (gx - DungeonCellX(start)) + (gz - DungeonCellZ(start)) * (gz - DungeonCellZ(start)) > 900
		g\x = gx : g\z = gz : g\fz = 1
		g\speed = BenchRnd(0.05, 0.08)
		g\wait = JourneyRndInt(0, 60)
		PositionEntity g\ent, g\x, 0, g\z
		SetAnimTime g\ent, BenchRnd(0, JourneyWalkFrames)
	Next

	; The guard who catches the player, waiting out of sight.
	dg_captor = CopyEntity(walker)
	JourneyTint dg_captor, 150, 60, 50
	HideEntity dg_captor
	dg_lit = 0 : dg_checks = 0 : dg_seen = 0
	GameQuestAdd "The Dungeon", "Sneak past the guards"
	GameStealth = 0
End Function

; The eight torches nearest to the camera get the lights; lit counts how often a light went to another torch.
Function DungeonLights(frame)
	cx# = EntityX(dg_camera) : cz# = EntityZ(dg_camera)
	For i = 0 To DG_LIGHTS - 1
		DgNear(i) = -1 : DgNearD(i) = 1000000000.0
	Next
	For t = 0 To dg_torches - 1
		dx# = DgTorchX(t) - cx : dz# = DgTorchZ(t) - cz
		d# = dx * dx + dz * dz
		If d < DgNearD(DG_LIGHTS - 1) Then
			i = DG_LIGHTS - 1
			While i > 0
				If DgNearD(i - 1) <= d Then Exit
				DgNear(i) = DgNear(i - 1) : DgNearD(i) = DgNearD(i - 1)
				i = i - 1
			Wend
			DgNear(i) = t : DgNearD(i) = d
		EndIf
	Next
	For i = 0 To DG_LIGHTS - 1
		t = DgNear(i)
		If t <> DgLightTorch(i) Then
			DgLightTorch(i) = t
			dg_lit = dg_lit + 1
			If t >= 0 Then
				PositionEntity DgLight(i), DgTorchX(t) + DgTorchNX(t) * 0.3, 2.7, DgTorchZ(t) + DgTorchNZ(t) * 0.3
				JourneyFace DgLight(i), DgTorchNX(t), DgTorchNZ(t), 30
			EndIf
		EndIf
		If t >= 0 Then
			f# = BenchRnd(0.8, 1.0)
			LightColor DgLight(i), 255 * f, 150 * f, 70 * f
			If (frame Mod 2) = 0 Then JourneyPsEmit dg_flames, 1, DgTorchX(t) + DgTorchNX(t) * 0.25, 2.55, DgTorchZ(t) + DgTorchNZ(t) * 0.25, 0.006, 0.02
		EndIf
	Next
End Function

; How much torch light falls on the player: every torch in range whose cone holds the player and that the walls do not hide.
Function DungeonPlayerLight#(px#, py#, pz#)
	light# = 0
	For t = 0 To dg_torches - 1
		dx# = px - DgTorchX(t) : dz# = pz - DgTorchZ(t)
		d2# = dx * dx + dz * dz
		If d2 < DG_TORCHRANGE * DG_TORCHRANGE Then
			d# = Sqr(d2) + 0.001
			If (dx * DgTorchNX(t) + dz * DgTorchNZ(t)) / d > 0.3 Then
				dg_checks = dg_checks + 1
				sx# = DgTorchX(t) + DgTorchNX(t) * 0.3 : sz# = DgTorchZ(t) + DgTorchNZ(t) * 0.3
				If LinePick(sx, 2.6, sz, px - sx, py - 2.6, pz - sz) = 0 Then light = light + (1 - d / DG_TORCHRANGE)
			EndIf
		EndIf
	Next
	Return light
End Function

Function DungeonUpdate(frame, u#)
	EventStep u
	If u < 0.86 Then PathApply dg_camera, u
	If PathSpeed > 0.01 Then JourneyStep dg_step, dg_camera, True
	px# = EntityX(dg_camera) : py# = EntityY(dg_camera) : pz# = EntityZ(dg_camera)
	DungeonLights frame
	dg_light = DungeonPlayerLight(px, py, pz)

	; The guards: walk the route cell by cell, wait a while at its end, then plan the next one; look for the player on the way.
	most# = 0
	For g.DungeonGuard = Each DungeonGuard
		If g\wait > 0 Then
			g\wait = g\wait - 1
			If g\wait = 0 Then DungeonPlan g, False
		ElseIf g\at < g\length Then
			n = DgRoute(g\id, g\at)
			tx# = DungeonCellX(n) : tz# = DungeonCellZ(n)
			dx# = tx - g\x : dz# = tz - g\z
			d# = Sqr(dx * dx + dz * dz)
			If d <= g\speed Then
				g\x = tx : g\z = tz
				g\at = g\at + 1
				If g\at >= g\length Then g\wait = JourneyRndInt(30, 90)
			Else
				dx = dx / d : dz = dz / d
				If dx <> g\fx Or dz <> g\fz Then
					g\fx = dx : g\fz = dz
					JourneyFace g\ent, dx, dz, 0
				EndIf
				g\x = g\x + dx * g\speed : g\z = g\z + dz * g\speed
			EndIf
			PositionEntity g\ent, g\x, 0, g\z
		ElseIf g\length = 0 And g\wait = 0 Then
			DungeonPlan g, False
		EndIf
		moving = (g\wait = 0 And g\at < g\length)
		If moving <> g\moving Then
			g\moving = moving
			If moving Then Animate g\ent, 1, JourneyWalkSpeed(g\speed) Else Animate g\ent, 0
		EndIf

		; In view: near enough, inside the cone of its eyes, nothing in between, and in the light (or very close).
		sees = False
		dx# = px - g\x : dz# = pz - g\z
		d2# = dx * dx + dz * dz
		If d2 < DG_VIEW * DG_VIEW Then
			d# = Sqr(d2) + 0.001
			If (dx * g\fx + dz * g\fz) / d > 0.57 Then
				dg_checks = dg_checks + 1
				If LinePick(g\x, 1.6, g\z, dx, py - 1.6, dz) = 0 Then
					If dg_light > 0.2 Or d < 6 Then sees = True
				EndIf
			EndIf
		EndIf
		If sees Then
			was# = g\alert
			g\alert = g\alert + 0.02 * (0.5 + dg_light) * (1 - d / DG_VIEW)
			If g\alert > 1 Then g\alert = 1
			If was <= 0.6 And g\alert > 0.6 Then
				GameFloatWorld "?", g\x, 2.2, g\z, 255, 220, 80
				g\wait = 0 : DungeonPlan g, False
			EndIf
			dg_seen = dg_seen + 1
		Else
			g\alert = g\alert - 0.003
			If g\alert < 0 Then g\alert = 0
		EndIf
		; An alert guard looks again where the player is every half second.
		If g\alert > 0.6 And (frame Mod 30) = g\id Mod 30 Then
			DungeonPlan g, False
		ElseIf g\moving And (frame Mod 120) = (g\id * 7) Mod 120 Then
			DungeonPlan g, True
		EndIf
		If g\alert > most Then most = g\alert
	Next
	UpdateWorld
	GameStealth = most
	If EventTo >= 0.87 Then GameStealth = -1

	; Caught: the captor steps out in front of the player, all goes black, and the player wakes up in the cell.
	If Event(0.78) Then
		ShowEntity dg_captor
		Animate dg_captor, 1, JourneyWalkSpeed(0.06)
		GameNotify "A guard blocks the way!", 255, 120, 80
	EndIf
	If Between(0.78, 0.87) Then
		t# = Blend(0.78, 0.84)
		ahead# = 10 - t * 6.5
		PositionEntity dg_captor, dg_endx + dg_dirx * ahead, 0, dg_endz + dg_dirz * ahead
		JourneyFace dg_captor, -dg_dirx, -dg_dirz, 0
		If Event(0.84) Then Animate dg_captor, 0
		GameStealth = 0.6 + Blend(0.78, 0.82) * 0.4
	EndIf
	If Event(0.82) Then GameFloatWorld "!", dg_endx + dg_dirx * 3.5, 2.4, dg_endz + dg_dirz * 3.5, 255, 60, 40
	If Event(0.87) Then
		PositionEntity dg_camera, DG_CELLX - 1.2, 1.3, 1.2
		RotateEntity dg_camera, 5, -15, 0
		RotateEntity dg_door, 0, -100, 0
		PositionEntity dg_captor, DG_CELLX + 1.5, 0, 5
		JourneyFace dg_captor, 0, -1, 0
		EquipItem(SLOT_WEAPON) = 0
		PlayerHp = PlayerHp * 0.4
		GameNotify "You were caught. Your weapon was taken.", 255, 120, 80
		GameQuestUpdate "The Dungeon", "Escape the cell", False
	EndIf
	If Between(0.87, 1.01) Then
		RotateEntity dg_door, 0, -100 * (1 - Blend(0.89, 0.92)), 0
		If Event(0.92) Then JourneyEmit dg_clank, dg_door
		If Event(0.93) Then
			Animate dg_captor, 1, JourneyWalkSpeed(0.06)
			JourneyFace dg_captor, 1, 0, 0
		EndIf
		If EventTo > 0.93 Then PositionEntity dg_captor, DG_CELLX + 1.5 + Blend(0.93, 1.0) * 9, 0, 6
		RotateEntity dg_camera, 5, -15 + Blend(0.93, 1.0) * -25, 0
	EndIf
	JourneyPsUpdate dg_flames, dg_camera
	JourneyHazeStep dg_haze, dg_camera, 12, 0.2, 3.6

	GameMapBegin px, pz, EntityYaw(dg_camera), 60
	For g.DungeonGuard = Each DungeonGuard
		GameMapDot g\x, g\z, JourneyRGB(220, 60 + Int(160 * (1 - g\alert)), 60)
	Next
	For i = 0 To DG_LIGHTS - 1
		If DgLightTorch(i) >= 0 Then GameMapDot DgTorchX(DgLightTorch(i)), DgTorchZ(DgLightTorch(i)), $FFB040
	Next
	JourneyAudioUpdate dg_camera
	GameHud dg_camera, frame
	; The fade to black around the capture.
	fade# = Blend(0.84, 0.87) * (1 - Blend(0.87, 0.9))
	If fade > 0 Then UiRect 0, 0, UiW, UiH, 0, 0, 0, fade
End Function

Function DungeonResult$()
	Return " cells=" + dg_floors + " props=" + dg_props + " rubble=" + dg_rubble + " torches=" + dg_torches + " lit=" + dg_lit + " guards=" + dg_guards + " searches=" + dg_searches + " expanded=" + dg_expanded + " checks=" + dg_checks + " seen=" + dg_seen + " sounds=" + JourneySoundsPlayed + GameResult$()
End Function

Function DungeonFree()
	Delete Each DungeonGuard
	GameStealth = -1
End Function
