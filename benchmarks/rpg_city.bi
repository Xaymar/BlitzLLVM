; RPG segment 3, the city: a crowded medieval town. Houses between maze-like streets, a market square full of stalls, and hundreds
; of walkers with skinned meshes: guards on patrol, buyers who walk from stall to stall and stop to buy, people walking the streets, and
; merchants behind their stalls. The player comes in through the gate, crosses the market, buys a helmet at a stall (a trade window in
; the UI) and walks into an alley to a sewer grate. A reverb on everything and an echo in the alley (BlitzLLVM; the original plays dry).

; The town is a grid of 31 x 31 cells of 10 units. A maze (depth-first, with some extra openings so that streets form loops) decides
; which cells are streets; the rest are buildings, one cell or merged into blocks of 2 cells or 2 x 2. A market square in the middle,
; a ring road around it, an avenue from the west gate through the market to the east, and a dead-end alley with the sewer grate.
; Props, carts and street stalls stand against the house walls, beside the streets, never in them.
Const CI_N = 31, CI_MID = 15
Const CI_CELL# = 10.0
Const CI_HALF# = 155.0
Const CI_MARKET = 3                ; the market: cells up to 3 from the middle; the ring road at 4
Const CI_ALLEYX = 25, CI_ALLEYZ0 = 16, CI_ALLEYZ1 = 20
Const CI_EDGEMAX = 4095
Global ci_haze.JourneyPs, ci_camera, ci_step, ci_crowd, ci_echo, ci_grate
Global ci_greens, ci_tavern, ci_entities, ci_walkers, ci_guards, ci_bought, ci_turns, ci_stalls, ci_houses, ci_props, ci_streets
Dim CityGreen(4)
Dim CityStallX#(63), CityStallZ#(63)
Dim CityBooth(2), CityProp(5)
Dim CiCell(CI_N - 1, CI_N - 1)     ; 0 street, 1 building, 2 building that has its house already
Dim CiBig(CI_N - 1, CI_N - 1)      ; a cart or stall stands in this street cell already
Dim CiStack(CI_N * CI_N)
Dim CiStreetI(CI_N * CI_N), CiStreetJ(CI_N * CI_N)
Dim CiEdgeI(CI_EDGEMAX), CiEdgeJ(CI_EDGEMAX), CiEdgeD(CI_EDGEMAX)
Dim CiDirX(3), CiDirZ(3)

; Scale and detail are multiplied by these, tuned on Areldir (7 Dec 2026, third run: CPU 7.3 ms, GPU 2.2 ms) toward 8 ms each.
Const CI_CPU# = 2.0, CI_GPU# = 4.0
Const CI_AIR# = 3.0                    ; the dust in the air around the player: detail times this (GPU only, overdraw)

Const CI_GUARD = 0, CI_BUYER = 1, CI_WANDER = 2, CI_MERCHANT = 3

Type CityPerson
	Field ent, role
	Field x#, z#, tx#, tz#, speed#
	Field wait, stall, waypoint, moving
	Field ci, cj, pci, pcj, lane#
End Type

; The middle of cell i (on either axis).
Function CiPos#(i)
	Return -CI_HALF + (i + 0.5) * CI_CELL
End Function

Function CiStreet(i, j)
	If i < 0 Or j < 0 Or i >= CI_N Or j >= CI_N Then Return False
	Return CiCell(i, j) = 0
End Function

Function CiInMarket(i, j)
	Return Abs(i - CI_MID) <= CI_MARKET And Abs(j - CI_MID) <= CI_MARKET
End Function

