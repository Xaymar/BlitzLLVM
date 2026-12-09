; The town of the tornado benchmark (tornado.bb): streets of wooden houses with their yards, cars, trees, lamps and fences, and a farm
; west of town where the tornado comes from. Every part that can fly is a piece: a physics body with a copy of its template.
;
; The town sits on terraces down a gentle slope, in rolling hills with woods (see TnTerrain).
;
; A piece starts static (part of a house, a fence on its post, a tree in the ground) with a threshold: when the push of the wind on
; it (the acceleration it would get, m/s^2) passes the threshold, it becomes dynamic (PieceRelease). Loose things (cars, furniture,
; logs, stones, trash cans) are dynamic from the start, asleep until something wakes them. A house whose walls are mostly gone falls
; in: the rest of it is released.
;
; BENCH_SCALE sets the size of the town (streets and lots, and with them the pieces), BENCH_DETAIL what each piece looks like.

Const PK_WALL = 0, PK_ROOF = 1, PK_RIDGE = 2, PK_FASCIA = 3, PK_TRIM = 4, PK_GABLE = 5, PK_FLOOR = 6, PK_CHIMNEY = 7, PK_PORCH = 8
Const PK_FURN = 9, PK_CAR = 10, PK_WHEEL = 11, PK_TREE = 12, PK_LAMP = 13, PK_FENCE = 14, PK_MAIL = 15, PK_CAN = 16, PK_STONE = 17
Const PK_LOG = 18, PK_BALE = 19, PK_KINDS = 20

; Thresholds of the static pieces in m/s^2 of wind load (see above).
Const THR_WALL# = 30, THR_ROOF# = 20, THR_RIDGE# = 12, THR_FASCIA# = 16, THR_TRIM# = 26, THR_GABLE# = 24, THR_FLOOR# = 60
Const THR_CHIMNEY# = 45, THR_PORCH# = 22, THR_TREE# = 40, THR_LAMP# = 10, THR_FENCE# = 12, THR_MAIL# = 15
; A house falls in when this part of its walls is gone; what is left then needs only this part of its threshold.
Const HOUSE_COLLAPSE# = 0.35, HOUSE_WEAK# = 0.3

; The pieces. PcK is the drag per mass (0.5 * air density * drag coefficient * area / mass): the wind's push is PcK * speed^2.
Global TnPieces, TnCap
Dim PcEnt(0), PcKind(0), PcK#(0), PcThr#(0), PcMass#(0), PcHouse(0), PcState(0), PcX#(0), PcY#(0), PcZ#(0), PcSpin#(0)
Global TnHouses, TnHouseCap
Dim HouseFirst(0), HouseLast(0), HouseWalls(0), HouseGone(0), HouseDown(0)
Dim TnKindCount(PK_KINDS - 1)
Global TnReleased, TnHousesDown, TnConstraints
; The physics world of the town: the default one holds only 10240 bodies.
Global TnWorld

; The ground under the next pieces: TnGY, or with TnFollow the terrain right under each piece (TnH).
Global TnGY#, TnFollow
; The size of the town: BENCH_SCALE 1 is a town of 4 streets of 8 lots on each side (about 18,400 bodies).
Global TnScale# = JourneyScale * 2

; How the next piece is turned, scaled and offset (reset by every Piece).
Global PPitch#, PYaw#, PRoll#, PSX# = 1, PSY# = 1, PSZ# = 1, POffY#, PHouse = -1

Function TnAlloc(cap, houses)
	TnCap = cap : TnPieces = 0
	Dim PcEnt(cap - 1), PcKind(cap - 1), PcK#(cap - 1), PcThr#(cap - 1), PcMass#(cap - 1), PcHouse(cap - 1), PcState(cap - 1)
	Dim PcX#(cap - 1), PcY#(cap - 1), PcZ#(cap - 1), PcSpin#(cap - 1)
	TnHouseCap = houses : TnHouses = 0
	Dim HouseFirst(houses - 1), HouseLast(houses - 1), HouseWalls(houses - 1), HouseGone(houses - 1), HouseDown(houses - 1)
	For k = 0 To PK_KINDS - 1
		TnKindCount(k) = 0
	Next
	TnReleased = 0 : TnHousesDown = 0 : TnConstraints = 0
End Function

