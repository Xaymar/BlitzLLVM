; The world of the space journey (space.bb): one world for the whole journey, made once, that streams what is near in and out as the
; journey goes on. Three layers are drawn on top of each other in one RenderWorld, each by its own camera that turns with the player's:
;
;   galaxy   the stars of the galaxy, simulated (space_galaxy.bi); far below the rest (SP_GAL_Y), drawn first, clears the frame
;   system   the sun, the planets, their moons and the asteroid belt on their orbits (space_system.bi); 1 unit is 100 km, far above
;            the rest (SP_SYS_Y), drawn second over the galaxy (clears only the depth)
;   local    the ship, the battle, the station, the ground, the city: 1 unit is 1 m, around the origin, drawn last
;
; A camera only reaches as far as its own layer, so none of them draws what another layer has. In the atmosphere the sky turns opaque
; and the two far layers are switched off. A cube map camera renders one face of the reflections on the player's ship per frame.

Const SP_SYS_Y# = 150000.0
Const SP_GAL_Y# = -150000.0
Const SP_KM# = 100000.0              ; metres per unit of the system layer

Global sp_sysok = True
Global sp_world, sp_cam, sp_gcam, sp_scam, sp_sys, sp_gal, sp_light
Global sp_ship, sp_hull, sp_flame.JourneyPs, sp_cubecam, sp_cubetex, sp_cubeface, sp_cubes
Global sp_hullshown, sp_sky, sp_skyr, sp_skyg, sp_skyb
Global SpSX#, SpSY#, SpSZ#            ; the ship in the system layer (units of 100 km from the sun)
Global SpT#                          ; the time of the journey: segment - 1 + u (0 to 7)
Global SpSeg, SpFrame
Global SpSpeed#, SpLastX#, SpLastY#, SpLastZ#
Global sp_hum, sp_shot, sp_boom, sp_wind, sp_humch, sp_windch, sp_windfx

; ---------------------------------------------------------------------------------------------------------------------------------
; Models made in code: the ships are boxes, cylinders, cones and spheres merged into one surface each, coloured by their vertices.

; Adds every triangle of the meshes of src to surf, moved by the place of src, in colour r, g, b; frees src.
Function SpMerge(surf, src, r, g, b)
	For s = 1 To CountSurfaces(src)
		from = GetSurface(src, s)
		base = CountVertices(surf)
		For v = 0 To CountVertices(from) - 1
			TFormPoint VertexX(from, v), VertexY(from, v), VertexZ(from, v), src, 0
			x# = TFormedX() : y# = TFormedY() : z# = TFormedZ()
			TFormNormal VertexNX(from, v), VertexNY(from, v), VertexNZ(from, v), src, 0
			k = AddVertex(surf, x, y, z, VertexU(from, v), VertexV(from, v))
			VertexNormal surf, k, TFormedX(), TFormedY(), TFormedZ()
			VertexColor surf, k, r, g, b
		Next
		For t = 0 To CountTriangles(from) - 1
			AddTriangle surf, base + TriangleVertex(from, t, 0), base + TriangleVertex(from, t, 1), base + TriangleVertex(from, t, 2)
		Next
	Next
	FreeEntity src
End Function

