; The world of the space journey (space.bb): one world for the whole journey, made once, that streams what is near in and out as the
; journey goes on. Layers are drawn on top of each other in one RenderWorld, each by its own camera that turns with the player's. As
; Blitz3D games do it (and the 3D skybox of the Source engine), every far layer is a view of the world at another scale: a scaled-down
; copy in an area of its own, far enough from the others that no camera reaches into another's area:
;
;   galaxy   the stars of the galaxy, simulated (space_galaxy.bi), and the sky beyond it; drawn first, clears the frame
;   system   the sun, the planets, their moons and the asteroid belt on their orbits (space_system.bi); 1 unit is 100 km, drawn
;            second over the galaxy (clears only the depth)
;   orbit    Arden up close (space_orbit.bi): 1 unit is 1 km, drawn third, while the ship is near it
;   local    the ship, the battle, the station, the ground, the city: 1 unit is 1 m, drawn last, around the origin (sectors,
;            SpSector), reaching no farther than the sky distance SP_SKYDIST; the HUD has its own camera in its own area
;
; The far layers' units above are their own; in the world each is scaled down by SP_GALS, SP_SYSS, SP_ORBS (its camera's range
; with it), so that the areas can be near the origin, where floats are precise. The far layers turn with the frame of
; the journey (SpSetFrame): the local layer flies along its own axes, and the frame turns the universe so that where the ship flies
; there is where it goes. Over Arden the frame is the planet's own (the local layer is the ground below, its y the height over the
; north pole). In the atmosphere the sky turns opaque and the far layers are switched off. A cube map camera renders one face of
; the reflections on the player's ship per frame.

; The parts left out with space.py --hide (BENCH_HIDE, ",smog,trees,"), to find what a hitch is.
Global SpHideList$ = Lower$(GetEnv$("BENCH_HIDE"))
Function SpHidden(part$)
	Return Instr(SpHideList, "," + part + ",") > 0
End Function

Const SP_DEPTH# = 16384.0             ; the far plane of a camera over its near plane (SpRange)
Const SP_SKYDIST# = 60000.0          ; how far the local camera reaches at most (m)
; The far layers' areas and scales: each camera reaches at most (from its area's middle) galaxy 4 km, system 7 km, orbit 45 km
; (while it is on: up to 300,000 km from Arden), the local camera 110 km (50 km of sectors and the sky distance), the UI's 1.1 km.
Const SP_GALS# = 0.1, SP_SYSS# = 0.1, SP_ORBS# = 0.1
Const SP_GALAX# = 0.0, SP_GALAY# = 150000.0, SP_GALAZ# = 0.0
Const SP_SYSAX# = 150000.0, SP_SYSAY# = 150000.0, SP_SYSAZ# = 0.0
Const SP_ORBAX# = -150000.0, SP_ORBAY# = 150000.0, SP_ORBAZ# = 0.0
Const SP_KM# = 100000.0              ; metres per unit of the system layer
Const SP_ARDENR# = 6400.0            ; the radius of Arden in km (64 units of the system layer)