; Registers body as a piece.
Function PieceAdd(body, x#, y#, z#, mass#, area#, thr#, kind)
	If TnPieces >= TnCap Then RuntimeError "tornado: more pieces than " + TnCap
	i = TnPieces
	PcEnt(i) = body : PcKind(i) = kind : PcMass(i) = mass : PcK(i) = 0.6 * area / mass : PcThr(i) = thr
	PcHouse(i) = PHouse : PcX(i) = x : PcY(i) = y : PcZ(i) = z
	; Which way and how hard a loose piece tumbles in the wind (a lever of a fraction of a metre).
	PcSpin(i) = BenchRnd(-0.35, 0.35)
	If thr > 0 Then PcState(i) = 0 Else PcState(i) = 1
	If PHouse >= 0 Then
		HouseLast(PHouse) = i
		If kind = PK_WALL Then HouseWalls(PHouse) = HouseWalls(PHouse) + 1
	EndIf
	TnKindCount(kind) = TnKindCount(kind) + 1
	TnPieces = TnPieces + 1
	Return i
End Function

; A piece: a body of shape (1 box, 2 sphere, 3 ellipsoid, 5 cylinder) with sizes a, b, c at x, y, z, showing a copy of tpl.
Function Piece(shape, tpl, x#, y#, z#, a#, b#, c#, mass#, area#, thr#, kind)
	motion = 3
	If thr > 0 Then motion = 1
	body = CreatePhysicsBody(shape, motion, a, b, c, JourneyScene, TnWorld)
	gy# = TnGY
	If TnFollow Then gy = TnH(x, z)
	y = y + gy
	PositionEntity body, x, y, z
	RotateEntity body, PPitch, PYaw, PRoll
	If tpl <> 0 Then
		m = CopyEntity(tpl, body)
		If PSX <> 1 Or PSY <> 1 Or PSZ <> 1 Then ScaleEntity m, PSX, PSY, PSZ
		If POffY <> 0 Then PositionEntity m, 0, POffY, 0
	EndIf
	If motion = 3 Then PhysicsMass body, mass : PhysicsAngularDamping body, 0.3
	PPitch = 0 : PYaw = 0 : PRoll = 0 : PSX = 1 : PSY = 1 : PSZ = 1 : POffY = 0
	PieceAdd body, x, y, z, mass, area, thr, kind
	Return body
End Function

; Makes piece i dynamic, and lets its house fall in when most of its walls are gone.
Function PieceRelease(i)
	If PcState(i) <> 0 Then Return
	e = PcEnt(i)
	PhysicsBodyMotion e, 3
	PhysicsMass e, PcMass(i)
	PhysicsAngularDamping e, 0.3
	PcState(i) = 1
	TnReleased = TnReleased + 1
	h = PcHouse(i)
	If h >= 0 And PcKind(i) = PK_WALL Then
		HouseGone(h) = HouseGone(h) + 1
		If HouseDown(h) = 0 And HouseGone(h) > HouseWalls(h) * HOUSE_COLLAPSE Then
			HouseDown(h) = 1
			TnHousesDown = TnHousesDown + 1
			For k = HouseFirst(h) To HouseLast(h)
				If PcState(k) = 0 Then
					Select PcKind(k)
						Case PK_ROOF, PK_RIDGE, PK_FASCIA, PK_GABLE
							PieceRelease k
						Default
							PcThr(k) = PcThr(k) * HOUSE_WEAK
					End Select
				EndIf
			Next
		EndIf
	EndIf
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Houses. A house stands on its centre cx, cz, turned by yaw (its front looks along -z when yaw is 0), nW wall panels wide and nD
; deep, of stories stories of height sh. Its pieces are given in its own space and turned into the world by HouseTf.

Const HF_PORCH = 1, HF_CHIMNEY = 2, HF_FURNITURE = 4, HF_WINDOWS = 8, HF_DOOR = 16
Global HCX#, HCZ#, HYaw#, HTX#, HTZ#

Function HouseTf(lx#, lz#)
	c# = Cos(HYaw) : s# = Sin(HYaw)
	HTX = HCX + lx * c - lz * s
	HTZ = HCZ + lx * s + lz * c
End Function

; A static box that is not a piece (foundations, kerbs): a coloured cube and its body.
Function TnStaticBox(x#, y#, z#, hx#, hy#, hz#, yaw#, r, g, b)
	body = CreatePhysicsBody(1, 1, hx, hy, hz, JourneyScene, TnWorld)
	PositionEntity body, x, y + TnGY, z
	RotateEntity body, 0, yaw, 0
	m = CreateCube(body)
	ScaleEntity m, hx, hy, hz
	EntityColor m, r, g, b
	Return body
End Function

Function BuildHouse(cx#, cz#, yaw#, nW, nD, stories, sh#, colour, roof, flags)
	If TnHouses >= TnHouseCap Then Return
	h = TnHouses : TnHouses = TnHouses + 1
	HouseFirst(h) = TnPieces : HouseLast(h) = TnPieces - 1 : HouseWalls(h) = 0 : HouseGone(h) = 0 : HouseDown(h) = 0
	PHouse = h
	HCX = cx : HCZ = cz : HYaw = yaw
	W# = nW * PANEL_W : D# = nD * PANEL_W + 2 * WALL_T
	sy# = sh / STORY_H
	; The foundation stays where it is.
	TnStaticBox cx, -0.7, cz, W / 2 + 0.15, 1.3, D / 2 + 0.15, yaw, 150, 148, 142
	y0# = 0.6
	For s = 0 To stories - 1
		fy# = y0 + s * (sh + 0.15)
		; The floor: tiles of about 2.5 metres under the whole footprint, the walls stand on them.
		tx = Int(W / 2.5) : tz = Int(D / 2.5)
		If tx < 1 Then tx = 1
		If tz < 1 Then tz = 1
		sw# = W / tx : sd# = D / tz
		For i = 0 To tx - 1
			For j = 0 To tz - 1
				HouseTf -W / 2 + (i + 0.5) * sw, -D / 2 + (j + 0.5) * sd
				PYaw = yaw : PSX = sw : PSZ = sd
				Piece 1, TplFloor, HTX, fy + 0.075, HTZ, sw / 2, 0.075, sd / 2, sw * sd * 25, sw * sd, THR_FLOOR, PK_FLOOR
			Next
		Next
		wy# = fy + 0.15 + sh / 2
		weak# = 1.0 - 0.2 * s
		; Front (-z) and back (+z) walls.
		For i = 0 To nW - 1
			kind = TPL_PLAIN
			If (flags And HF_WINDOWS) <> 0 And ((i + s) Mod 2) = 1 And i > 0 And i < nW - 1 Then kind = TPL_WINDOW
			If s = 0 And (flags And HF_DOOR) <> 0 And i = nW / 2 Then kind = TPL_DOOR
			HouseTf -W / 2 + (i + 0.5) * PANEL_W, -D / 2 + WALL_T / 2
			PYaw = yaw + 180 : PSY = sy
			Piece 1, TplWall(kind, colour), HTX, wy, HTZ, PANEL_W / 2, sh / 2, WALL_T / 2, PANEL_W * sh * 45, PANEL_W * sh, THR_WALL * weak, PK_WALL
			kind = TPL_PLAIN
			If (flags And HF_WINDOWS) <> 0 And ((i + s) Mod 2) = 0 And i > 0 And i < nW - 1 Then kind = TPL_WINDOW
			If s = 0 And (flags And HF_DOOR) <> 0 And (flags And HF_WINDOWS) <> 0 And i = 1 Then kind = TPL_DOOR
			HouseTf -W / 2 + (i + 0.5) * PANEL_W, D / 2 - WALL_T / 2
			PYaw = yaw : PSY = sy
			Piece 1, TplWall(kind, colour), HTX, wy, HTZ, PANEL_W / 2, sh / 2, WALL_T / 2, PANEL_W * sh * 45, PANEL_W * sh, THR_WALL * weak, PK_WALL
		Next
		; Left (-x) and right (+x) walls, between the front and the back.
		For j = 0 To nD - 1
			kind = TPL_PLAIN
			If (flags And HF_WINDOWS) <> 0 And (j = 1 Or j = nD - 2) Then kind = TPL_WINDOW
			HouseTf -W / 2 + WALL_T / 2, -D / 2 + WALL_T + (j + 0.5) * PANEL_W
			PYaw = yaw + 90 : PSY = sy
			Piece 1, TplWall(kind, colour), HTX, wy, HTZ, PANEL_W / 2, sh / 2, WALL_T / 2, PANEL_W * sh * 45, PANEL_W * sh, THR_WALL * weak, PK_WALL
			HouseTf W / 2 - WALL_T / 2, -D / 2 + WALL_T + (j + 0.5) * PANEL_W
			PYaw = yaw - 90 : PSY = sy
			Piece 1, TplWall(kind, colour), HTX, wy, HTZ, PANEL_W / 2, sh / 2, WALL_T / 2, PANEL_W * sh * 45, PANEL_W * sh, THR_WALL * weak, PK_WALL
		Next
		; Corner boards, just outside the corners.
		For cxs = -1 To 1 Step 2
			For czs = -1 To 1 Step 2
				HouseTf cxs * (W / 2 + 0.071), czs * (D / 2 + 0.071)
				PYaw = yaw : PSY = sy
				Piece 1, TplCorner, HTX, wy, HTZ, 0.07, sh / 2, 0.07, 0.14 * 0.14 * sh * 500, 0.14 * sh, THR_TRIM * weak, PK_TRIM
			Next
		Next
		; Furniture, in a grid of cells over the floor.
		If flags And HF_FURNITURE Then
			cw# = (W - 1.0) / 3 : cd# = (D - 1.0) / 2
			For ci = 0 To 2
				For cj = 0 To 1
					If BenchRnd(0, 1) < 0.75 Then
						k = JourneyRndInt(0, FURN_KINDS - 1)
						turn = JourneyRndInt(0, 1) * 90
						ex# = FurnHX(k) : ez# = FurnHZ(k)
						If turn = 90 Then ex = FurnHZ(k) : ez = FurnHX(k)
						If ex * 2 + 0.1 > cw Or ez * 2 + 0.1 > cd Then k = 4 : turn = 0
						HouseTf -W / 2 + 0.5 + (ci + 0.5) * cw, -D / 2 + 0.5 + (cj + 0.5) * cd
						PYaw = yaw + turn
						Piece 1, TplFurn(k), HTX, fy + 0.15 + FurnHY(k) + 0.002, HTZ, FurnHX(k), FurnHY(k), FurnHZ(k), FurnMass(k), FurnHX(k) * FurnHY(k) * 4, 0, PK_FURN
					EndIf
				Next
			Next
		EndIf
	Next
	ytop# = y0 + stories * (sh + 0.15)
	; The roof: two slopes of panels from the eaves (0.35 beyond the walls) up to just short of the ridge.
	pitch# = 34
	If nD <= 3 Then pitch = 22
	over# = 0.35
	If nD <= 3 Then over = 0.2
	run# = D / 2 + over
	slope# = run / Cos(pitch) - 0.12
	rows = Int(slope / ROOF_L)
	If rows < 1 Then rows = 1
	pl# = slope / rows
	ye# = ytop - over * Tan(pitch)
	For side = -1 To 1 Step 2
		For j = 0 To rows - 1
			sd = (j + 0.5) * pl
			; Along the slope from the eave, then out along the normal by half the panel's thickness.
			lz# = side * (run - sd * Cos(pitch) + 0.13 * Sin(pitch))
			ly# = ye + sd * Sin(pitch) + 0.13 * Cos(pitch)
			For i = 0 To nW - 1
				HouseTf -W / 2 + (i + 0.5) * PANEL_W, lz
				If side < 0 Then PYaw = yaw Else PYaw = yaw + 180
				PPitch = -pitch : PSZ = pl / ROOF_L : POffY = 0.07
				Piece 1, TplRoof(roof), HTX, ly, HTZ, PANEL_W / 2, 0.13, pl / 2, PANEL_W * pl * 30, PANEL_W * pl, THR_ROOF, PK_ROOF
			Next
		Next
		; The fascia along the eave.
		n = Int(Floor(W / 2.5 + 0.99))
		fw# = W / n
		For i = 0 To n - 1
			HouseTf -W / 2 + (i + 0.5) * fw, side * (run + 0.06)
			PYaw = yaw : PSX = fw / 2.5
			Piece 1, TplFascia, HTX, ye - 0.04, HTZ, fw / 2, 0.1, 0.015, fw * 0.2 * 0.03 * 500, fw * 0.2, THR_FASCIA, PK_FASCIA
		Next
	Next
	; Ridge caps over the gap at the ridge.
	yr# = ytop + D / 2 * Tan(pitch) + 0.26 / Cos(pitch) - 0.02
	n = Int(Floor(W / 0.33))
	For i = 0 To n - 1
		HouseTf -W / 2 + (i + 0.5) * W / n, 0
		PYaw = yaw : PSX = (W / n) / 0.33 : POffY = -0.015
		Piece 1, TplRidge(roof), HTX, yr, HTZ, W / n / 2, 0.045, 0.18, 4, 0.12, THR_RIDGE, PK_RIDGE
	Next
	; The gables: two halves at each end, bodies made from their meshes (convex hulls).
	rise# = D / 2 * Tan(pitch)
	For ends = -1 To 1 Step 2
		For half = -1 To 1 Step 2
			m = TnGableMesh(half * D / 2, rise, colour)
			EntityParent m, JourneyScene
			HouseTf ends * (W / 2 - WALL_T / 2), 0
			PositionEntity m, HTX, ytop + TnGY, HTZ
			RotateEntity m, 0, yaw - ends * 90, 0
			body = CreatePhysicsBodyFromEntity(m, 1, 4, TnWorld)
			EntityParent body, JourneyScene, True
			EntityParent m, body, True
			area# = D / 2 * rise / 2
			PieceAdd body, HTX, ytop + rise / 3 + TnGY, HTZ, area * 45, area, THR_GABLE, PK_GABLE
		Next
	Next
	; The chimney: blocks of brick beside the right gable, from the ground to above the ridge, and its cap.
	If flags And HF_CHIMNEY Then
		top# = ytop + rise + 0.9
		n = Int(Floor(top))
		HouseTf W / 2 + 0.47, 0.6
		For k = 0 To n - 1
			PYaw = yaw
			Piece 1, TplChimney, HTX, k + 0.5, HTZ, 0.45, 0.5, 0.45, 0.81 * 1800, 0.9, THR_CHIMNEY * (1.0 - 0.5 * k / n), PK_CHIMNEY
		Next
		PYaw = yaw
		Piece 1, TplChimneyCap, HTX, n + 0.081, HTZ, 0.52, 0.08, 0.52, 80, 0.5, THR_CHIMNEY * 0.4, PK_CHIMNEY
	EndIf
	; The porch: a deck of three sections before the door, posts, railings and a roof (two-story houses), or a stoop.
	If flags And HF_PORCH Then
		dx# = -W / 2 + (nW / 2 + 0.5) * PANEL_W
		For i = -1 To 1
			HouseTf dx + i * PANEL_W, -D / 2 - 1.0
			PYaw = yaw
			Piece 1, TplDeck, HTX, 0.54, HTZ, PANEL_W / 2, 0.06, 1, PANEL_W * 2 * 20, PANEL_W * 2, THR_PORCH, PK_PORCH
		Next
		If stories > 1 Then
			For i = -1 To 1 Step 2
				HouseTf dx + i * (1.5 * PANEL_W - 0.07), -D / 2 - 1.93
				PYaw = yaw
				Piece 1, TplPost, HTX, 0.6 + 1.3, HTZ, 0.06, 1.3, 0.06, 20, 0.3, THR_PORCH, PK_PORCH
				HouseTf dx + i * PANEL_W, -D / 2 - 1.93
				PYaw = yaw : PSX = 0.88
				Piece 1, TplRail, HTX, 0.6 + 0.46, HTZ, PANEL_W * 0.44, 0.45, 0.04, 15, 0.6, THR_PORCH, PK_PORCH
			Next
			For i = -1 To 1
				HouseTf dx + i * PANEL_W, -D / 2 - 1.15
				PYaw = yaw : PPitch = -12 : PSZ = 2.3 / ROOF_L : POffY = 0.07
				Piece 1, TplRoof(roof), HTX, 3.75, HTZ, PANEL_W / 2, 0.13, 1.15, PANEL_W * 2.3 * 30, PANEL_W * 2.3, THR_ROOF, PK_ROOF
			Next
		EndIf
	EndIf
	PHouse = -1
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Yards and streets.

Function TnCar(x#, z#, yaw#, colour)
	PYaw = yaw
	car = Piece(1, TplCar(colour), x, 0.85, z, 0.9, 0.6, 2.2, 1300, 9, 0, PK_CAR)
	c# = Cos(yaw) : s# = Sin(yaw)
	For wx = -1 To 1 Step 2
		For wz = -1 To 1 Step 2
			lx# = wx * 1.02 : lz# = wz * 1.35
			px# = x + lx * c - lz * s : pz# = z + lx * s + lz * c
			PYaw = yaw : PRoll = 90
			wheel = Piece(5, TplWheel, px, 0.33, pz, 0.33, 0.11, 0, 20, 0.15, 0, PK_WHEEL)
			hinge = CreatePhysicsHingeConstraint(car, wheel, px, EntityY(wheel, True), pz, c, 0, s)
			PhysicsConstraintBreakForce hinge, 30000
			TnConstraints = TnConstraints + 1
		Next
	Next
End Function

Function TnTree(x#, z#, size#)
	k = JourneyRndInt(0, TREE_KINDS - 1)
	PYaw = BenchRnd(0, 360) : PSX = size : PSY = size : PSZ = size : POffY = -3 * size
	Piece 5, TplTree(k), x, 3 * size, z, 0.3 * size, 3 * size, 0, 600 * size * size * size, 18 * size * size, THR_TREE, PK_TREE
End Function

Function TnLamp(x#, z#, yaw#)
	PYaw = yaw
	Piece 5, TplLamp, x, 3, z, 0.08, 3, 0, 150, 0.7, THR_LAMP, PK_LAMP
End Function

Function TnStone(x#, y#, z#, r#, tpl)
	PYaw = BenchRnd(0, 360) : PSX = r : PSY = r : PSZ = r
	Piece 3, tpl, x, y + 0.65 * r, z, 1.0 * r, 0.65 * r, 0.85 * r, 2600 * 3.0 * r * r * r, 3.0 * r * r, 0, PK_STONE
End Function

; A row of fence sections from x0, z0 along the direction yaw (0: along +x), count sections of 2.5, picket or privacy.
Function TnFence(x0#, z0#, yaw#, count, privacy)
	c# = Cos(yaw) : s# = Sin(yaw)
	For i = 0 To count - 1
		d# = (i + 0.5) * 2.5
		x# = x0 + d * c : z# = z0 + d * s
		PYaw = yaw
		If privacy Then
			Piece 1, TplPrivacy, x, 0.9, z, 1.25, 0.9, 0.08, 60, 4.5, THR_FENCE * 1.5, PK_FENCE
		Else
			Piece 1, TplPicket, x, 0.5, z, 1.25, 0.5, 0.05, 25, 1.4, THR_FENCE, PK_FENCE
		EndIf
	Next
End Function

; A visual slab on the ground (roads, drives, walks): no body, the ground holds everything.
Function TnSlab(x0#, z0#, x1#, z1#, y#, kind, r, g, b)
	GBegin JourneyScene
	GUse kind
	GUV = 4
	GCol r, g, b
	GQuad x0, y + TnGY, z0, x0, y + TnGY, z1, x1, y + TnGY, z1, x1, y + TnGY, z0
	Return GMesh
End Function

; One lot: the house, its drive and car, fences, shed, wood pile, cans, tree, stones and mailbox. The street runs along x at zs; side
; is 1 for the lots north of it (their fronts look south, -z) and -1 for those south of it.
Const LOT_W# = 18, LOT_D# = 28, STREET_HALF# = 8.5
Function TnLot(lx#, zs#, side)
	edge# = zs + side * STREET_HALF
	nW = JourneyRndInt(6, 8) : nD = JourneyRndInt(6, 7)
	stories = 1
	If BenchRnd(0, 1) < 0.45 Then stories = 2
	colour = JourneyRndInt(0, SIDING_COLOURS - 2)
	roof = JourneyRndInt(0, ROOF_COLOURS - 1)
	W# = nW * PANEL_W : D# = nD * PANEL_W + 2 * WALL_T
	hx# = lx - 1.5 : hz# = edge + side * (6 + D / 2)
	yaw# = 0
	If side < 0 Then yaw = 180
	flags = HF_WINDOWS + HF_DOOR + HF_FURNITURE + HF_PORCH
	If BenchRnd(0, 1) < 0.6 Then flags = flags + HF_CHIMNEY
	BuildHouse hx, hz, yaw, nW, nD, stories, STORY_H, colour, roof, flags
	; Drive and walk.
	TnSlab lx + 4.8, TnMin#(edge, edge + side * 16), lx + 8.2, TnMax#(edge, edge + side * 16), 0.015, GB_ROOF, 170, 168, 160
	TnSlab hx - 0.7, TnMin#(edge, edge + side * 4), hx + 0.7, TnMax#(edge, edge + side * 4), 0.016, GB_ROOF, 180, 178, 170
	If BenchRnd(0, 1) < 0.8 Then TnCar lx + 6.5, edge + side * BenchRnd(4, 9), yaw + JourneyRndInt(0, 1) * 180, JourneyRndInt(0, CAR_COLOURS - 1)
	; Gravel along the drive.
	For k = 1 To 30
		TnStone lx + BenchRnd(4.9, 8.1), 0.02, edge + side * BenchRnd(10, 16), BenchRnd(0.04, 0.08), TplPebble
	Next
	; A picket fence along the front, leaving the walk and the drive open.
	If BenchRnd(0, 1) < 0.6 Then
		TnFence lx - LOT_W / 2 + 0.1, edge + side * 0.4, 0, 2, False
		TnFence hx + 1.0, edge + side * 0.4, 0, 1, False
	EndIf
	; A privacy fence on the left side of the yard (from behind the house) and along the back.
	back# = edge + side * (LOT_D - 0.3)
	start# = hz + side * (D / 2 + 1)
	count = Int(Floor(Abs(back - start) / 2.5))
	If side > 0 Then TnFence lx - LOT_W / 2 + 0.15, start, 90, count, True Else TnFence lx - LOT_W / 2 + 0.15, start, -90, count, True
	TnFence lx - LOT_W / 2 + 0.3, back, 0, 7, True
	; A shed in the back yard.
	If BenchRnd(0, 1) < 0.5 Then BuildHouse lx - 4.5, edge + side * (LOT_D - 3.5), yaw, 2, 2, 1, 2.2, SIDING_COLOURS - 1, JourneyRndInt(0, ROOF_COLOURS - 1), HF_DOOR
	; A pile of firewood: logs across, three layers.
	px# = lx + 5 : pz# = edge + side * (LOT_D - 3)
	For layer = 0 To 2
		For k = 0 To 3 - layer
			PRoll = 90
			Piece 5, TplLog, px + (k - (3 - layer) / 2.0) * 0.205, 0.1 + layer * 0.19, pz, 0.1, 0.25, 0, 8, 0.1, 0, PK_LOG
		Next
	Next
	; Trash cans beside the house.
	For k = 0 To 1
		Piece 5, TplCan, hx + W / 2 + 1.0, 0.5, hz + side * (D / 2 - 0.8 - k * 0.7), 0.31, 0.5, 0, 15, 0.6, 0, PK_CAN
	Next
	; A tree in the back yard.
	TnTree lx - BenchRnd(1, 7), edge + side * BenchRnd(LOT_D - 9, LOT_D - 5), BenchRnd(0.8, 1.2)
	; A border of stones along the front of the house.
	For k = 1 To 16
		TnStone hx - W / 2 + BenchRnd(0, W / 2 - 1.5), 0, hz - side * (D / 2 + 0.6), BenchRnd(0.1, 0.18), TplStone
	Next
	; The mailbox at the kerb.
	PYaw = yaw
	Piece 1, TplMailbox, lx + 4, 0.55, zs + side * 4.9, 0.13, 0.55, 0.25, 15, 0.3, THR_MAIL, PK_MAIL
End Function

Function TnMin#(a#, b#)
	If a < b Then Return a
	Return b
End Function

Function TnMax#(a#, b#)
	If a > b Then Return a
	Return b
End Function

; The town: TnStreets streets (4 at scale 1) of TnCols lots (8) on each side, centred on the origin, the farm west of it.
Global TnStreets, TnCols, TnHalfX#, TnHalfZ#
Function TnBuildTown()
	TnStreets = Int(3 * Sqr(TnScale))
	If TnStreets < 1 Then TnStreets = 1
	TnCols = Int(6 * Sqr(TnScale))
	If TnCols < 2 Then TnCols = 2
	TnHalfX = TnCols * LOT_W / 2
	pitchz# = 2 * (LOT_D + STREET_HALF)
	TnHalfZ = TnStreets * pitchz / 2
	lots = TnStreets * TnCols * 2
	TnAlloc lots * 450 + 3000 + Int(900 * TnScale) + Int(TN_FOREST * TnScale), lots * 2 + 8
	If TnWorld <> 0 Then FreePhysicsWorld TnWorld
	; Room for at least 16384 bodies: the world's scratch memory for a step grows with it, and a small world runs out of it (blitzphysics
	; stops the program then).
	cap = TnCap + TnHouseCap + 64
	If cap < 16384 Then cap = 16384
	TnWorld = CreatePhysicsWorld(cap)
	PhysicsRate 60, TnWorld
	PhysicsMaxSteps 64, TnWorld
	PhysicsMaxDelta 2, TnWorld
	PhysicsDeterministic True, TnWorld

	; The ground: the town on terraces stepping down a gentle slope, in rolling hills.
	TnTerrain pitchz

	For st = 0 To TnStreets - 1
		zs# = (st - (TnStreets - 1) / 2.0) * pitchz
		TnGY = TnTerrace(zs)
		TnSlab -TnHalfX - TN_EDGE, zs - 4.5, TnHalfX + TN_EDGE, zs + 4.5, 0.02, GB_ROOF, 70, 72, 76
		TnRoad -TnHalfX - TN_EDGE, -TnHalfX - TN_EDGE - 320, zs
		TnRoad TnHalfX + TN_EDGE, TnHalfX + TN_EDGE + 320, zs
		For q = -1 To 1 Step 2
			TnStaticBox 0, 0.06, zs + q * 6.25, TnHalfX + 10, 0.06, 0.75, 0, 190, 188, 182
			; Lamps and trees along the verge.
			x# = -TnHalfX + 4
			k = 0
			While x < TnHalfX - 2
				If k Mod 2 = 0 Then
					If q < 0 Then TnLamp x, zs + q * 7.7, 0 Else TnLamp x, zs + q * 7.7, 180
				Else
					TnTree x, zs + q * 7.8, BenchRnd(0.7, 1.0)
				EndIf
				x = x + 11 : k = k + 1
			Wend
			For c = 0 To TnCols - 1
				TnLot -TnHalfX + (c + 0.5) * LOT_W, zs, q
				; Cars parked along the street.
				If (c + st + q) Mod 3 = 0 Then TnCar -TnHalfX + (c + 0.3) * LOT_W, zs + q * 3.2, 90 + q * 90 + 90, JourneyRndInt(0, CAR_COLOURS - 1)
			Next
		Next
	Next

	; The farm west of town: a barn, hay bales, a fence along the pasture, a row of trees and the stones of the field.
	fx# = -TnHalfX - 130
	TnGY = TnH(fx, 22)
	BuildHouse fx, 22, 90, 8, 8, 1, 4.5, SIDING_COLOURS - 1, 0, HF_DOOR
	TnFollow = True
	For k = 0 To 15
		PRoll = 90 : PYaw = BenchRnd(0, 360)
		Piece 5, TplBale, fx + 40 + (k Mod 4) * 9 + BenchRnd(-2, 2), 0.75, -30 + (k / 4) * 9 + BenchRnd(-2, 2), 0.75, 0.6, 0, 300, 1.8, 0, PK_BALE
	Next
	TnFence -TnHalfX - 40, -TnHalfZ, 90, Int(Floor(TnHalfZ * 2 / 2.5)), False
	For k = 0 To 9
		TnTree fx - 30 + k * 14, -TnHalfZ - 12 + BenchRnd(-2, 2), BenchRnd(0.9, 1.3)
	Next
	stones = Int(700 * TnScale)
	For k = 1 To stones
		x# = BenchRnd(-TnHalfX - 200, -TnHalfX - 45)
		z# = BenchRnd(-TnHalfZ, TnHalfZ)
		If BenchRnd(0, 1) < 0.3 Then TnStone x, 0, z, BenchRnd(0.15, 0.35), TplStone Else TnStone x, 0, z, BenchRnd(0.05, 0.1), TplPebble
	Next

	; Woods on the hills around: trees in clumps, where the patch noise is high.
	n = Int(TN_FOREST * TnScale)
	tries = n * 40
	While n > 0 And tries > 0
		tries = tries - 1
		x# = BenchRnd(-TnHalfX - 700, TnHalfX + 700)
		z# = BenchRnd(-TnHalfZ - 600, TnHalfZ + 600)
		If TnOutside(x, z) > 25 And TnFarm(x, z) = False Then
			If Sin(x * 0.9 + 20) * Cos(z * 1.1) + 0.6 * Sin((x + z) * 0.45) > 0.75 Then
				TnTree x, z, BenchRnd(0.8, 1.4)
				n = n - 1
			EndIf
		EndIf
	Wend
	TnFollow = False : TnGY = 0
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; The ground. The town sits on terraces, one per street, stepping down a gentle slope towards the south, held by stone retaining
; walls between the back yards; around it rolling hills rise, gently on the farm west of town. TnH is the height of the ground.

Const TN_SLOPE# = 0.035, TN_EDGE# = 12, TN_FOREST = 220, TN_GRID# = 10, TN_EXTENT# = 1300
Global TnPitchZ#

; How far x, z lies outside the town (0 inside).
Function TnOutside#(x#, z#)
	dx# = Abs(x) - (TnHalfX + TN_EDGE)
	dz# = Abs(z) - TnHalfZ
	If dx < 0 Then dx = 0
	If dz < 0 Then dz = 0
	Return Sqr(dx * dx + dz * dz)
End Function

; Whether x, z is on the farm west of town.
Function TnFarm(x#, z#)
	Return x < -TnHalfX - TN_EDGE And x > -TnHalfX - 240 And Abs(z) < TnHalfZ + 30
End Function

; The level of the terrace of the street nearest to z.
Function TnTerrace#(z#)
	st = Int(Floor(z / TnPitchZ + (TnStreets - 1) / 2.0 + 0.5))
	If st < 0 Then st = 0
	If st > TnStreets - 1 Then st = TnStreets - 1
	Return TN_SLOPE * (st - (TnStreets - 1) / 2.0) * TnPitchZ
End Function

Function TnHills#(x#, z#)
	Return 9 * Sin(x * 0.63 + 75) * Cos(z * 0.52) + 5 * Sin(x * 1.32 - z * 0.97 + 40) + 2.2 * Sin(x * 2.9 + z * 2.5)
End Function

Function TnSmooth#(t#)
	If t <= 0 Then Return 0
	If t >= 1 Then Return 1
	Return t * t * (3 - 2 * t)
End Function

; The height of the ground at x, z.
Function TnH#(x#, z#)
	d# = TnOutside(x, z)
	ter# = TnTerrace(z)
	If d <= 0 Then Return ter
	hill# = TN_SLOPE * z + TnHillAmp(x, z, d) * TnHills(x, z)
	Return ter + (hill - ter) * TnSmooth(d / 30.0)
End Function

; How much of the hills there is at x, z, d outside the town: they grow away from it, and stay low over the farm.
Function TnHillAmp#(x#, z#, d#)
	a# = TnSmooth(d / 140.0)
	fx# = x + TnHalfX + 126
	dx# = Abs(fx) - 114 : dz# = Abs(z) - (TnHalfZ + 30)
	If dx < 0 Then dx = 0
	If dz < 0 Then dz = 0
	w# = 1 - TnSmooth(Sqr(dx * dx + dz * dz) / 60.0)
	Return a * (1 - 0.75 * w)
End Function

; The ground without the steps of the terraces, for what moves over it (the cameras, the foot of the funnel).
Function TnHSoft#(x#, z#)
	d# = TnOutside(x, z)
	Return TN_SLOPE * z + TnHillAmp(x, z, d) * TnHills(x, z) * TnSmooth(d / 30.0)
End Function

; The terrain: grass in chunks of a grid, each a static mesh body; the terraces of the town with their retaining walls.
Function TnTerrain(pitchz#)
	TnPitchZ = pitchz
	tx# = TnHalfX + TN_EDGE
	cells = Int(TN_EXTENT * 2 / TN_GRID)
	chunk = 26
	For cz = 0 To cells - 1 Step chunk
		For cx = 0 To cells - 1 Step chunk
			m = CreateMesh(JourneyScene)
			sf = CreateSurface(m)
			For j = cz To cz + chunk - 1
				For i = cx To cx + chunk - 1
					If i < cells And j < cells Then
						x0# = -TN_EXTENT + i * TN_GRID : z0# = -TN_EXTENT + j * TN_GRID
						x1# = x0 + TN_GRID : z1# = z0 + TN_GRID
						; Cells wholly in the town are left out: the terraces are there.
						inside = Abs(x0) < tx And Abs(x1) < tx And Abs(z0) < TnHalfZ And Abs(z1) < TnHalfZ
						If inside = False Then
							v = TnGroundVert(sf, x0, z0, tx)
							TnGroundVert sf, x0, z1, tx
							TnGroundVert sf, x1, z1, tx
							TnGroundVert sf, x1, z0, tx
							AddTriangle sf, v, v + 1, v + 2
							AddTriangle sf, v, v + 2, v + 3
						EndIf
					EndIf
				Next
			Next
			If CountVertices(sf) > 0 Then
				JourneyMaterialApply m, TEX_GRASS, 128, 1, 1
				EntityColor m, 120, 150, 100
				body = CreatePhysicsBodyFromEntity(m, 1, 5, TnWorld)
				EntityParent body, JourneyScene, True
			Else
				FreeEntity m
			EndIf
		Next
	Next
	; The terraces: a grass top and a body each, and a stone wall down to the next one.
	GBegin JourneyScene
	GUse GB_PLAIN
	GUV = 2
	GCol 128, 126, 120
	For st = 0 To TnStreets - 1
		zs# = (st - (TnStreets - 1) / 2.0) * pitchz
		lv# = TnTerrace(zs)
		z0# = zs - pitchz / 2 : z1# = zs + pitchz / 2
		top = CreateMesh(JourneyScene)
		sf = CreateSurface(top)
		v = TnGroundAdd(sf, -tx, lv, z0)
		TnGroundAdd sf, -tx, lv, z1
		TnGroundAdd sf, tx, lv, z1
		TnGroundAdd sf, tx, lv, z0
		AddTriangle sf, v, v + 1, v + 2
		AddTriangle sf, v, v + 2, v + 3
		JourneyMaterialApply top, TEX_GRASS, 128, 1, 1
		EntityColor top, 120, 150, 100
		body = CreatePhysicsBody(1, 1, tx, 4, pitchz / 2, JourneyScene, TnWorld)
		PositionEntity body, 0, lv - 4, zs
		; The wall to the lower terrace south of it (its face looks south, -z), with a coping on top.
		If st > 0 Then
			lo# = TnTerrace(zs - pitchz)
			GQuad -tx, lo, z0, -tx, lv, z0, tx, lv, z0, tx, lo, z0
			GBox -tx, lv, z0 - 0.15, tx, lv + 0.25, z0 + 0.35
		EndIf
	Next
End Function

Function TnGroundVert(sf, x#, z#, tx#)
	y# = TnH(x, z)
	; Under the terraces where a cell reaches into the town.
	If Abs(x) < tx And Abs(z) < TnHalfZ Then y = y - 0.1
	Return TnGroundAdd(sf, x, y, z)
End Function

; A grass vertex at x, y, z, textured in world units (6 m per repeat), its normal from the slope of the ground.
Function TnGroundAdd(sf, x#, y#, z#)
	v = AddVertex(sf, x, y, z, x / 6.0, z / 6.0)
	nx# = TnH(x - 2, z) - TnH(x + 2, z) : nz# = TnH(x, z - 2) - TnH(x, z + 2)
	l# = Sqr(nx * nx + 16 + nz * nz)
	VertexNormal sf, v, nx / l, 4 / l, nz / l
	Return v
End Function

; A country road along x from x0 to x1 at z, following the ground.
Function TnRoad(x0#, x1#, z#)
	GBegin JourneyScene
	GUse GB_ROOF
	GUV = 4
	GCol 70, 72, 76
	dir# = 1
	If x1 < x0 Then dir = -1
	x# = x0
	While (x1 - x) * dir > 0
		xn# = x + dir * TN_GRID
		a# = x : b# = xn
		If b < a Then a = xn : b = x
		GQuad a, TnH(a, z - 4.5) + 0.12, z - 4.5, a, TnH(a, z + 4.5) + 0.12, z + 4.5, b, TnH(b, z + 4.5) + 0.12, z + 4.5, b, TnH(b, z - 4.5) + 0.12, z - 4.5
		x = xn
	Wend
End Function
