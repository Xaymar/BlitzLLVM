; RPG segment 4, the sewer: a long vaulted tunnel with a channel of water down the middle. Light falls in through gratings in the
; ceiling: a second camera films the sky above them (clouds moving behind the bars) into a texture every frame, which is put on the
; gratings and on the shafts of light under them (BlitzLLVM renders into the texture, the original renders into the back buffer and
; copies, see journey_*.bi). The water is a 2D wave simulation on the CPU, written into its mesh every frame; walkers wade through it
; and make waves, drips fall into it and splash. The player walks along the ledge to the dungeon door at the end.

Const SE_LENGTH# = 240.0
Const SE_NX = 64                       ; water cells across the channel (6 units)
Const SE_SKYSIZE = 256                      ; size of the sky texture
Global se_camera, se_skycam, se_sky, se_rt, se_water, se_wsurf, se_watertex, se_door
Global se_mist.JourneyPs, se_nz, se_dz#, se_splash.JourneyPs, se_drip, se_step, se_echo
Global se_walkers, se_waves, se_drips, se_passes, se_cells
Dim SeH#(SE_NX, 0), SeOld#(SE_NX, 0), SeDrip(7)
Const SE_MAXSTRIPS = 64
; Scale and detail are multiplied by these, tuned on Areldir (7 Dec 2026, third run: CPU 8.2 ms, GPU 1.9 ms) toward 8 ms each.
; SE_GPU sizes the rubble and the mist over the water (both GPU work: triangles and overdraw).
Const SE_CPU# = 2.6, SE_GPU# = 4.0
; Quads per unit of the ledges' tops and rings per unit of the vault: detail times this (GPU only, triangles).
Const SE_FLOORQ# = 2.0
Dim SeStripSurf(SE_MAXSTRIPS - 1), SeStripRow0(SE_MAXSTRIPS - 1), SeStripRow1(SE_MAXSTRIPS - 1)
Global se_strips, se_rubble, se_ground

Type SewerWalker
	Field ent, z#, speed#, x#, stepped
End Type

