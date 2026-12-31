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
Const DG_FLOORQ# = 16.0                ; quads along a cell of the floor and the ceiling: detail times this (GPU only)
Const DG_BANK# = 0.9, DG_BANKH# = 0.16  ; the grime piled up against the walls: how far out and how high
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
; Real bricks: every wall of the map also gets a panel of single bricks in front of its flat face, in three levels of detail
; crossfaded by distance (EntityCrossFade), as the boards of the hut: carved bricks up close (chipped faces, rounded edges, about
; 400 triangles each), plain boxes farther away, and nothing far away, where the flat wall with its normal map is enough. Only the
; copies that are drawn are there (DgPanelShow). The flat
; walls stay the ones the line picks hit.

Type DungeonPanel
	Field ax#, az#, bx#, bz#, y#, turn#
	Field mesh[1], lod[2], shown       ; the meshes; their copies and a pivot to fade out with (0: none); which are there: 1, 2, 4
End Type

Const DG_PANELKINDS = 4                      ; panel variants (other bricks, other chips)
; Bricks of 0.4 x 0.2. The brick texture (4 x 8 bricks a tile) is scaled to 2.5 tiles per wall (DG_BRICKTILE), so that the flat
; wall far away shows bricks of the same size in the same places.
Const DG_BRICKW# = 0.4, DG_BRICKH# = 0.2, DG_MORTAR# = 0.016, DG_BRICKTILE# = 0.4
Dim DgPanelMesh(DG_PANELKINDS - 1, 1)
Global dg_panels, dg_fades, dg_near, dg_ground