; A part: kind 0 box, 1 cylinder, 2 cone, 3 sphere (segs sides), w x h x d (full size), at x, y, z turned pitch, yaw, roll.
Function SpPart(surf, kind, segs, x#, y#, z#, w#, h#, d#, pitch#, yaw#, roll#, r, g, b)
	Select kind
		Case 0 : p = CreateCube()
		Case 1 : p = CreateCylinder(segs)
		Case 2 : p = CreateCone(segs)
		Default : p = CreateSphere(segs)
	End Select
	ScaleEntity p, w / 2, h / 2, d / 2
	RotateEntity p, pitch, yaw, roll
	PositionEntity p, x, y, z
	SpMerge surf, p, r, g, b
End Function

; The texture of hulls: grey panels with seams, some darker, some lit windows.
Function SpPanelTexture(size)
	tex = CreateTexture(size, size, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	cell = size / 8
	For y = 0 To size - 1
		For x = 0 To size - 1
			n# = JourneyFractal(x * 0.05, y * 0.05, 3)
			px = x / cell : py = y / (cell / 2)
			shade# = 0.75 + ((px * 7 + py * 13) Mod 5) * 0.06
			c# = (150 + n * 50) * shade
			If (x Mod cell) = 0 Or (y Mod (cell / 2)) = 0 Then c = c * 0.55
			r# = c : g# = c : b# = c * 1.05
			If ((x / 2) Mod 6) = 2 And ((y / 3) Mod 9) = 4 And ((px + py) Mod 3) = 0 Then r = 255 : g = 220 : b = 150
			WritePixelFast x, y, JourneyRGB(r, g, b), buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

Const SP_FIGHTER = 0, SP_FRIGATE = 1, SP_CAPITAL = 2, SP_FREIGHTER = 3

; A ship model (hidden, to be copied): kind, level of detail (0 the finest), the colour of the faction. Fighters are 12 m long,
; frigates 70 m, capital ships 420 m, freighters 90 m. The number of greebles of the big ones grows with the detail.
Function SpShipModel(kind, lod, r, g, b, panel)
	m = CreateMesh(JourneyScene)
	s = CreateSurface(m)
	If lod = 0 Then segs = 14 Else segs = 5
	Select kind
		Case SP_FIGHTER
			SpPart s, 1, segs, 0, 0, 0, 1.8, 7, 1.6, 90, 0, 0, 170, 170, 180
			SpPart s, 2, segs, 0, 0, 5.2, 1.8, 3.4, 1.6, 90, 0, 0, r, g, b
			SpPart s, 3, segs, 0, 0.8, 1.8, 1.1, 0.9, 2.4, 0, 0, 0, 40, 60, 90
			SpPart s, 0, 0, 3.2, -0.2, -1.2, 5.2, 0.2, 2.6, 0, -18, 0, r, g, b
			SpPart s, 0, 0, -3.2, -0.2, -1.2, 5.2, 0.2, 2.6, 0, 18, 0, r, g, b
			SpPart s, 0, 0, 0, 1.2, -2.6, 0.2, 2.0, 2.2, 0, 0, 0, 150, 150, 160
			For e = -1 To 1 Step 2
				SpPart s, 1, segs, e * 1.4, -0.2, -3.6, 1.0, 2.4, 1.0, 90, 0, 0, 120, 120, 130
				SpPart s, 1, segs, e * 1.4, -0.2, -4.9, 0.8, 0.3, 0.8, 90, 0, 0, 255, 160, 90
				If lod = 0 Then SpPart s, 1, 6, e * 5.4, -0.2, -0.4, 0.25, 3.0, 0.25, 90, 0, 0, 90, 90, 100
			Next
		Case SP_FRIGATE
			SpPart s, 0, 0, 0, 0, 0, 10, 7, 60, 0, 0, 0, 160, 160, 170
			SpPart s, 0, 0, 0, 0, 33, 8, 5, 10, 20, 0, 0, r, g, b
			SpPart s, 0, 0, 0, 5, -8, 5, 4, 14, 0, 0, 0, 140, 140, 150
			SpPart s, 0, 0, 0, 0, -32, 12, 8, 6, 0, 0, 0, 120, 120, 130
			For e = 0 To 3
				SpPart s, 1, segs, -3 + (e And 1) * 6, -2 + (e / 2) * 4, -35.5, 3, 2, 3, 90, 0, 0, 255, 170, 90
			Next
			For e = 0 To 3
				SpPart s, 3, segs, 0, 3.8 + (e And 1) * -7.6, 14 - (e / 2) * 18, 2.6, 1.6, 2.6, 0, 0, 0, r, g, b
				SpPart s, 1, segs, 0, 4.2 + (e And 1) * -8.4, 16 - (e / 2) * 18, 0.4, 4, 0.4, 90, 0, 0, 90, 90, 100
			Next
			greebles = 40
			If lod > 0 Then greebles = 6
			For e = 1 To greebles
				gx# = BenchRnd(-5, 5) : gz# = BenchRnd(-28, 28)
				SpPart s, 0, 0, gx, 3.5 + BenchRnd(0, 0.6), gz, BenchRnd(0.5, 2.5), BenchRnd(0.3, 1.2), BenchRnd(0.5, 4), 0, 0, 0, 130, 130, 140
			Next
		Case SP_CAPITAL
			SpPart s, 0, 0, 0, 0, 0, 60, 40, 300, 0, 0, 0, 150, 150, 160
			SpPart s, 0, 0, 0, -4, 175, 44, 26, 60, 0, 0, 0, r, g, b
			SpPart s, 0, 0, 0, -8, 215, 26, 14, 30, 12, 0, 0, r, g, b
			SpPart s, 0, 0, 0, 34, -60, 26, 30, 50, 0, 0, 0, 140, 140, 150
			SpPart s, 0, 0, 0, 52, -64, 34, 8, 20, 0, 0, 0, 120, 120, 130
			SpPart s, 0, 0, 0, 0, -165, 80, 50, 30, 0, 0, 0, 120, 120, 130
			For e = 0 To 5
				SpPart s, 1, segs, -25 + (e Mod 3) * 25, -12 + (e / 3) * 24, -182, 16, 6, 16, 90, 0, 0, 255, 170, 90
			Next
			For e = -1 To 1 Step 2
				SpPart s, 0, 0, e * 40, 0, 20, 20, 18, 180, 0, 0, 0, 140, 140, 150
			Next
			greebles = Int(400 * JourneyDetail)
			If lod > 0 Then greebles = greebles / 10
			For e = 1 To greebles
				Select e Mod 3
					Case 0 : gx# = BenchRnd(-28, 28) : gy# = 20 + BenchRnd(0, 3) : gz# = BenchRnd(-145, 145)
					Case 1 : gx# = 30 + BenchRnd(0, 3) : gy# = BenchRnd(-18, 18) : gz# = BenchRnd(-145, 145)
					Default : gx# = -30 - BenchRnd(0, 3) : gy# = BenchRnd(-18, 18) : gz# = BenchRnd(-145, 145)
				End Select
				k = JourneyRndInt(0, 4)
				If k = 4 Then
					SpPart s, 1, 6, gx, gy, gz, BenchRnd(1, 4), BenchRnd(2, 8), BenchRnd(1, 4), 0, 0, 0, 120, 120, 130
				Else
					SpPart s, 0, 0, gx, gy, gz, BenchRnd(1, 8), BenchRnd(1, 5), BenchRnd(2, 14), 0, 0, 0, 110 + k * 15, 110 + k * 15, 120 + k * 15
				EndIf
			Next
			For e = 0 To 7
				SpPart s, 3, segs, -15 + (e And 1) * 30, 22, 120 - (e / 2) * 60, 9, 6, 9, 0, 0, 0, r, g, b
				SpPart s, 1, segs, -15 + (e And 1) * 30, 25, 126 - (e / 2) * 60, 1.4, 14, 1.4, 90, 0, 0, 90, 90, 100
			Next
		Case SP_FREIGHTER
			SpPart s, 0, 0, 0, 0, 30, 10, 10, 20, 0, 0, 0, r, g, b
			SpPart s, 1, segs, 0, 0, -10, 4, 70, 4, 90, 0, 0, 140, 140, 150
			For e = 0 To 7
				SpPart s, 0, 0, -6 + (e And 1) * 12, 0, 18 - (e / 2) * 14, 9, 9, 12, 0, 0, 0, 120 + e * 12, 100 + e * 8, 80
			Next
			SpPart s, 1, segs, 0, 0, -47, 8, 6, 8, 90, 0, 0, 255, 170, 90
	End Select
	EntityTexture m, panel
	EntityFX m, 2
	HideEntity m
	Return m
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; The world.

Function SpaceWorldCreate()
	sp_world = True
	SpSeg = 0
	; The local camera: the one the post-processing and the HUD belong to.
	sp_cam = CreateCamera()
	CameraRange sp_cam, 0.5, 30000
	CameraClsMode sp_cam, False, True
	EntityOrder sp_cam, 10
	JourneyListener sp_cam
	UiAttach sp_cam
	sp_gcam = CreateCamera()
	CameraRange sp_gcam, 1, 30000
	CameraClsColor sp_gcam, 0, 0, 0
	EntityOrder sp_gcam, 30
	sp_scam = CreateCamera()
	CameraRange sp_scam, 0.01, 40000
	CameraClsMode sp_scam, False, True
	EntityOrder sp_scam, 20
	sp_gal = CreatePivot(JourneyScene)
	PositionEntity sp_gal, 0, SP_GAL_Y, 0
	sp_sys = CreatePivot(JourneyScene)
	PositionEntity sp_sys, 0, SP_SYS_Y, 0
	sp_light = CreateLight(1, JourneyScene)
	AmbientLight 30, 30, 40

	JourneyLoading "Simulating the galaxy...", 0.1
	GalaxyCreate()
	JourneyLoading "Placing the planets...", 0.3
	SystemCreate()
	JourneyLoading "Building the ships...", 0.5
	ShipCreate()
	BattleCreate()
	JourneyLoading "Surveying the ground...", 0.7
	TerrainCreate()
	JourneyLoading "Planning the city...", 0.85
	CityCreate()

	sp_hum = JourneyLoadSound(JOURNEY_HUM$, True)
	sp_shot = JourneyLoadSound(JOURNEY_DRIP$, False)
	sp_boom = JourneyLoadSound(JOURNEY_STEP$, False)
	sp_wind = JourneyLoadSound(JOURNEY_STREAM$, True)
	sp_humch = JourneyEmit(sp_hum, sp_ship)
	SpaceItems()
	PlayerReset()
	GameGive ITEM_LASER, 1 : GameEquip GameFind(ITEM_LASER)
	GameGive ITEM_PLATING, 1 : GameEquip GameFind(ITEM_PLATING)
	GameGive ITEM_REPAIR, 3
	GameGive ITEM_CELL, 2
	Delete Each GameNote
	GameLevelUp = 0

	; Post-processing: bloom and god rays from the sun, a little depth of field. The far layers and the cube map camera draw with the
	; local one and are switched off with it for the post cameras.
	JourneySunLight = sp_light
	JourneyPostCreate sp_cam, 0.7, 0.6, 0.3
	JourneyPostLayer sp_gcam
	JourneyPostLayer sp_scam
	JourneyPostLayer sp_cubecam
End Function

; Moves the far layers' cameras with the local one: the same turn, their own places.
Function SpLayers(galx#, galy#, galz#)
	pitch# = EntityPitch(sp_cam, True) : yaw# = EntityYaw(sp_cam, True) : roll# = EntityRoll(sp_cam, True)
	RotateEntity sp_scam, pitch, yaw, roll
	PositionEntity sp_scam, SpSX, SP_SYS_Y + SpSY, SpSZ
	RotateEntity sp_gcam, pitch, yaw, roll
	PositionEntity sp_gcam, galx, SP_GAL_Y + galy, galz
	; The sun shines from the sun towards the ship.
	If SpSX * SpSX + SpSY * SpSY + SpSZ * SpSZ > 0.0001 Then AlignToVector sp_light, SpSX, SpSY, SpSZ, 3
End Function

; The sky: the colour the frame is cleared to and the fog, from space (black, a = 0) to the sky of the planet (a = 1). Past 0.97 the
; far layers are hidden by it and switched off; the local camera clears the frame then.
Function SpSky(a#, fognear#, fogfar#)
	sp_skyr = 6 + 104 * a : sp_skyg = 8 + 147 * a : sp_skyb = 14 + 196 * a
	CameraClsColor sp_gcam, sp_skyr, sp_skyg, sp_skyb
	CameraClsColor sp_cam, sp_skyr, sp_skyg, sp_skyb
	If a > 0.01 Then
		CameraFogMode sp_cam, 1
		CameraFogColor sp_cam, sp_skyr, sp_skyg, sp_skyb
		CameraFogRange sp_cam, fognear, fogfar
	Else
		CameraFogMode sp_cam, 0
	EndIf
	far = a < 0.97
	JourneyLayerMode sp_gcam, far
	JourneyLayerMode sp_scam, far And sp_sysok
	If far <> sp_sky Then
		CameraClsMode sp_cam, far = False, True
		sp_sky = far
	EndIf
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; The player's ship: a fighter with a reflection (a cube map, one face rendered per frame), the flame of its engines, and the camera
; that follows it.

Function ShipCreate()
	panel = SpPanelTexture(256)
	sp_ship = CreatePivot(JourneyScene)
	sp_hull = SpShipModel(SP_FIGHTER, 0, 60, 120, 220, panel)
	EntityParent sp_hull, sp_ship, False
	ShowEntity sp_hull
	sp_hullshown = True
	EntityShininess sp_hull, 0.6
	sp_cubetex = CreateTexture(128, 128, 1 + 128 + 256 + 4096)
	TextureBlend sp_cubetex, 3
	SetCubeMode sp_cubetex, 1
	EntityTexture sp_hull, sp_cubetex, 0, 1
	sp_cubecam = CreateCamera()
	CameraRange sp_cubecam, 1, 8000
	CameraViewport sp_cubecam, 0, 0, 128, 128
	CameraClsColor sp_cubecam, 0, 0, 0
	EntityOrder sp_cubecam, 40
	SetCameraBuffer sp_cubecam, TextureBuffer(sp_cubetex)
	sp_flame = JourneyPsCreate(Int(600 * JourneyDetail) + 60, JourneyTexture(TEX_PARTICLE, 32), 3, 20, 0.5, 0.06, 0, 120, 170, 255)
	sp_cubeface = 0 : sp_cubes = 0
	SpLastX = 0 : SpLastY = 0 : SpLastZ = 0
End Function

; One face of the cube map per frame, from the middle of the ship.
Function ShipCube()
	SetCubeFace sp_cubetex, sp_cubeface
	PositionEntity sp_cubecam, EntityX(sp_ship, True), EntityY(sp_ship, True), EntityZ(sp_ship, True)
	Select sp_cubeface
		Case 0 : RotateEntity sp_cubecam, 0, 90, 0
		Case 1 : RotateEntity sp_cubecam, 0, 0, 0
		Case 2 : RotateEntity sp_cubecam, 0, -90, 0
		Case 3 : RotateEntity sp_cubecam, 0, 180, 0
		Case 4 : RotateEntity sp_cubecam, -90, 0, 0
		Default : RotateEntity sp_cubecam, 90, 0, 0
	End Select
	sp_cubeface = (sp_cubeface + 1) Mod 6
	sp_cubes = sp_cubes + 1
End Function

; Every frame after the script placed the ship: its speed, the flame, the reflection, the engine's sound.
Function ShipUpdate(thrust#)
	x# = EntityX(sp_ship, True) : y# = EntityY(sp_ship, True) : z# = EntityZ(sp_ship, True)
	SpSpeed = Sqr((x - SpLastX) * (x - SpLastX) + (y - SpLastY) * (y - SpLastY) + (z - SpLastZ) * (z - SpLastZ))
	SpLastX = x : SpLastY = y : SpLastZ = z
	If thrust > 0 And sp_hullshown Then
		For e = -1 To 1 Step 2
			TFormPoint e * 1.4, -0.2, -5.4, sp_ship, 0
			JourneyPsEmit sp_flame, 1 + Int(thrust * 2), TFormedX(), TFormedY(), TFormedZ(), 0.04, 0
		Next
	EndIf
	JourneyPsUpdate sp_flame, sp_cam
	ShipCube()
	If sp_humch <> 0 Then ChannelPitch sp_humch, 22050 * (0.8 + thrust * 0.6)
End Function

; The chase camera: behind and above the ship, looking past it, rolling with it; shake shakes it.
Function ShipChase(back#, up#, shake#)
	TFormPoint 0, up, -back, sp_ship, 0
	PositionEntity sp_cam, TFormedX() + BenchRnd(-shake, shake), TFormedY() + BenchRnd(-shake, shake), TFormedZ() + BenchRnd(-shake, shake)
	TFormPoint 0, up * 0.4, 40, sp_ship, 0
	PointEntity sp_cam, sp_ship
	tx# = TFormedX() : ty# = TFormedY() : tz# = TFormedZ()
	dx# = tx - EntityX(sp_cam) : dy# = ty - EntityY(sp_cam) : dz# = tz - EntityZ(sp_cam)
	RotateEntity sp_cam, -ATan2(dy, Sqr(dx * dx + dz * dz)), -ATan2(dx, dz), EntityRoll(sp_ship, True) * 0.6
End Function

; Points the ship along dx, dy, dz, banking with the turn (bank degrees).
Function ShipFace(dx#, dy#, dz#, bank#)
	RotateEntity sp_ship, -ATan2(dy, Sqr(dx * dx + dz * dz)), -ATan2(dx, dz), bank
End Function