; The vault: a half pipe of radius 5.5 over the ledges, inward facing, q rings per unit and 12 * q segments around. The masonry
; bulges and sags a little (none at the ledges and under the gratings, so that both still meet it).
Function SewerVault(tex, q#)
	mesh = CreateMesh()
	surf = CreateSurface(mesh)
	rings = Int(SE_LENGTH * q)
	segs = Int(12 * q)
	If segs < 12 Then segs = 12
	For r = 0 To rings
		z# = r * SE_LENGTH / rings
		gz# = z - 30 : gz = gz - Floor(gz / 45 + 0.5) * 45
		grate# = (Abs(gz) - 1.2) / 1.5
		If grate < 0 Then grate = 0
		If grate > 1 Then grate = 1
		For s = 0 To segs
			a# = s * 180.0 / segs
			amount# = Sin(a)
			If Abs(Cos(a)) * 5.5 < 1.6 Then amount = amount * grate
			rad# = 5.5 - amount * (0.04 * JourneyFractal(a * 0.4, z * 1.1, 3) + 0.22 * JourneyFractal(a * 0.03 + 7, z * 0.08 + 3, 2))
			AddVertex surf, Cos(a) * rad, 0.5 + Sin(a) * rad, z, s * 4.0 / segs, z / 4.0
		Next
	Next
	For r = 0 To rings - 1
		For s = 0 To segs - 1
			v = r * (segs + 1) + s
			AddTriangle surf, v, v + segs + 1, v + 1
			AddTriangle surf, v + 1, v + segs + 1, v + segs + 2
		Next
	Next
	se_ground = se_ground + rings * segs * 2
	UpdateNormals mesh
	JourneyMaterialApply mesh, TEX_BRICK, 128, 1, 1
	Return mesh
End Function

; The height of a ledge's top at distance x from the middle of the tunnel (3 at the channel, 5.5 at the vault): lumpy stone, and
; a bank of muck piled up against the vault. Returns the bank (0 to 1) in se_bank.
Global se_bank#
Function SewerLedgeY#(x#, z#)
	edge# = (x - 3.0) / 0.15
	If edge > 1 Then edge = 1
	d# = 5.5 - x
	se_bank = 0
	If d < 1.0 Then se_bank = (1 - d) * (1 - d)
	Return 0.5 + edge * (0.03 * JourneyFractal(x * 1.4 + 5, z * 1.4, 3) + se_bank * 0.22 * (0.5 + JourneyNoise(x * 1.9, z * 1.9)))
End Function

; The top of the ledge on side (-1 or 1), q quads per unit, with a layer of muck (vertex colours and alpha) over its bank.
Function SewerLedge(side, q#)
	top = CreateMesh() : ts = CreateSurface(top)
	muck = CreateMesh() : ms = CreateSurface(muck)
	nx = Int(2.5 * q) : If nx < 2 Then nx = 2
	nz = Int(SE_LENGTH * q)
	e# = 0.5 / q
	For j = 0 To nz
		z# = j * SE_LENGTH / nz
		For i = 0 To nx
			x# = 3.0 + i * 2.5 / nx
			y# = SewerLedgeY(x, z) : bank# = se_bank
			hx# = (SewerLedgeY(x + e, z) - SewerLedgeY(x - e, z)) / (2 * e)
			hz# = (SewerLedgeY(x, z + e) - SewerLedgeY(x, z - e)) / (2 * e)
			l# = Sqr(hx * hx + 1 + hz * hz)
			k = AddVertex(ts, x * side, y, z, x / 2.5, z / 2.5)
			VertexNormal ts, k, -hx * side / l, 1 / l, -hz / l
			k = AddVertex(ms, x * side, y + 0.01, z, x / 2.5, z / 2.5)
			VertexNormal ms, k, -hx * side / l, 1 / l, -hz / l
			VertexColor ms, k, 30 + bank * 10, 38 + bank * 14, 20, bank * 0.9
		Next
	Next
	For j = 0 To nz - 1
		For i = 0 To nx - 1
			a = j * (nx + 1) + i : b = a + 1 : c = b + nx + 1 : d = a + nx + 1
			; Seen from above, a to b runs along x * side: the left ledge (side -1) is mirrored, so its triangles turn the other way.
			If side > 0 Then
				AddTriangle ts, a, d, c : AddTriangle ts, a, c, b
			Else
				AddTriangle ts, a, c, d : AddTriangle ts, a, b, c
			EndIf
			se_ground = se_ground + 2
			If VertexAlpha(ms, a) + VertexAlpha(ms, b) + VertexAlpha(ms, c) + VertexAlpha(ms, d) > 0 Then
				If side > 0 Then
					AddTriangle ms, a, d, c : AddTriangle ms, a, c, b
				Else
					AddTriangle ms, a, c, d : AddTriangle ms, a, b, c
				EndIf
				se_ground = se_ground + 2
			EndIf
		Next
	Next
	JourneyMaterialApply top, TEX_ROCK, 128, 1, 1
	EntityTexture muck, JourneyMatTex(TEX_ROCK, 2)
	EntityFX muck, 2 + 32
End Function

Function SewerCreate()
	se_camera = JourneyCamera(10, 14, 10, 120)
	JourneyFog se_camera, 10, 14, 10, 20, 110
	AmbientLight 70, 75, 65
	JourneyListener se_camera
	UiAttach se_camera
	JourneyKeepFx JourneyReverb(0.8, 0.35)
	se_echo = JourneyKeepFx(JourneyEcho(0.4, 0.45, 0.3))
	se_drip = JourneyLoadSound(JOURNEY_DRIP$, False)
	For i = 0 To 7
		SeDrip(i) = CreatePivot()
	Next
	se_step = JourneyLoadSound(JOURNEY_STEP$, False)
	brick = JourneyTexture(TEX_BRICK, 128)
	stone = JourneyTexture(TEX_ROCK, 64)
	metal = JourneyTexture(TEX_METAL, 32)

	; The tunnel: vault, two ledges, the channel walls and its floor, and the end walls with the dungeon door.
	se_ground = 0
	q# = JourneyDetail * SE_FLOORQ * SE_GPU
	SewerVault brick, q
	For side = -1 To 1 Step 2
		ledge = JourneyBox(0, side * 4.25, -1.5, SE_LENGTH / 2, 2.5, 1.99, SE_LENGTH, 120, 120, 110)
		JourneyMaterialApply ledge, TEX_ROCK, 128, 1, 1
		SewerLedge side, q
	Next
	bed = JourneyBox(0, 0, -1.6, SE_LENGTH / 2, 6, 0.1, SE_LENGTH, 40, 50, 35) : JourneyMaterialApply bed, TEX_ROCK, 128, 1, 1
	JourneyBox 0, 0, -1.6, -0.1, 11, 8, 0.2, 100, 90, 80
	back = JourneyBox(0, 0, -1.6, SE_LENGTH + 0.1, 11, 8, 0.2, 100, 90, 80) : JourneyMaterialApply back, TEX_BRICK, 128, 1, 1
	; Rubble (scans): stones and branches on the far ledge and on the bed of the channel, under the water.
	rock = JourneyScan("ph_stone.glb", 0.5) : twigs = JourneyScan("ph_branches.glb", 1.1) : moss = JourneyScan("ph_mossrocks2.glb", 1.4)
	se_rubble = Int(160 * JourneyDetail * SE_GPU) + 2
	For i = 1 To se_rubble
		Select JourneyRndInt(0, 2)
			Case 0 : e = CopyEntity(rock)
			Case 1 : e = CopyEntity(twigs)
			Default : e = CopyEntity(moss)
		End Select
		If JourneyRndInt(0, 1) Then
			PositionEntity e, BenchRnd(-5.2, -3.3), 0.5, BenchRnd(1, SE_LENGTH - 1)
		Else
			PositionEntity e, BenchRnd(-2.8, 2.8), -1.5, BenchRnd(1, SE_LENGTH - 1)
		EndIf
		TurnEntity e, 0, BenchRnd(0, 360), 0
		size# = BenchRnd(0.7, 1.4)
		ScaleEntity e, size, size, size
		ShowEntity e
	Next
	se_door = CreatePivot() : PositionEntity se_door, 2.8, 0.5, SE_LENGTH - 0.05
	door = JourneyBox(se_door, 1.0, 0, 0, 2, 2.6, 0.15, 70, 70, 80) : EntityTexture door, metal

	; The sky above the gratings, far away from the tunnel: a dome with clouds and the bars of a grating, filmed by its own camera.
	se_sky = CreateSphere(16)
	ScaleEntity se_sky, 100, 100, 100
	FlipMesh se_sky
	PositionEntity se_sky, 0, 5000, 0
	clouds = JourneyTexture(TEX_WATER, 128)
	ScaleTexture clouds, 0.5, 0.5
	EntityTexture se_sky, clouds
	EntityColor se_sky, 255, 255, 255
	EntityFX se_sky, 1
	For i = -3 To 3
		bar = JourneyBox(0, i * 1.2, 5008, 0, 0.2, 0.2, 10, 20, 20, 20)
		EntityFX bar, 1
	Next
	se_skycam = CreateCamera()
	PositionEntity se_skycam, 0, 5000, 0
	TurnEntity se_skycam, -90, 0, 0
	CameraRange se_skycam, 0.5, 200
	CameraProjMode se_skycam, 0
	se_rt = CreateTexture(SE_SKYSIZE, SE_SKYSIZE, JourneyTargetFlags())

	; Gratings every 40 units with a shaft of light under each, both showing the sky texture, and a light.
	For i = 0 To 4
		z# = 30 + i * 45
		grate = CreateMesh()
		gs = CreateSurface(grate)
		v = AddVertex(gs, -1, 5.95, z - 1, 0, 0) : AddVertex gs, 1, 5.95, z - 1, 1, 0 : AddVertex gs, 1, 5.95, z + 1, 1, 1 : AddVertex gs, -1, 5.95, z + 1, 0, 1
		AddTriangle gs, v, v + 2, v + 1 : AddTriangle gs, v, v + 3, v + 2
		EntityTexture grate, se_rt
		EntityFX grate, 1 + 16
		shaft = CreateCone(16, False)
		ScaleEntity shaft, 2.5, 3.3, 2.5
		PositionEntity shaft, 0, 2.7, z
		EntityTexture shaft, se_rt
		EntityFX shaft, 1 + 16
		EntityBlend shaft, 3
		EntityAlpha shaft, 0.25
		light = CreateLight(2)
		PositionEntity light, 0, 3, z
		LightColor light, 160, 160, 130
		LightRange light, 14
		stream = CreatePivot() : PositionEntity stream, 0, 0, z
		JourneyEmit JourneyLoadSound(JOURNEY_STREAM$, True), stream
	Next
	JourneyLoading "Flooding the sewer...", 0.5

	; The water: SE_NX x se_nz cells, one vertex each, in strips of rows that each fit into a surface (65536 vertices); neighbouring
	; strips share their edge row.
	se_nz = Int(2400 * JourneyScale * SE_CPU)
	If se_nz < 64 Then se_nz = 64
	rows = 65000 / (SE_NX + 1) - 1
	If se_nz > rows * SE_MAXSTRIPS Then se_nz = rows * SE_MAXSTRIPS
	se_dz = SE_LENGTH / se_nz
	Dim SeH#(SE_NX, se_nz), SeOld#(SE_NX, se_nz)
	se_water = CreateMesh()
	se_strips = 0
	row0 = 0
	While row0 < se_nz
		row1 = row0 + rows
		If row1 > se_nz Then row1 = se_nz
		surf = CreateSurface(se_water)
		SeStripSurf(se_strips) = surf : SeStripRow0(se_strips) = row0 : SeStripRow1(se_strips) = row1
		For j = row0 To row1
			For i = 0 To SE_NX
				AddVertex surf, -3 + i * 6.0 / SE_NX, 0, j * se_dz, i / 16.0, j * se_dz / 4.0
			Next
		Next
		For j = 0 To row1 - row0 - 1
			For i = 0 To SE_NX - 1
				v = j * (SE_NX + 1) + i
				AddTriangle surf, v, v + SE_NX + 1, v + 1
				AddTriangle surf, v + 1, v + SE_NX + 1, v + SE_NX + 2
			Next
		Next
		se_strips = se_strips + 1
		row0 = row1
	Wend
	se_cells = (SE_NX + 1) * (se_nz + 1)
	se_watertex = JourneyTexture(TEX_WATER, 128)
	EntityTexture se_water, se_watertex
	EntityAlpha se_water, 0.8
	EntityShininess se_water, 1
	MeshCullBox se_water, -3, -2, 0, 6, 4, SE_LENGTH

	; Walkers in the water, going both ways.
	walker = JourneyWalker()
	se_walkers = Int(160 * JourneyScale * SE_CPU) + 4
	For i = 1 To se_walkers
		w.SewerWalker = New SewerWalker
		w\ent = CopyEntity(walker)
		ShowEntity w\ent
		JourneyTint w\ent, JourneyRndInt(70, 140), JourneyRndInt(70, 120), JourneyRndInt(60, 100)
		w\z = BenchRnd(10, SE_LENGTH - 10)
		w\x = BenchRnd(-2, 2)
		w\speed = BenchRnd(0.03, 0.06) * (JourneyRndInt(0, 1) * 2 - 1)
		Animate w\ent, 1, JourneyWalkSpeed(Abs(w\speed))
		SetAnimTime w\ent, BenchRnd(0, JourneyWalkFrames)
		JourneyFace w\ent, 0, w\speed, 0
	Next
	; Mist over the water near the player: large, faint sprites, so their cost is overdraw. Already there when the segment starts.
	se_mist = JourneyPsCreate(Int(900 * JourneyDetail * SE_GPU) + 20, JourneyTexture(TEX_PARTICLE, 64), 1, 600, 2.2, 0.002, 0, 150, 170, 150)
	se_mist\alpha = 0.05 : se_mist\fadein = True
	For f = 1 To 600
		SewerMist()
	Next
	se_splash = JourneyPsCreate(Int(16000 * JourneyScale * SE_CPU) + 200, JourneyTexture(TEX_PARTICLE, 16), 1, 30, 0.04, 0.002, 0.006, 190, 210, 200)

	PathClear()
	PathKey 0.00, 4.2, 2.1, 2, 0, 5
	PathKey 0.20, 4.2, 2.1, 50, 10, 12
	PathKey 0.30, 4.2, 2.1, 70, -20, -25
	PathKey 0.50, 4.2, 2.1, 120, 0, 8
	PathKey 0.65, 4.2, 2.1, 160, 25, 20
	PathKey 0.85, 4.2, 2.1, SE_LENGTH - 8, 0, 5
	PathLook 1.00, 3.8, 2.1, SE_LENGTH - 4, 3.8, 1.6, SE_LENGTH
	se_waves = 0 : se_drips = 0 : se_passes = 0
	GameQuestAdd "Under the Town", "Find the way into the dungeon"
End Function

; Pushes the water down at x, z (a step, a drip).
Function SewerMist()
	For k = 1 To se_mist\cap / 600 + 1
		JourneyPsEmit se_mist, 1, BenchRnd(-3, 3), BenchRnd(-0.2, 1.2), EntityZ(se_camera) + BenchRnd(-10, 30), 0.002, 0.0005
	Next
	JourneyPsUpdate se_mist, se_camera
End Function

Function SewerPush(x#, z#, amount#)
	i = Int((x + 3) / 6 * SE_NX + 0.5) : j = Int(z / se_dz + 0.5)
	If i < 1 Or j < 1 Then Return
	If i >= SE_NX Or j >= se_nz Then Return
	SeH(i, j) = SeH(i, j) - amount
	se_waves = se_waves + 1
End Function

Function SewerUpdate(frame, u#)
	EventStep u
	PathApply se_camera, u
	If PathSpeed > 0.01 Then JourneyStep se_step, se_camera, True

	; Walkers wade, each step a push into the water and a little splash.
	For w.SewerWalker = Each SewerWalker
		w\z = w\z + w\speed
		If w\z < 4 Or w\z > SE_LENGTH - 4 Then
			w\speed = -w\speed
			JourneyFace w\ent, 0, w\speed, 0
		EndIf
		PositionEntity w\ent, w\x, -1.2, w\z
		phase = Int(AnimTime(w\ent) * 2 / JourneyWalkFrames)
		If phase <> w\stepped Then
			w\stepped = phase
			side# = (phase * 2 - 1) * 0.15
			SewerPush w\x + side, w\z, 0.25
			JourneyPsEmit se_splash, 4, w\x + side, 0, w\z, 0.02, 0.04
		EndIf
	Next
	UpdateWorld

	; Drips from the vault.
	If (frame Mod 5) = 0 Then
		x# = BenchRnd(-2.8, 2.8) : z# = BenchRnd(2, SE_LENGTH - 2)
		SewerPush x, z, 0.4
		JourneyPsEmit se_splash, 6, x, 0, z, 0.015, 0.05
		dz# = z - EntityZ(se_camera)
		If Abs(dz) < 30 Then
			; The drips sound from a ring of eight pivots, so that a pivot is not moved while its sound still plays.
			p = SeDrip((se_drips / 4) Mod 8)
			PositionEntity p, x, 0, z
			JourneyEmit se_drip, p
		EndIf
		se_drips = se_drips + 1
	EndIf

	; The waves: every cell from its four neighbours and its last height, then damped; written into the mesh with a normal from the
	; slope.
	For j = 1 To se_nz - 1
		For i = 1 To SE_NX - 1
			h# = (SeH(i - 1, j) + SeH(i + 1, j) + SeH(i, j - 1) + SeH(i, j + 1)) * 0.5 - SeOld(i, j)
			SeOld(i, j) = h * 0.985
		Next
	Next
	For j = 0 To se_nz
		For i = 0 To SE_NX
			t# = SeH(i, j) : SeH(i, j) = SeOld(i, j) : SeOld(i, j) = t
		Next
	Next
	For k = 0 To se_strips - 1
		surf = SeStripSurf(k) : row0 = SeStripRow0(k)
		j0 = row0 : j1 = SeStripRow1(k)
		If j0 < 1 Then j0 = 1
		If j1 > se_nz - 1 Then j1 = se_nz - 1
		For j = j0 To j1
			row = (j - row0) * (SE_NX + 1)
			For i = 1 To SE_NX - 1
				v = row + i
				VertexCoords surf, v, VertexX(surf, v), SeH(i, j), VertexZ(surf, v)
				VertexNormal surf, v, SeH(i - 1, j) - SeH(i + 1, j), 0.5, SeH(i, j - 1) - SeH(i, j + 1)
			Next
		Next
	Next
	PositionTexture se_watertex, 0, -frame * 0.003

	; The clouds over the gratings move.
	TurnEntity se_sky, 0, 0.05, 0.02
	JourneyPsUpdate se_splash, se_camera
	SewerMist()

	If Event(0.9) Then GameQuestUpdate "Under the Town", "Open the iron door", False
	If Between(0.92, 1.01) Then RotateEntity se_door, 0, -Blend(0.92, 0.98) * 90, 0
	If Event(0.95) Then GameUse ITEM_KEY : GameXp 60
	GameMapBegin EntityX(se_camera), EntityZ(se_camera), EntityYaw(se_camera), 40
	For w.SewerWalker = Each SewerWalker
		GameMapDot w\x, w\z, $A0A0A0
	Next
	JourneyAudioUpdate se_camera
	GameHud se_camera, frame
End Function

; The sky into its texture first (the main camera off), then the tunnel.
Function SewerRender()
	CameraProjMode se_camera, 0
	CameraProjMode se_skycam, 1
	JourneyRenderToTexture se_skycam, se_rt, SE_SKYSIZE
	CameraProjMode se_skycam, 0
	CameraProjMode se_camera, 1
	se_passes = se_passes + 1
	JourneyPostRender()
End Function

Function SewerResult$()
	Return " cells=" + se_cells + " walkers=" + se_walkers + " rubble=" + se_rubble + " ground=" + se_ground + " waves=" + se_waves + " drips=" + se_drips + " splashes=" + se_splash\alive + " passes=" + se_passes + " sounds=" + JourneySoundsPlayed + GameResult$()
End Function

Function SewerFree()
	Delete Each SewerWalker
End Function