; The maze: nodes on odd cells, walls between them on the cells in between.
Function CityMaze()
	CiDirX(0) = 1 : CiDirZ(0) = 0 : CiDirX(1) = -1 : CiDirZ(1) = 0
	CiDirX(2) = 0 : CiDirZ(2) = 1 : CiDirX(3) = 0 : CiDirZ(3) = -1
	For j = 0 To CI_N - 1
		For i = 0 To CI_N - 1
			CiCell(i, j) = 1 : CiBig(i, j) = False
		Next
	Next
	CiCell(1, 1) = 0
	sp = 1 : CiStack(0) = 1 * CI_N + 1
	While sp > 0
		top = CiStack(sp - 1)
		ci = top Mod CI_N : cj = top / CI_N
		; The unvisited neighbouring nodes, in a random order: try from a random direction onwards.
		d0 = JourneyRndInt(0, 3)
		moved = False
		For t = 0 To 3
			d = (d0 + t) Mod 4
			ni = ci + CiDirX(d) * 2 : nj = cj + CiDirZ(d) * 2
			If moved = False And ni >= 1 And nj >= 1 And ni <= CI_N - 2 And nj <= CI_N - 2 Then
				If CiCell(ni, nj) = 1 Then
					CiCell(ci + CiDirX(d), cj + CiDirZ(d)) = 0
					CiCell(ni, nj) = 0
					CiStack(sp) = nj * CI_N + ni : sp = sp + 1
					moved = True
				EndIf
			EndIf
		Next
		If moved = False Then sp = sp - 1
	Wend
	; Extra openings, so that the streets form loops and the town is not one long corridor.
	For j = 1 To CI_N - 2
		For i = 1 To CI_N - 2
			If ((i + j) And 1) = 1 And CiCell(i, j) = 1 Then
				If JourneyRndInt(0, 99) < 18 Then CiCell(i, j) = 0
			EndIf
		Next
	Next
	; The market and the ring road around it.
	For j = CI_MID - CI_MARKET - 1 To CI_MID + CI_MARKET + 1
		For i = CI_MID - CI_MARKET - 1 To CI_MID + CI_MARKET + 1
			CiCell(i, j) = 0
		Next
	Next
	; The avenue from the west gate to the east, and the alley to the grate with houses on both sides and at its end.
	For i = 0 To CI_ALLEYX
		CiCell(i, CI_MID) = 0
	Next
	For j = CI_ALLEYZ0 To CI_ALLEYZ1 + 1
		CiCell(CI_ALLEYX - 1, j) = 1 : CiCell(CI_ALLEYX + 1, j) = 1
		If j <= CI_ALLEYZ1 Then CiCell(CI_ALLEYX, j) = 0 Else CiCell(CI_ALLEYX, j) = 1
	Next
	; The streets outside the market, where walkers start.
	ci_streets = 0
	For j = 0 To CI_N - 1
		For i = 0 To CI_N - 1
			If CiCell(i, j) = 0 And CiInMarket(i, j) = False Then
				CiStreetI(ci_streets) = i : CiStreetJ(ci_streets) = j : ci_streets = ci_streets + 1
			EndIf
		Next
	Next
End Function

; The next cell for someone walking the streets: a neighbouring street cell, not back where they came from unless it is a dead end.
Function CityNextCell(p.CityPerson)
	d0 = JourneyRndInt(0, 3)
	ni = p\pci : nj = p\pcj
	For t = 0 To 3
		d = (d0 + t) Mod 4
		i = p\ci + CiDirX(d) : j = p\cj + CiDirZ(d)
		If CiStreet(i, j) And (i <> p\pci Or j <> p\pcj) Then
			ni = i : nj = j
			Exit
		EndIf
	Next
	dx = ni - p\ci : dz = nj - p\cj
	p\pci = p\ci : p\pcj = p\cj : p\ci = ni : p\cj = nj
	; Keep to one side of the street: the lane is across the direction of walking.
	p\tx = CiPos(ni) - dz * p\lane : p\tz = CiPos(nj) + dx * p\lane
End Function

; The guards walk the ring road around the market.
Function CityGuardPoint(p.CityPerson)
	r# = (CI_MARKET + 1) * CI_CELL
	Select p\waypoint Mod 4
		Case 0 : p\tx = -r : p\tz = -r
		Case 1 : p\tx = r : p\tz = -r
		Case 2 : p\tx = r : p\tz = r
		Case 3 : p\tx = -r : p\tz = r
	End Select
End Function