; A quad of four vertices of surf, turned so that it faces along n (the winding of Blitz3D: clockwise seen from the front).
Function DgQuad(surf, v0, v1, v2, v3, nx#, ny#, nz#)
	ax# = VertexX(surf, v1) - VertexX(surf, v0) : ay# = VertexY(surf, v1) - VertexY(surf, v0) : az# = VertexZ(surf, v1) - VertexZ(surf, v0)
	bx# = VertexX(surf, v2) - VertexX(surf, v0) : by# = VertexY(surf, v2) - VertexY(surf, v0) : bz# = VertexZ(surf, v2) - VertexZ(surf, v0)
	cx# = ay * bz - az * by : cy# = az * bx - ax * bz : cz# = ax * by - ay * bx
	If cx * nx + cy * ny + cz * nz >= 0 Then
		AddTriangle surf, v0, v1, v2 : AddTriangle surf, v0, v2, v3
	Else
		AddTriangle surf, v0, v2, v1 : AddTriangle surf, v0, v3, v2
	EndIf
End Function

; One brick from x0, y0 to x1, y1 on the plane z = 0, its face dz in front (+z). Carved: the face a grid of gx x gy squares, chipped
; and rounded towards its edges, and sides of as many squares along them.
Function DgBrick(surf, x0#, y0#, x1#, y1#, dz#, carved, r, g, b)
	If carved Then gx = 14 : gy = 7 Else gx = 1 : gy = 1
	; The face.
	f = CountVertices(surf)
	cx# = BenchRnd(0, 1) : cy# = BenchRnd(0, 1)
	For j = 0 To gy
		For i = 0 To gx
			x# = x0 + (x1 - x0) * i / gx : y# = y0 + (y1 - y0) * j / gy
			z# = dz
			If carved Then
				; Rounded edges, a few dents, and one chip near a corner.
				ex# = Float(i) / gx : ey# = Float(j) / gy
				edge# = ex : If 1 - ex < edge Then edge = 1 - ex
				If ey * 0.5 < edge Then edge = ey * 0.5
				If (1 - ey) * 0.5 < edge Then edge = (1 - ey) * 0.5
				If edge < 0.12 Then z = z - (0.12 - edge) * 0.05
				z = z - BenchRnd(0, 0.0025)
				ch# = (ex - cx) * (ex - cx) * 4 + (ey - cy) * (ey - cy)
				If ch < 0.04 Then z = z - (0.04 - ch) * 0.25
				If z < 0.002 Then z = 0.002
			EndIf
			v = AddVertex(surf, x, y, z, x * 0.8, y * 0.8)
			VertexColor surf, v, r, g, b
		Next
	Next
	For j = 0 To gy - 1
		For i = 0 To gx - 1
			v = f + j * (gx + 1) + i
			DgQuad surf, v, v + 1, v + gx + 2, v + gx + 1, 0, 0, 1
		Next
	Next
	; The four sides, from the edge of the face back to the wall.
	For side = 0 To 3
		Select side
			Case 0 : n = gx : nx# = 0 : ny# = -1
			Case 1 : n = gx : nx# = 0 : ny# = 1
			Case 2 : n = gy : nx# = -1 : ny# = 0
			Default : n = gy : nx# = 1 : ny# = 0
		End Select
		s = CountVertices(surf)
		For k = 0 To n
			Select side
				Case 0 : fv = f + k
				Case 1 : fv = f + gy * (gx + 1) + k
				Case 2 : fv = f + k * (gx + 1)
				Default : fv = f + k * (gx + 1) + gx
			End Select
			v = AddVertex(surf, VertexX(surf, fv), VertexY(surf, fv), VertexZ(surf, fv), VertexU(surf, fv), VertexV(surf, fv) + 0.05)
			VertexColor surf, v, r * 0.8, g * 0.8, b * 0.8
			v = AddVertex(surf, VertexX(surf, fv), VertexY(surf, fv), 0, VertexU(surf, fv), VertexV(surf, fv))
			VertexColor surf, v, r * 0.6, g * 0.6, b * 0.6
		Next
		For k = 0 To n - 1
			v = s + k * 2
			DgQuad surf, v, v + 2, v + 3, v + 1, nx, ny, 0
		Next
	Next
End Function

; A panel of DG_CELL x DG_WALL: rows of bricks in a running bond, centred on x = 0, the wall at z = 0, the bricks towards +z.
Function DgPanelTemplate(carved)
	m = CreateMesh(JourneyScene)
	surf = CreateSurface(m)
	half# = DG_CELL / 2
	rows = Int(DG_WALL / DG_BRICKH)
	For row = 0 To rows - 1
		y0# = row * DG_BRICKH + DG_MORTAR / 2 : y1# = (row + 1) * DG_BRICKH - DG_MORTAR / 2
		; The texture shifts every second row counted from the top: here from the bottom, of 20 rows.
		off# = ((row + 1) Mod 2) * DG_BRICKW / 2
		For k = 0 To Int(DG_CELL / DG_BRICKW) + 1
			xa# = -half - off + k * DG_BRICKW + DG_MORTAR / 2 : xb# = xa + DG_BRICKW - DG_MORTAR
			If xa < -half + DG_MORTAR / 2 Then xa = -half + DG_MORTAR / 2
			If xb > half - DG_MORTAR / 2 Then xb = half - DG_MORTAR / 2
			If xb - xa > 0.05 Then
				If CountVertices(surf) > 60000 Then surf = CreateSurface(m)
				tone = JourneyRndInt(-30, 30)
				DgBrick surf, xa, y0, xb, y1, 0.03 + BenchRnd(-0.008, 0.008), carved, 160 + tone, 70 + tone / 2, 50 + tone / 3
			EndIf
		Next
	Next
	UpdateNormals m
	; The shading of the stone grain only: the colour comes from the vertices (each brick its own), and the relief is the geometry
	; (a normal map would take the vertex colours as its light direction).
	JourneyMaterial TEX_ROCK, 128
	EntityTexture m, JourneyMatTex(TEX_ROCK, 2), 0, 0
	EntityFX m, 2
	HideEntity m
	Return m
End Function

Function DgPanelTemplates()
	For p = 0 To DG_PANELKINDS - 1
		DgPanelMesh(p, 0) = DgPanelTemplate(True)
		DgPanelMesh(p, 1) = DgPanelTemplate(False)
	Next
	dg_panels = 0 : dg_fades = 0 : dg_near = 0 : dg_ground = 0
End Function

; The panel of the wall from a to b (front nx, nz).
Function DgPanel(ax#, az#, bx#, bz#, nx#, nz#)
	variant = JourneyRndInt(0, DG_PANELKINDS - 1)
	DgPanelAt DgPanelMesh(variant, 0), DgPanelMesh(variant, 1), ax, az, bx, bz, nx, nz, 0
End Function

; A panel of copies of the meshes m0 (carved) and m1 (plain) on the wall from a to b (front nx, nz), its foot at y. The sewer uses
; it with its own bricks.
Function DgPanelAt(m0, m1, ax#, az#, bx#, bz#, nx#, nz#, y#)
	pn.DungeonPanel = New DungeonPanel
	pn\ax = ax : pn\az = az : pn\bx = bx : pn\bz = bz
	pn\y = y : pn\turn = ATan2(-nx, nz)
	pn\mesh[0] = m0 : pn\mesh[1] = m1
	dg_panels = dg_panels + 1
End Function

; Panel pn is drawn with the parts in shown (1 the carved bricks, 2 the plain ones, 4 the empty pivot that these fade out with): makes
; the ones that are missing, frees the others.
Function DgPanelShow(pn.DungeonPanel, shown)
	If pn\shown = shown Then Return
	For l = 0 To 2
		If shown And (1 Shl l) Then
			If pn\lod[l] = 0 Then
				If l = 2 Then e = CreatePivot(JourneyScene) Else e = CopyEntity(pn\mesh[l], JourneyScene)
				PositionEntity e, (pn\ax + pn\bx) / 2, pn\y, (pn\az + pn\bz) / 2
				RotateEntity e, 0, pn\turn, 0
				ShowEntity e
				pn\lod[l] = e
			ElseIf l < 2 Then
				; What was fading out or in is solid again (freeing the other one ended the crossfade).
				EntityAlpha pn\lod[l], 1
			EndIf
		ElseIf pn\lod[l] <> 0 Then
			FreeEntity pn\lod[l]
			pn\lod[l] = 0
		EndIf
	Next
	pn\shown = shown
End Function

; The level of detail of every panel by the distance from the camera to its wall: up close carved and plain bricks crossfaded, then
; plain bricks fading out, far away none.
Function DgPanelLods(px#, pz#)
	For pn.DungeonPanel = Each DungeonPanel
		dx# = pn\bx - pn\ax : dz# = pn\bz - pn\az
		t# = ((px - pn\ax) * dx + (pz - pn\az) * dz) / (dx * dx + dz * dz)
		If t < 0 Then t = 0
		If t > 1 Then t = 1
		ex# = pn\ax + dx * t - px : ez# = pn\az + dz * t - pz
		d# = Sqr(ex * ex + ez * ez)
		If d <= 4.2 Then
			DgPanelShow pn, 1
			dg_near = dg_near + 1
		ElseIf d < 4.7 Then
			DgPanelShow pn, 1 + 2
			EntityCrossFade pn\lod[0], pn\lod[1], (d - 4.2) / 0.5
			dg_fades = dg_fades + 1
		ElseIf d <= 16.5 Then
			DgPanelShow pn, 2
		ElseIf d < 17.7 Then
			DgPanelShow pn, 2 + 4
			EntityCrossFade pn\lod[1], pn\lod[2], (d - 16.5) / 1.2
			dg_fades = dg_fades + 1
		Else
			DgPanelShow pn, 0
		EndIf
	Next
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
	DgPanel ax, az, bx, bz, nx, nz
End Function

; The floor and the ceiling are grids of quads per cell, their heights from world positions, so that neighbouring cells meet. The floor
; is lumpy and rises into a bank of dirt and grime against the walls; the ceiling is rough rock that sags between the walls.

; Whether the cell is rock (no floor), also outside the map.
Function DgSolid(cx, cz)
	If cx < 0 Or cz < 0 Or cx >= DG_W Or cz >= DG_H Then Return True
	Return DgMap(cz * DG_W + cx) = 0
End Function

; The distance from x, z (in cell cx, cz) to the nearest rock among the eight cells around it.
Function DgWallDist#(x#, z#, cx, cz)
	best# = 99
	For dz = -1 To 1
		For dx = -1 To 1
			If dx <> 0 Or dz <> 0 Then
				If DgSolid(cx + dx, cz + dz) Then
					bx# = (cx + dx) * DG_CELL : bz# = (cz + dz) * DG_CELL
					ex# = 0 : ez# = 0
					If x < bx Then ex = bx - x
					If x > bx + DG_CELL Then ex = x - bx - DG_CELL
					If z < bz Then ez = bz - z
					If z > bz + DG_CELL Then ez = z - bz - DG_CELL
					d# = Sqr(ex * ex + ez * ez)
					If d < best Then best = d
				EndIf
			EndIf
		Next
	Next
	Return best
End Function

; How much grime lies at x, z: 1 against a wall, 0 from DG_BANK out.
Function DgBank#(x#, z#, cx, cz)
	d# = DgWallDist(x, z, cx, cz)
	If d >= DG_BANK Then Return 0
	t# = 1 - d / DG_BANK
	Return t * t
End Function

Function DgGroundY#(x#, z#, cx, cz, ceiling)
	If ceiling Then
		w# = DgWallDist(x, z, cx, cz) / 1.5
		If w > 1 Then w = 1
		Return DG_WALL - w * w * (0.08 + 0.4 * JourneyFractal(x * 0.45 + 31, z * 0.45 + 17, 4))
	EndIf
	Return DgBank(x, z, cx, cz) * DG_BANKH * (0.5 + JourneyNoise(x * 1.7, z * 1.7)) + 0.04 * JourneyFractal(x * 1.3 + 11, z * 1.3 + 7, 3)
End Function

; One cell of the floor (and, with gs, its grime) or of the ceiling, quads x quads.
Function DungeonGround(fs, gs, cx, cz, quads, ceiling)
	x0# = cx * DG_CELL : z0# = cz * DG_CELL : st# = DG_CELL / quads : e# = st * 0.5
	v = CountVertices(fs)
	If gs Then g = CountVertices(gs)
	For i = 0 To quads
		For j = 0 To quads
			x# = x0 + i * st : z# = z0 + j * st
			y# = DgGroundY(x, z, cx, cz, ceiling)
			hx# = (DgGroundY(x + e, z, cx, cz, ceiling) - DgGroundY(x - e, z, cx, cz, ceiling)) / (2 * e)
			hz# = (DgGroundY(x, z + e, cx, cz, ceiling) - DgGroundY(x, z - e, cx, cz, ceiling)) / (2 * e)
			l# = Sqr(hx * hx + 1 + hz * hz)
			k = AddVertex(fs, x, y, z, Float(i) / quads, Float(j) / quads)
			If ceiling Then VertexNormal fs, k, hx / l, -1 / l, hz / l Else VertexNormal fs, k, -hx / l, 1 / l, -hz / l
			If gs Then
				al# = DgBank(x, z, cx, cz)
				k = AddVertex(gs, x, y + 0.01, z, Float(i) / quads, Float(j) / quads)
				VertexNormal gs, k, -hx / l, 1 / l, -hz / l
				VertexColor gs, k, 34 + al * 10, 30 + al * 12, 20, al * 0.9
			EndIf
		Next
	Next
	For i = 0 To quads - 1
		For j = 0 To quads - 1
			a = v + i * (quads + 1) + j : b = a + 1 : c = b + quads + 1 : d = a + quads + 1
			If ceiling Then
				AddTriangle fs, a, c, b : AddTriangle fs, a, d, c
			Else
				AddTriangle fs, a, b, c : AddTriangle fs, a, c, d
			EndIf
			dg_ground = dg_ground + 2
			If gs Then
				a = g + i * (quads + 1) + j : b = a + 1 : c = b + quads + 1 : d = a + quads + 1
				If VertexAlpha(gs, a) + VertexAlpha(gs, b) + VertexAlpha(gs, c) + VertexAlpha(gs, d) > 0 Then
					AddTriangle gs, a, b, c : AddTriangle gs, a, c, d
					dg_ground = dg_ground + 2
				EndIf
			EndIf
		Next
	Next
End Function

Function DungeonTorch(x#, z#, nx#, nz#)
	If dg_torches >= DG_TORCHMAX Then Return
	DgTorchX(dg_torches) = x : DgTorchZ(dg_torches) = z : DgTorchNX(dg_torches) = nx : DgTorchNZ(dg_torches) = nz
	holder = JourneyBox(0, x, 2.2, z, 0.12, 0.5, 0.12, 70, 50, 30)
	JourneyFace holder, nx, nz, -25
	dg_torches = dg_torches + 1
End Function

Function DungeonMeshes(brick, stone)
	quads = Int(JourneyDetail * DG_FLOORQ * DG_GPU)
	If quads < 2 Then quads = 2
	If quads > 64 Then quads = 64
	For sz = 0 To 3
		For sx = 0 To 3
			walls = CreateMesh(JourneyScene) : ws = CreateSurface(walls)
			flats = CreateMesh(JourneyScene) : fs = CreateSurface(flats)
			grime = CreateMesh(JourneyScene) : gs = CreateSurface(grime)
			For cz = sz * 16 To sz * 16 + 15
				For cx = sx * 16 To sx * 16 + 15
					n = cz * DG_W + cx
					If DgMap(n) Then
						; Room for the cell (floor and ceiling, its grime, four walls), or new surfaces (JourneySurfaceMax).
						fs = JourneySurfaceRoom(flats, fs, 2 * (quads + 1) * (quads + 1), 4 * quads * quads)
						gs = JourneySurfaceRoom(grime, gs, (quads + 1) * (quads + 1), 2 * quads * quads)
						ws = JourneySurfaceRoom(walls, ws, 16, 8)
						x0# = cx * DG_CELL : z0# = cz * DG_CELL : x1# = x0 + DG_CELL : z1# = z0 + DG_CELL
						DungeonGround fs, gs, cx, cz, quads, False
						DungeonGround fs, 0, cx, cz, quads, True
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
			JourneyMaterialApply walls, TEX_BRICK, 128, DG_BRICKTILE, DG_BRICKTILE
			EntityPickMode walls, 2
			JourneyMaterialApply flats, TEX_ROCK, 128, 1, 1
			; The grime: vertex colours and alpha over the AO of the rock (no normal map, it would take the colours as light).
			EntityTexture grime, JourneyMatTex(TEX_ROCK, 2)
			EntityFX grime, 2 + 32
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
					e = CopyEntity(DungeonModel(kind), JourneyScene) : ShowEntity e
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
				e = CopyEntity(column, JourneyScene) : ShowEntity e
				PositionEntity e, cx * DG_CELL, 0, cz * DG_CELL
				EntityPickMode e, 3
				dg_props = dg_props + 1
			Next
		EndIf
	Next
End Function

; The prison cell, away from the map: brick walls on three sides, bars with a door on the fourth, a corridor with a torch outside.
; Its walls are built like those of the map (DungeonWall, so with brick panels) and share their texture scale: the textures are
; shared, so a different ScaleTexture here would change every wall of the dungeon.
Function DungeonCell(brick, stone, metal)
	x# = DG_CELLX
	f = JourneyBox(0, x, -0.1, 4, 24, 0.1, 12, 90, 90, 90) : JourneyMaterialApply f, TEX_ROCK, 128, 1, 1
	c = JourneyBox(0, x, DG_WALL, 4, 24, 0.1, 12, 90, 90, 90) : JourneyMaterialApply c, TEX_ROCK, 128, 1, 1
	walls = CreateMesh(JourneyScene) : ws = CreateSurface(walls)
	For k = 0 To 1
		DungeonWall ws, x + 4 - k * 4, 0, x - k * 4, 0                 ; the back of the cell
		DungeonWall ws, x - 4 - k * 4, 4, x - 8 - k * 4, 4             ; the corridor beside the bars
		DungeonWall ws, x + 12 - k * 4, 4, x + 8 - k * 4, 4
	Next
	DungeonWall ws, x - 4, 0, x - 4, 4                                  ; the sides of the cell
	DungeonWall ws, x + 4, 4, x + 4, 0
	For k = 0 To 5
		DungeonWall ws, x - 12 + k * 4, 9, x - 8 + k * 4, 9             ; the far side of the corridor
	Next
	JourneyMaterialApply walls, TEX_BRICK, 128, DG_BRICKTILE, DG_BRICKTILE
	For i = 0 To 8
		b = JourneyBox(0, x - 4 + i * 0.5, 0, 4, 0.08, DG_WALL, 0.08, 60, 60, 65) : EntityTexture b, metal
	Next
	For i = 0 To 2
		b = JourneyBox(0, x + 3 + i * 0.5, 0, 4, 0.08, DG_WALL, 0.08, 60, 60, 65) : EntityTexture b, metal
	Next
	JourneyBox 0, x, 3.6, 4, 8, 0.12, 0.12, 60, 60, 65
	dg_door = CreatePivot(JourneyScene) : PositionEntity dg_door, x + 0.3, 0, 4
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
	DgPanelTemplates()
	DungeonMeshes brick, stone
	DungeonProps JourneyTexture(TEX_BARK, 64), metal
	; Rubble (scans) on the floors: stones, branches and mossy rocks, not pickable, so they hide no one.
	rock = JourneyScan("ph_stone.glb", 0.5) : twigs = JourneyScan("ph_branches.glb", 1.1) : moss = JourneyScan("ph_mossrocks2.glb", 1.2)
	dg_rubble = Int(300 * JourneyDetail * DG_DEBRIS) + 2
	For i = 1 To dg_rubble
		Select JourneyRndInt(0, 2)
			Case 0 : e = CopyEntity(rock, JourneyScene)
			Case 1 : e = CopyEntity(twigs, JourneyScene)
			Default : e = CopyEntity(moss, JourneyScene)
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
		DgLight(i) = CreateLight(3, JourneyScene)
		LightRange DgLight(i), DG_TORCHRANGE
		LightConeAngles DgLight(i), 40, 130
		DgLightTorch(i) = -1
	Next
	dg_haze = JourneyHazeCreate(Int(1000 * JourneyDetail * DG_AIR) + 20, 1.6, 110, 100, 90, 0.05)
	dg_flames = JourneyPsCreate(Int(2000 * JourneyScale * DG_CPU) + 300, JourneyTexture(TEX_PARTICLE, 16), 3, 24, 0.09, -0.002, -0.0008, 255, 140, 50)
	hum = CreatePivot(JourneyScene) : PositionEntity hum, 32 * DG_CELL, 2, 32 * DG_CELL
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
		g\ent = CopyEntity(walker, JourneyScene)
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
	dg_captor = CopyEntity(walker, JourneyScene)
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
	DgPanelLods px, pz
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
	Return " cells=" + dg_floors + " panels=" + dg_panels + " ground=" + dg_ground + " fades=" + dg_fades + " near=" + dg_near + " props=" + dg_props + " rubble=" + dg_rubble + " torches=" + dg_torches + " lit=" + dg_lit + " guards=" + dg_guards + " searches=" + dg_searches + " expanded=" + dg_expanded + " checks=" + dg_checks + " seen=" + dg_seen + " sounds=" + JourneySoundsPlayed + GameResult$()
End Function

Function DungeonFree()
	Delete Each DungeonGuard
	Delete Each DungeonPanel
	GameStealth = -1
End Function