Global sp_sysok = True
Global sp_syspre, sp_orbpre             ; a layer drawn ahead (into one pixel) before it shows, so its first frame costs nothing extra
Global sp_world, sp_cam, sp_gcam, sp_scam, sp_ocam, sp_sys, sp_gal, sp_orb, sp_sysa, sp_gala, sp_orba, sp_light, sp_orbok
Global SpFP#, SpFY#                  ; the frame of the journey: pitch and yaw that turn the local layer's +z into the system's
Global SpPole, SpQX#, SpQY#, SpQZ#    ; over Arden (SpPole): the ship in the planet's frame, metres over the north pole
Global sp_ship, sp_hull, sp_flame.JourneyPs, sp_cubecam, sp_cubetex, sp_cubeface, sp_cubes
Global sp_hullshown, sp_sky, sp_skyr, sp_skyg, sp_skyb, sp_dome, sp_domeframe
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
	SpRange sp_cam, 30000
	CameraClsMode sp_cam, False, True
	EntityOrder sp_cam, 10
	JourneyListener sp_cam
	UiAttach sp_cam
	sp_gcam = CreateCamera()
	SpRange sp_gcam, 30000 * SP_GALS
	CameraClsColor sp_gcam, 0, 0, 0
	EntityOrder sp_gcam, 30
	sp_scam = CreateCamera()
	SpRange sp_scam, 40000 * SP_SYSS
	CameraClsMode sp_scam, False, True
	EntityOrder sp_scam, 20
	sp_ocam = CreateCamera()
	SpRange sp_ocam, 150000 * SP_ORBS
	CameraClsMode sp_ocam, False, True
	EntityOrder sp_ocam, 15
	; Each far layer hangs from two pivots in its area, scaled down: the frame's pitch and yaw, undone (the world turns the other way
	; than the ship's frame). They hang from JourneyFree, which the sectors do not move.
	sp_gala = CreatePivot(JourneyFree)
	PositionEntity sp_gala, SP_GALAX, SP_GALAY, SP_GALAZ
	ScaleEntity sp_gala, SP_GALS, SP_GALS, SP_GALS
	sp_gal = CreatePivot(sp_gala)
	sp_sysa = CreatePivot(JourneyFree)
	PositionEntity sp_sysa, SP_SYSAX, SP_SYSAY, SP_SYSAZ
	ScaleEntity sp_sysa, SP_SYSS, SP_SYSS, SP_SYSS
	sp_sys = CreatePivot(sp_sysa)
	sp_orba = CreatePivot(JourneyFree)
	PositionEntity sp_orba, SP_ORBAX, SP_ORBAY, SP_ORBAZ
	ScaleEntity sp_orba, SP_ORBS, SP_ORBS, SP_ORBS
	sp_orb = CreatePivot(sp_orba)
	sp_light = CreateLight(1, JourneyFree)
	AmbientLight 30, 30, 40

	JourneyLoading "Simulating the galaxy...", 0.1
	GalaxyCreate()
	JourneyLoading "Placing the planets...", 0.3
	SystemCreate()
	OrbitCreate()
	JourneyLoading "Building the ships...", 0.5
	ShipCreate()
	SpWarmCreate()
	SpDomeCreate()
	TrailsCreate()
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
	JourneyPostLayer sp_ocam
	JourneyPostLayer sp_cubecam
	JourneyPostLayer sp_warmcam
End Function