; A house on cells i, j to i + w - 1, j + d - 1. One-cell houses are the tavern one time in three.
Function CityHouse(i, j, w, d, plaster, roofs)
	x# = (CiPos(i) + CiPos(i + w - 1)) / 2 : z# = (CiPos(j) + CiPos(j + d - 1)) / 2
	ci_houses = ci_houses + 1
	If w = 1 And d = 1 And JourneyRndInt(0, 2) = 0 Then
		t = CopyEntity(ci_tavern, JourneyScene)
		PositionEntity t, x, 0, z
		TurnEntity t, 0, JourneyRndInt(0, 3) * 90, 0
		ShowEntity t
		ci_entities = ci_entities + 1
		Return
	EndIf
	sw# = w * CI_CELL - 0.6 : sd# = d * CI_CELL - 0.6
	h# = BenchRnd(5, 8) + (w + d - 2) * 2
	base = JourneyBox(0, x, 0, z, sw, h, sd, 230, 220, 200)
	JourneyMaterialApply base, TEX_BRICK, 128, 1, 1
	beam = JourneyBox(base, 0, 0.1, 0, 1.01, 0.08, 1.01, 90, 60, 40)
	roof = CopyEntity(roofs, JourneyScene)
	PositionEntity roof, x, h + 2, z
	ScaleEntity roof, sw * 0.75, 2.5, sd * 0.75
	ShowEntity roof
	ci_entities = ci_entities + 3
End Function

; A copy of a prop model against a wall: c + n * depth + t * along, facing the street (turned by extra degrees).
; Where along a house wall the plants stand: two in each corner.
Function CityGreenAt#(k)
	Select k
		Case 0 : Return -4.5
		Case 1 : Return 4.5
		Case 2 : Return -3.6
		Default : Return 3.6
	End Select
End Function

Function CityPlace(src, i, j, dir, along#, depth#, extra#)
	nx# = CiDirX(dir) : nz# = CiDirZ(dir)
	e = CopyEntity(src, JourneyScene)
	PositionEntity e, CiPos(i) + nx * depth - nz * along, 0, CiPos(j) + nz * depth + nx * along
	RotateEntity e, 0, -ATan2(-nx, -nz) + extra, 0
	ShowEntity e
	ci_entities = ci_entities + 1 : ci_props = ci_props + 1
	Return e
End Function

; What stands along one house wall of a street cell: a row of barrels, tables, a lamp and a sign post, a cart, a stall or nothing.
Function CityDressWall(i, j, dir)
	theme = JourneyRndInt(0, 9)
	If (theme = 7 Or theme = 8) And CiBig(i, j) Then theme = JourneyRndInt(0, 6)
	Select theme
		Case 0, 1, 2, 3
			For k = 0 To 4
				CityPlace CityProp(k And 1), i, j, dir, -4 + k * 2, 4.2, BenchRnd(0, 360)
				If JourneyRndInt(0, 2) > 0 Then CityPlace CityProp(1), i, j, dir, -4 + k * 2, 3.0, BenchRnd(0, 360)
			Next
		Case 4, 5
			CityPlace CityProp(2), i, j, dir, -2.5, 3.8, 0
			CityPlace CityProp(2), i, j, dir, 2.5, 3.8, 0
			CityPlace CityProp(1), i, j, dir, 0, 4.4, BenchRnd(0, 360)
		Case 6
			CityPlace CityProp(4), i, j, dir, -3, 4.4, 0
			CityPlace CityProp(5), i, j, dir, 3, 4.2, 0
		Case 7
			CityPlace CityProp(3), i, j, dir, 0, 3.2, 90
			CiBig(i, j) = True
		Case 8
			CityPlace CityBooth(JourneyRndInt(0, 2)), i, j, dir, 0, 2.6, 0
			CiBig(i, j) = True
	End Select
End Function

Function CityCreate()
	ci_camera = JourneyCamera(160, 175, 200, 400)
	JourneyFog ci_camera, 160, 175, 200, 120, 380
	JourneySun 50, 70
	AmbientLight 100, 95, 90
	JourneyListener ci_camera
	UiAttach ci_camera
	JourneyKeepFx JourneyReverb(0.5, 0.2)
	ci_echo = JourneyKeepFx(JourneyEcho(0.25, 0.35, 0))
	ci_step = JourneyLoadSound(JOURNEY_STEP$, False)
	ci_crowd = JourneyLoadSound(JOURNEY_STREAM$, True)

	ground = CreatePlane(1, JourneyScene)
	JourneyMaterialApply ground, TEX_ROCK, 128, 4, 4
	plaster = JourneyTexture(TEX_BRICK, 128)
	wood = JourneyTexture(TEX_BARK, 64)
	ci_tavern = JourneyModel("tavern.glb", False)
	ScaleEntity ci_tavern, 0.55, 0.55, 0.55
	roofs = CreateCone(4, True, JourneyScene)
	RotateMesh roofs, 0, 45, 0
	EntityColor roofs, 150, 60, 45
	HideEntity roofs

	; The maze of streets, then houses on the other cells: some merged into blocks of 2 or 2 x 2 cells.
	JourneyLoading "Laying out the streets...", 0.1
	CityMaze()
	ci_entities = 0 : ci_houses = 0
	For j = 0 To CI_N - 1
		JourneyLoading "Building the town...", 0.15 + 0.35 * j / CI_N
		For i = 0 To CI_N - 1
			If CiCell(i, j) = 1 Then
				w = 1 : d = 1
				If JourneyRndInt(0, 99) < 40 And i + 1 < CI_N And j + 1 < CI_N Then
					If CiCell(i + 1, j) = 1 And CiCell(i, j + 1) = 1 And CiCell(i + 1, j + 1) = 1 Then w = 2 : d = 2
				EndIf
				If w = 1 And JourneyRndInt(0, 1) = 0 Then
					If i + 1 < CI_N Then
						If CiCell(i + 1, j) = 1 Then w = 2
					EndIf
					If w = 1 And j + 1 < CI_N Then
						If CiCell(i, j + 1) = 1 Then d = 2
					EndIf
				EndIf
				For dj = 0 To d - 1
					For di = 0 To w - 1
						CiCell(i + di, j + dj) = 2
					Next
				Next
				CityHouse i, j, w, d, plaster, roofs
			EndIf
		Next
	Next

	; The market: stalls (three models) in two rings, facing the middle.

	CityBooth(0) = JourneyModel("booth_food2.glb", False)
	CityBooth(1) = JourneyModel("booth_wear.glb", False)
	CityBooth(2) = JourneyModel("booth_game.glb", False)
	ci_stalls = 0
	For ring = 0 To 1
		n = 8 + ring * 8
		For i = 0 To n - 1
			a# = i * 360.0 / n + ring * 11
			r# = 12 + ring * 12
			x# = Sin(a) * r : z# = Cos(a) * r
			; The outer ring leaves gaps where the avenue comes in and goes out.
			If ring = 0 Or Abs(z) >= 8 Then
				stall = CopyEntity(CityBooth(JourneyRndInt(0, 2)), JourneyScene)
				PositionEntity stall, x, 0, z
				RotateEntity stall, 0, 180 - a, 0
				ShowEntity stall
				ci_entities = ci_entities + 1
				; Where buyers stand: in front of the stall, towards the middle.
				CityStallX(ci_stalls) = Sin(a) * (r - 2) : CityStallZ(ci_stalls) = Cos(a) * (r - 2)
				ci_stalls = ci_stalls + 1
			EndIf
		Next
	Next
	crowd = CreatePivot(JourneyScene)
	JourneyEmit ci_crowd, crowd

	; Props along the streets (models), against the house walls: barrels, tables, carts, lamps, sign posts and street stalls. Every wall
	; of a street cell outside the market gets one theme, in a random order, until there are enough props for the scale.
	JourneyLoading "Filling the streets...", 0.6
	CityProp(0) = JourneyModel("barrel.glb", False)
	CityProp(1) = JourneyModel("smallbarrel.glb", False)
	CityProp(2) = JourneyModel("table.glb", False)
	CityProp(3) = JourneyModel("cart.glb", False)
	CityProp(4) = JourneyModel("lamp.glb", False)
	CityProp(5) = JourneyModel("signpost.glb", False)
	edges = 0
	For s = 0 To ci_streets - 1
		i = CiStreetI(s) : j = CiStreetJ(s)
		For d = 0 To 3
			; Not at the gate, where the walk starts.
			If CiStreet(i + CiDirX(d), j + CiDirZ(d)) = False And edges <= CI_EDGEMAX And (i > 1 Or j <> CI_MID) Then
				CiEdgeI(edges) = i : CiEdgeJ(edges) = j : CiEdgeD(edges) = d : edges = edges + 1
			EndIf
		Next
	Next
	For e = edges - 1 To 1 Step -1
		k = JourneyRndInt(0, e)
		t = CiEdgeI(e) : CiEdgeI(e) = CiEdgeI(k) : CiEdgeI(k) = t
		t = CiEdgeJ(e) : CiEdgeJ(e) = CiEdgeJ(k) : CiEdgeJ(k) = t
		t = CiEdgeD(e) : CiEdgeD(e) = CiEdgeD(k) : CiEdgeD(k) = t
	Next
	props = Int(8000 * JourneyDetail * CI_GPU) + 20
	ci_props = 0
	For e = 0 To edges - 1
		If ci_props < props Then CityDressWall CiEdgeI(e), CiEdgeJ(e), CiEdgeD(e)
	Next
	; Plants (scans: ferns, weeds, flowers, shrubs) in the corners of the house walls. The props above run out of walls first, so these are
	; what more detail adds.
	CityGreen(0) = JourneyScan("ph_fern.glb", 1.0)
	CityGreen(1) = JourneyScan("ph_weed.glb", 0.6)
	CityGreen(2) = JourneyScan("ph_gazania.glb", 0.6)
	CityGreen(3) = JourneyScan("ph_shrub4.glb", 1.0)
	CityGreen(4) = JourneyScan("ph_rooibos.glb", 0.9)
	greens = Int(1000 * JourneyDetail * CI_GPU) + 2
	ci_greens = 0
	For e = 0 To edges - 1
		For side = 0 To 3
			If ci_greens < greens Then
				g = CityPlace(CityGreen(JourneyRndInt(0, 4)), CiEdgeI(e), CiEdgeJ(e), CiEdgeD(e), CityGreenAt(side), 4.4, BenchRnd(0, 360))
				size# = BenchRnd(0.8, 1.3)
				ScaleEntity g, size, size, size
				ci_props = ci_props - 1 : ci_greens = ci_greens + 1
			EndIf
		Next
	Next

	; The grate in the alley.
	metal = JourneyTexture(TEX_METAL, 32)
	ci_grate = CreatePivot(JourneyScene)
	PositionEntity ci_grate, CiPos(CI_ALLEYX), 0.02, CiPos(CI_ALLEYZ1)
	g = JourneyBox(ci_grate, 0, 0, 0, 1.6, 0.06, 1.6, 90, 90, 100) : EntityTexture g, metal
	JourneyBox 0, EntityX(ci_grate), -0.6, EntityZ(ci_grate), 1.5, 0.6, 1.5, 5, 5, 5

	; Dust in the air of the streets.
	ci_haze = JourneyHazeCreate(Int(1000 * JourneyDetail * CI_AIR) + 20, 2.5, 200, 185, 160, 0.04)

	; People.
	JourneyLoading "Waking the townsfolk...", 0.8
	walker = JourneyWalker()
	ci_walkers = Int(1200 * JourneyScale * CI_CPU) + 12
	ci_guards = 0
	For i = 1 To ci_walkers
		p.CityPerson = New CityPerson
		p\ent = CopyEntity(walker, JourneyScene)
		ShowEntity p\ent
		k = i Mod 10
		If k = 0 Then
			p\role = CI_GUARD : ci_guards = ci_guards + 1
			JourneyTint p\ent, 80, 80, 110
			spear = CreateCylinder(4, True, p\ent) : ScaleEntity spear, 0.03, 1.2, 0.03 : PositionEntity spear, 0.45, 1.3, 0.2
			p\waypoint = JourneyRndInt(0, 3)
			CityGuardPoint p
			p\x = p\tx + BenchRnd(-5, 5) : p\z = p\tz + BenchRnd(-5, 5)
			p\speed = 0.07
		ElseIf k <= 6 Then
			p\role = CI_BUYER
			JourneyTint p\ent, JourneyRndInt(100, 255), JourneyRndInt(80, 220), JourneyRndInt(60, 200)
			p\stall = JourneyRndInt(0, ci_stalls - 1)
			p\x = BenchRnd(-28, 28) : p\z = BenchRnd(-28, 28)
			p\tx = CityStallX(p\stall) : p\tz = CityStallZ(p\stall)
			p\speed = BenchRnd(0.04, 0.07)
		Else
			p\role = CI_WANDER
			JourneyTint p\ent, JourneyRndInt(100, 255), JourneyRndInt(80, 220), JourneyRndInt(60, 200)
			s = JourneyRndInt(0, ci_streets - 1)
			p\ci = CiStreetI(s) : p\cj = CiStreetJ(s) : p\pci = p\ci : p\pcj = p\cj
			p\lane = BenchRnd(-2.5, 2.5)
			p\x = CiPos(p\ci) + BenchRnd(-2, 2) : p\z = CiPos(p\cj) + BenchRnd(-2, 2)
			CityNextCell p
			p\speed = BenchRnd(0.05, 0.08)
		EndIf
		p\moving = -1
		SetAnimTime p\ent, BenchRnd(0, JourneyWalkFrames)
	Next
	; Merchants behind the stalls.
	For i = 0 To ci_stalls - 1
		p.CityPerson = New CityPerson
		p\ent = CopyEntity(walker, JourneyScene)
		ShowEntity p\ent
		p\role = CI_MERCHANT
		JourneyTint p\ent, 200, 170, 120
		p\x = CityStallX(i) * 1.25 : p\z = CityStallZ(i) * 1.25
		PositionEntity p\ent, p\x, 0, p\z
		JourneyFace p\ent, -p\x, -p\z, 0
		Animate p\ent, 1, 0.1
	Next

	; The script: through the gate, across the market, to a stall, into the alley, to the grate.
	PathClear()
	PathKey 0.00, -CI_HALF + 2, 1.7, 0, -90, 0
	PathKey 0.15, -CI_HALF + 60, 1.7, 0, -90, 0
	PathKey 0.28, -32, 1.7, 0, -100, 0
	PathKey 0.36, -18, 1.7, -8, -150, 5
	PathLook 0.40, CityStallX(1) * 0.8, 1.7, CityStallZ(1) * 0.8, CityStallX(1) * 1.2, 1.0, CityStallZ(1) * 1.2
	PathLook 0.52, CityStallX(1) * 0.8, 1.7, CityStallZ(1) * 0.8, CityStallX(1) * 1.2, 1.0, CityStallZ(1) * 1.2
	PathKey 0.60, 20, 1.7, 5, -90, 0
	PathKey 0.74, CiPos(CI_ALLEYX) - 1, 1.7, 0, -90, 0
	PathKey 0.80, CiPos(CI_ALLEYX), 1.7, CiPos(CI_ALLEYZ0), 0, 0
	PathLook 0.90, EntityX(ci_grate) - 0.3, 1.7, EntityZ(ci_grate) - 2.2, EntityX(ci_grate), 0, EntityZ(ci_grate)
	PathLook 1.00, EntityX(ci_grate) - 0.3, 1.7, EntityZ(ci_grate) - 2.2, EntityX(ci_grate), 0, EntityZ(ci_grate)
	ci_bought = 0 : ci_turns = 0
	GameQuestAdd "Under the Town", "Find a way into the sewers"
End Function

Function CityUpdate(frame, u#)
	EventStep u
	PathApply ci_camera, u
	If PathSpeed > 0.01 Then JourneyStep ci_step, ci_camera, True
	cx# = EntityX(ci_camera) : cz# = EntityZ(ci_camera)
	GameMapBegin cx, cz, EntityYaw(ci_camera), 50

	n = 0
	For p.CityPerson = Each CityPerson
		If p\role <> CI_MERCHANT Then
			moving = True
			If p\wait > 0 Then
				; Standing at a stall, buying.
				p\wait = p\wait - 1
				moving = False
				If p\wait = 0 Then
					ci_bought = ci_bought + 1
					p\stall = (p\stall + JourneyRndInt(1, ci_stalls - 1)) Mod ci_stalls
					p\tx = CityStallX(p\stall) : p\tz = CityStallZ(p\stall)
				EndIf
			Else
				dx# = p\tx - p\x : dz# = p\tz - p\z
				d# = Sqr(dx * dx + dz * dz)
				If d < 0.3 Then
					Select p\role
						Case CI_GUARD : p\waypoint = p\waypoint + 1 : CityGuardPoint p
						Case CI_BUYER : p\wait = JourneyRndInt(60, 240)
						Case CI_WANDER : CityNextCell p
					End Select
					ci_turns = ci_turns + 1
				Else
					p\x = p\x + dx / d * p\speed : p\z = p\z + dz / d * p\speed
					JourneyFace p\ent, dx, dz, 0
				EndIf
			EndIf
			; Walking or standing: the animation is started or stopped only when that changes.
			If moving <> p\moving Then
				If moving Then Animate p\ent, 1, JourneyWalkSpeed(p\speed) Else Animate p\ent, 1, 0.05
				p\moving = moving
			EndIf
			PositionEntity p\ent, p\x, 0, p\z
			If ((frame + n) And 15) = 0 And moving Then
				dx# = p\x - cx : dz# = p\z - cz
				If dx * dx + dz * dz < 30 * 30 Then JourneyStep ci_step, p\ent, False
			EndIf
			If p\role = CI_GUARD Then GameMapDot p\x, p\z, $6060FF Else GameMapDot p\x, p\z, $C0C0C0
		EndIf
		n = n + 1
	Next
	UpdateWorld

	; Buying a helmet: the trade window of the merchant (drawn after the HUD).
	If Event(0.48) Then
		PlayerGold = PlayerGold - 60
		GameGive ITEM_HELMET, 1
		slot = GameFind(ITEM_HELMET)
		If slot >= 0 Then GameEquip slot
		GameXp 20
	EndIf
	; The alley: an echo comes in.
	If Event(0.78) Then JourneyEffectParam ci_echo, 1, 0.45, 1500
	If Event(0.92) Then GameQuestUpdate "Under the Town", "Climb down the grate", False
	If Between(0.93, 1.01) Then RotateEntity ci_grate, 0, 0, Blend(0.93, 0.98) * 100
	JourneyHazeStep ci_haze, ci_camera, 25, 0.3, 4.5
	JourneyAudioUpdate ci_camera
	GameHud ci_camera, frame
	If Between(0.42, 0.51) Then CityTradeWindow UiH / 720.0, Blend(0.43, 0.48)
End Function

; The merchant's window: what the stall sells, with prices, the cursor moving to the helmet.
Function CityTradeWindow(k#, t#)
	If k < 0.5 Then k = 0.5
	w# = 520 * k : h# = 360 * k
	x# = (UiW - w) / 2 : y# = (UiH - h) / 2
	UiPanel x, y, w, h, "Merchant - Arms and Armour"
	For i = 0 To 7
		item = ITEM_SWORD + i
		ry# = y + 40 * k + i * 38 * k
		If i = 3 Then UiRect x + 8, ry - 2, w - 16, 36 * k, 80, 70, 40, 0.8
		UiIcon x + 12, ry, 32 * k, ItemIcon(item), 255, 255, 255, 1
		UiText x + 56 * k, ry + 6 * k, ItemName(item), 230, 230, 220, 1, k, False
		UiText x + w - 90 * k, ry + 6 * k, ItemValue(item) + " g", 230, 200, 80, 1, k, False
	Next
	UiText x + 12, y + h - 28 * k, "Your gold: " + PlayerGold, 230, 200, 80, 1, k, False
	cxp# = UiW / 2 + (x + w - 60 * k - UiW / 2) * t : cyp# = UiH / 2 + (y + 40 * k + 3 * 38 * k + 14 * k - UiH / 2) * t
	UiRect cxp, cyp, 4, 14, 255, 255, 255, 1
	UiRect cxp, cyp, 10, 4, 255, 255, 255, 1
End Function

Function CityResult$()
	Return " entities=" + ci_entities + " houses=" + ci_houses + " props=" + ci_props + " greens=" + ci_greens + " stalls=" + ci_stalls + " walkers=" + ci_walkers + " guards=" + ci_guards + " bought=" + ci_bought + " turns=" + ci_turns + " sounds=" + JourneySoundsPlayed + GameResult$()
End Function

Function CityFree()
	Delete Each CityPerson
End Function