; Sets the frame of the journey: the system's direction that the local layer's +z is (pitch, yaw as RotateEntity takes them).
Function SpSetFrame(pitch#, yaw#)
	SpFP = pitch : SpFY = yaw
	RotateEntity sp_gala, -pitch, 0, 0 : RotateEntity sp_gal, 0, -yaw, 0
	RotateEntity sp_sysa, -pitch, 0, 0 : RotateEntity sp_sys, 0, -yaw, 0
	RotateEntity sp_orba, -pitch, 0, 0 : RotateEntity sp_orb, 0, -yaw, 0
End Function

; The frame that turns +z into dx, dy, dz.
Function SpFrameTo(dx#, dy#, dz#)
	SpSetFrame -ATan2(dy, Sqr(dx * dx + dz * dz)), -ATan2(dx, dz)
End Function

; The frame between two (t 0 to 1), the shorter way round.
Function SpFrameLerp(p0#, y0#, p1#, y1#, t#)
	d# = y1 - y0
	d = d - Floor((d + 180) / 360) * 360
	SpSetFrame p0 + (p1 - p0) * t, y0 + d * t
End Function

; Moves the far layers' cameras with the local one: the same turn, their own places (galaxy and system in their own units, through the
; turned pivots). The orbit layer is where the ship is from Arden: from the pole frame over the planet, from the system layer farther out.
Function SpLayers(galx#, galy#, galz#)
	pitch# = EntityPitch(sp_cam, True) : yaw# = EntityYaw(sp_cam, True) : roll# = EntityRoll(sp_cam, True)
	RotateEntity sp_scam, pitch, yaw, roll
	TFormPoint SpSX, SpSY, SpSZ, sp_sys, 0
	PositionEntity sp_scam, TFormedX(), TFormedY(), TFormedZ()
	RotateEntity sp_gcam, pitch, yaw, roll
	TFormPoint galx, galy, galz, sp_gal, 0
	PositionEntity sp_gcam, TFormedX(), TFormedY(), TFormedZ()
	RotateEntity sp_ocam, pitch, yaw, roll
	If SpPole Then
		TFormPoint SpQX / 1000.0, SP_ARDENR + SpQY / 1000.0, SpQZ / 1000.0, sp_orb, 0
	Else
		SyWhere SY_ARDEN, SpT
		TFormPoint (SpSX - SyKX) * 100.0, (SpSY - SyKY) * 100.0, (SpSZ - SyKZ) * 100.0, sp_orb, 0
	EndIf
	PositionEntity sp_ocam, TFormedX(), TFormedY(), TFormedZ()
	; The sun shines from the sun towards the ship.
	If SpSX * SpSX + SpSY * SpSY + SpSZ * SpSZ > 0.0001 Then
		TFormVector SpSX, SpSY, SpSZ, sp_sys, 0
		AlignToVector sp_light, TFormedX(), TFormedY(), TFormedZ(), 3
	EndIf
End Function

; Sets how far cam sees, with the near plane as far out as the depth buffer of an older card needs it (SP_DEPTH). What is farther away
; belongs to a layer of a smaller scale, what is nearer than a layer's near plane to a layer of a bigger one.
Function SpRange(cam, far#)
	CameraRange cam, far / SP_DEPTH, far
End Function

; The sky: the colour the frame is cleared to and the fog, from space (black, a = 0) to the sky of the planet (a = 1). Past 0.97 the
; far layers are hidden by it and switched off; the local camera clears the frame then.
; A layer camera on the whole screen (shown) or on one pixel (drawn ahead).
Function SpLayerView(cam, shown)
	If shown Then CameraViewport cam, 0, 0, GraphicsWidth(), GraphicsHeight() Else CameraViewport cam, 0, 0, 1, 1
End Function

Function SpSky(a#, fognear#, fogfar#)
	; Dusk: the haze of the horizon.
	sp_skyr = 6 + 184 * a : sp_skyg = 8 + 137 * a : sp_skyb = 14 + 136 * a
	SpDome a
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
	JourneyLayerMode sp_scam, far And (sp_sysok Or sp_syspre)
	JourneyLayerMode sp_ocam, far And (sp_orbok Or sp_orbpre)
	SpLayerView sp_scam, sp_sysok
	SpLayerView sp_ocam, sp_orbok
	If far <> sp_sky Then
		CameraClsMode sp_cam, far = False, True
		sp_sky = far
	EndIf
End Function

; The dome of the sky of Arden around the local camera: drawn first (EntityOrder), unfogged, coloured from the deep blue at the top to
; the glow of the sunset on the sun's side of the horizon; it fades in with the air (a).
Function SpDomeCreate()
	sp_dome = CreateSphere(32, JourneyScene)
	FlipMesh sp_dome
	ScaleEntity sp_dome, 5000, 5000, 5000
	EntityFX sp_dome, 1 + 2 + 8 + 32
	EntityOrder sp_dome, 1
	HideEntity sp_dome
	sp_domeframe = -1000
End Function

Function SpDome(a#)
	If a <= 0.001 Then HideEntity sp_dome : Return
	ShowEntity sp_dome
	EntityAlpha sp_dome, a
	PositionEntity sp_dome, EntityX(sp_cam, True), EntityY(sp_cam, True), EntityZ(sp_cam, True), True
	; The colours follow the sun now and then.
	If Abs(SpFrame - sp_domeframe) < 30 Then Return
	sp_domeframe = SpFrame
	TFormVector 0, 0, -1, sp_light, 0
	sx# = TFormedX() : sy# = TFormedY() : sz# = TFormedZ()
	surf = GetSurface(sp_dome, 1)
	For v = 0 To CountVertices(surf) - 1
		x# = VertexX(surf, v) : y# = VertexY(surf, v) : z# = VertexZ(surf, v)
		l# = Sqr(x * x + y * y + z * z) + 0.0001
		x = x / l : y = y / l : z = z / l
		e# = y
		If e < 0 Then e = 0
		toward# = x * sx + y * sy + z * sz
		If toward < 0 Then toward = 0
		glow# = toward ^ 4 * (1 - e) ^ 2
		r# = 190 + (35 - 190) * e ^ 0.5 + glow * 70
		g# = 145 + (55 - 145) * e ^ 0.5 + glow * 30
		b# = 150 + (115 - 150) * e ^ 0.5 - glow * 40
		If toward > 0.997 Then r = 255 : g = 245 : b = 220
		; Below the horizon it fades out: there is the ground (or the planet of the orbit layer).
		al# = y * 12 + 1
		If al < 0 Then al = 0
		If al > 1 Then al = 1
		VertexColor surf, v, r, g, b, al
	Next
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
	; The reflection is added to the light of the hull first and the panels multiply both after it. The other way round, a bright sky
	; would be added to the finished panels at full strength and wash them out.
	EntityTexture sp_hull, sp_cubetex, 0, 0
	EntityTexture sp_hull, panel, 0, 1
	sp_cubecam = CreateCamera()
	; Starts past the hull (12 m long), so that the ship does not reflect its own wings.
	CameraRange sp_cubecam, 7, 8000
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
	x# = EntityX(sp_ship) : y# = EntityY(sp_ship) : z# = EntityZ(sp_ship)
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
