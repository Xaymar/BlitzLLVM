; RPG segment 2, the forest: a long path through dense woods to the city gates. The world is cut into chunks of 40 x 40 units, and only
; the chunks near the player are shown and updated (their ground, grass, flowers, trees and animals), as open-world games do. Trees have
; three levels of detail that are swapped by distance, deer and rabbits graze, wander and flee from the player, insects fly around it
; as single-surface particles, and birds sing from the trees, heard through air absorption (BlitzLLVM; the original plays them dry).

Const FO_CHUNK# = 40.0
Const FO_LENGTH# = 900.0
Const FO_CX = 25, FO_CZ = 10          ; chunks along x (from -80) and z (from -200)
Const FO_NEAR# = 200.0              ; chunks nearer than this are shown and updated
Global fo_camera, fo_insects.JourneyPs, fo_bird, fo_step, fo_gate
Global fo_props, fo_chunks, fo_active, fo_activations, fo_trees, fo_swaps, fo_animals, fo_fled, fo_flowers
Dim ForestRoot(FO_CX - 1, FO_CZ - 1), ForestShown(FO_CX - 1, FO_CZ - 1)
Dim ForestProp(4)
Dim ForestSpecies(FLORA_SPECIES - 1, 1)
Const FO_SCANS = 16
Dim ForestScan(FO_SCANS - 1)
Global fo_plants, fo_floratris

; Scale and detail are multiplied by these, tuned on Areldir (7 Dec 2026, third run: CPU 9.4 ms, GPU 4.3 ms) toward 8 ms each.
Const FO_CPU# = 2.0, FO_GPU# = 2.5
; The area in which trees show their finest level grows with the detail times this: more triangles, no more objects (GPU only).
Const FO_LOD# = 2.5
Global fo_lod0#, fo_lod1#

; A tree or a plant: the meshes of its levels of detail (0: not drawn at that level), and a copy of the one that is drawn, only while
; its chunk is shown (ForestTreeLod).
Type ForestTree
	Field cx, cz, root
	Field mesh[2], ent, lod, small
	Field x#, y#, z#, turn#, scale#
End Type
; Where the birds sing: the trees come and go, their sounds are heard to the end.
Dim ForestPerch(7)

Type ForestAnimal
	Field ent, deer, anim
	Field x#, z#, tx#, tz#, speed#, hop#
	Field state, timer
End Type

Function ForestPathZ#(x#)
	Return Sin(x * 0.5) * 50 + Sin(x * 1.3) * 12
End Function

Function ForestGroundY#(x#, z#)
	Return (JourneyFractal(x * 0.006 + 10, z * 0.006 + 10, 3) - 0.5) * 24
End Function

; Three crossed quads (w wide, h high) at x, y, z on surf, coloured r, g, b.
Function ForestCross(surf, x#, y#, z#, w#, h#, turn#, r, g, b)
	For q = 0 To 2
		a# = turn + q * 60
		dx# = Cos(a) * w / 2 : dz# = Sin(a) * w / 2
		v = AddVertex(surf, x - dx, y + h, z - dz, 0, 0)
		AddVertex surf, x + dx, y + h, z + dz, 1, 0
		AddVertex surf, x + dx, y, z + dz, 1, 1
		AddVertex surf, x - dx, y, z - dz, 0, 1
		For k = 0 To 3
			VertexColor surf, v + k, r, g, b
		Next
		AddTriangle surf, v, v + 1, v + 2
		AddTriangle surf, v, v + 2, v + 3
	Next
End Function

; The tree templates: lod 0 a round trunk and two layers of leaves, lod 1 a square trunk and one layer, lod 2 one crossed picture.
Function ForestTreeTemplate(lod, bark, leaves)
	t = CreatePivot(JourneyScene)
	If lod < 2 Then
		If lod = 0 Then segs = 8 Else segs = 4
		trunk = CreateCylinder(segs, True, t)
		ScaleEntity trunk, 0.4, 4, 0.4
		PositionEntity trunk, 0, 4, 0
		EntityTexture trunk, bark
	EndIf
	crown = CreateMesh(t)
	surf = CreateSurface(crown)
	If lod = 0 Then
		ForestCross surf, 0, 5, 0, 7, 6, 0, 255, 255, 255
		ForestCross surf, 0, 8, 0, 5, 5, 30, 230, 255, 230
	ElseIf lod = 1 Then
		ForestCross surf, 0, 5, 0, 7, 8, 0, 255, 255, 255
	Else
		ForestCross surf, 0, 0, 0, 7, 13, 0, 200, 210, 200
	EndIf
	EntityTexture crown, leaves
	EntityFX crown, 2 + 16
	HideEntity t
	Return t
End Function

; A tree or a plant of a species at x, z on the ground of chunk cx, cz: its two levels of detail (and far, the crossed picture).
Function ForestPlant(root, cx, cz, x#, z#, sp, far, s#, small)
	If sp < 0 Then
		; A scan: one level, shown when near.
		ForestPlaced root, cx, cz, x, z, ForestScan(-sp - 1), 0, 0, s
		Return
	EndIf
	ForestPlaced root, cx, cz, x, z, ForestSpecies(sp, 0), ForestSpecies(sp, 1), far, s
End Function

Function ForestPlaced(root, cx, cz, x#, z#, lod0, lod1, far, s#)
	t.ForestTree = New ForestTree
	t\cx = cx : t\cz = cz : t\root = root : t\lod = -1 : t\small = (far = 0)
	t\x = x : t\y = ForestGroundY(x, z) - 0.1 : t\z = z
	t\turn = BenchRnd(0, 360) : t\scale = s
	t\mesh[0] = lod0 : t\mesh[1] = lod1 : t\mesh[2] = far
End Function

; Tree t is drawn at level lod (-1: not at all): a copy of that mesh takes the place of the one before, which is freed.
Function ForestTreeLod(t.ForestTree, lod)
	If t\ent <> 0 Then FreeEntity t\ent : t\ent = 0
	t\lod = lod
	If lod < 0 Then Return
	If t\mesh[lod] = 0 Then Return
	t\ent = CopyEntity(t\mesh[lod], t\root)
	PositionEntity t\ent, t\x, t\y, t\z
	ScaleEntity t\ent, t\scale, t\scale, t\scale
	TurnEntity t\ent, 0, t\turn, 0
	ShowEntity t\ent
End Function


Function ForestCreate()
	fo_camera = JourneyCamera(150, 170, 190, 260)
	JourneyFog fo_camera, 150, 170, 190, 80, 240
	JourneySun 50, 30
	AmbientLight 90, 95, 100
	JourneyListener fo_camera
	UiAttach fo_camera
	fo_bird = JourneyLoadSound(JOURNEY_DRIP$, False)
	fo_step = JourneyLoadSound(JOURNEY_STEP$, False)
	grass = JourneyTexture(TEX_GRASS, 128)
	ScaleTexture grass, 0.25, 0.25
	leaves = JourneyTexture(TEX_LEAVES, 256)
	bark = JourneyTexture(TEX_BARK, 64)
	t2 = ForestTreeTemplate(2, bark, leaves)
	For i = 0 To 7
		ForestPerch(i) = CreatePivot(JourneyScene)
	Next
	; The species of journey_flora.bi at two levels of detail; the far level of the trees is the crossed picture of t2.
	fo_floratris = 0
	For sp = 0 To FLORA_SPECIES - 1
		JourneyLoading "Growing the species...", Float(sp) / FLORA_SPECIES * 0.1
		ForestSpecies(sp, 0) = FloraBuild(sp, 0, sp * 7919 + 17, leaves)
		fo_floratris = fo_floratris + FloraTris
		ForestSpecies(sp, 1) = FloraBuild(sp, 1, sp * 7919 + 17, leaves)
	Next
	undergrowth = Int(30 * JourneyDetail * FO_GPU) + 1
	JourneyLoading "Loading the scans...", 0.1
	ForestScan(0) = JourneyScan("ph_fern.glb", 1.2)
	ForestScan(1) = JourneyScan("ph_shrub2.glb", 2.2)
	ForestScan(2) = JourneyScan("ph_shrub4.glb", 1.2)
	ForestScan(3) = JourneyScan("ph_rooibos.glb", 1.0)
	ForestScan(4) = JourneyScan("ph_nettle.glb", 0.8)
	ForestScan(5) = JourneyScan("ph_weed.glb", 0.6)
	ForestScan(6) = JourneyScan("ph_gazania.glb", 0.7)
	ForestScan(7) = JourneyScan("ph_branches.glb", 1.3)
	ForestScan(8) = JourneyScan("ph_stone.glb", 0.5)
	ForestScan(9) = JourneyScan("ph_mossrocks1.glb", 3.2)
	ForestScan(10) = JourneyScan("ph_mossrocks2.glb", 2.5)
	ForestScan(11) = JourneyScan("ph_boulder.glb", 1.9)
	ForestScan(12) = JourneyScan("ph_stump1.glb", 1.4)
	ForestScan(13) = JourneyScan("ph_stump2.glb", 1.4)
	ForestScan(14) = JourneyScan("ph_deadtrunk.glb", 3.5)
	ForestScan(15) = JourneyScan("ph_deadtrunk2.glb", 4.0)

	fo_chunks = 0 : fo_trees = 0 : fo_flowers = 0 : fo_plants = 0
	trees = Int(40 * JourneyDetail * FO_GPU) + 1
	clumps = Int(4000 * JourneyDetail * FO_GPU) + 4
	flowers = Int(1000 * JourneyDetail * FO_GPU) + 2
	For cz = 0 To FO_CZ - 1
		JourneyLoading "Growing the forest...", Float(cz) / FO_CZ
		For cx = 0 To FO_CX - 1
			root = CreatePivot(JourneyScene)
			x0# = -80 + cx * FO_CHUNK : z0# = -200 + cz * FO_CHUNK
			; The ground of the chunk: 8 x 8 squares that follow ForestGroundY.
			ground = CreateMesh(root)
			gs = CreateSurface(ground)
			For j = 0 To 8
				For i = 0 To 8
					x# = x0 + i * FO_CHUNK / 8 : z# = z0 + j * FO_CHUNK / 8
					AddVertex gs, x, ForestGroundY(x, z), z, x, z
				Next
			Next
			For j = 0 To 7
				For i = 0 To 7
					v = j * 9 + i
					AddTriangle gs, v, v + 9, v + 1
					AddTriangle gs, v + 1, v + 9, v + 10
				Next
			Next
			UpdateNormals ground
			EntityTexture ground, grass
			; Grass clumps and flowers, one mesh each per chunk.
			plants = CreateMesh(root)
			ps = CreateSurface(plants)
			For i = 1 To clumps
				If CountVertices(ps) > 65000 - 12 Then ps = CreateSurface(plants)
				x# = x0 + BenchRnd(0, FO_CHUNK) : z# = z0 + BenchRnd(0, FO_CHUNK)
				ForestCross ps, x, ForestGroundY(x, z) - 0.1, z, BenchRnd(1, 2), BenchRnd(0.5, 1.1), BenchRnd(0, 360), 150, 220, 120
			Next
			For i = 1 To flowers
				If CountVertices(ps) > 65000 - 12 Then ps = CreateSurface(plants)
				x# = x0 + BenchRnd(0, FO_CHUNK) : z# = z0 + BenchRnd(0, FO_CHUNK)
				Select JourneyRndInt(0, 3)
					Case 0 : r = 255 : g = 240 : b = 120
					Case 1 : r = 255 : g = 90 : b = 90
					Case 2 : r = 200 : g = 120 : b = 255
					Default : r = 255 : g = 255 : b = 255
				End Select
				ForestCross ps, x, ForestGroundY(x, z), z, 0.35, 0.4, BenchRnd(0, 360), r, g, b
				fo_flowers = fo_flowers + 1
			Next
			EntityTexture plants, leaves
			EntityFX plants, 2 + 16
			; Trees, not on the path: oaks, pines, birches and dead trees. Their branches reach up to 7 m (a big pine), so 9 m
			; keeps them out of the camera's way.
			For i = 1 To trees
				x# = x0 + BenchRnd(0, FO_CHUNK) : z# = z0 + BenchRnd(0, FO_CHUNK)
				If Abs(z - ForestPathZ(x)) > 9 And x < FO_LENGTH - 10 Then
					sp = JourneyRndInt(0, 9)
					If sp > 3 Then sp = sp Mod 3
					ForestPlant root, cx, cz, x, z, sp, t2, BenchRnd(0.7, 1.3), False
					fo_trees = fo_trees + 1
				EndIf
			Next
			; Undergrowth: bushes, ferns and rocks, the near ones in detail, the far ones not at all.
			For i = 1 To undergrowth
				x# = x0 + BenchRnd(0, FO_CHUNK) : z# = z0 + BenchRnd(0, FO_CHUNK)
				If Abs(z - ForestPathZ(x)) > 2 Then
					k = JourneyRndInt(0, FO_SCANS + 2)
					If k < FO_SCANS Then
						ForestPlant root, cx, cz, x, z, -k - 1, 0, BenchRnd(0.8, 1.2), True
					Else
						ForestPlant root, cx, cz, x, z, FLORA_BUSH + k - FO_SCANS, 0, BenchRnd(0.6, 1.4), True
					EndIf
					fo_plants = fo_plants + 1
				EndIf
			Next
			HideEntity root
			ForestRoot(cx, cz) = root : ForestShown(cx, cz) = False
			fo_chunks = fo_chunks + 1
		Next
	Next

	; Animals: foxes (a model with three animations: looking around, walking, running), big ones and small ones.
	fox = JourneyModel("fox.glb", True)
	fo_animals = Int(1200 * JourneyScale * FO_CPU) + 4
	For i = 1 To fo_animals
		a.ForestAnimal = New ForestAnimal
		a\deer = (i Mod 3) = 0
		a\x = BenchRnd(-60, FO_LENGTH + 40) : a\z = BenchRnd(-180, 180)
		a\tx = a\x : a\tz = a\z
		a\ent = CopyEntity(fox, JourneyScene)
		ShowEntity a\ent
		If a\deer Then
			ScaleEntity a\ent, 0.016, 0.016, 0.016
			a\speed = 0.08
		Else
			ScaleEntity a\ent, 0.009, 0.009, 0.009
			a\speed = 0.06
		EndIf
		a\anim = -1
		a\timer = JourneyRndInt(0, 200)
	Next

	; Rocks and bushes (the coarse level of the generated ones), logs, roots and mushrooms (models) in the chunks, shown and hidden
	; with them. They have no levels of detail, so they stay light.
	ForestProp(0) = ForestSpecies(FLORA_ROCK, 1)
	ForestProp(1) = JourneyModel("log.glb", False)
	ForestProp(2) = JourneyModel("root.glb", False)
	ForestProp(3) = ForestSpecies(FLORA_BUSH, 1)
	ForestProp(4) = JourneyModel("mushroom.glb", False)
	props = Int(60 * JourneyDetail * FO_GPU) + 2
	For cz = 0 To FO_CZ - 1
		For cx = 0 To FO_CX - 1
			x0# = -80 + cx * FO_CHUNK : z0# = -200 + cz * FO_CHUNK
			For i = 1 To props
				x# = x0 + BenchRnd(0, FO_CHUNK) : z# = z0 + BenchRnd(0, FO_CHUNK)
				If Abs(z - ForestPathZ(x)) > 4 Then
					e = CopyEntity(ForestProp(JourneyRndInt(0, 4)), ForestRoot(cx, cz))
					PositionEntity e, x, ForestGroundY(x, z) - 0.1, z
					TurnEntity e, 0, BenchRnd(0, 360), 0
					size# = BenchRnd(0.7, 1.5)
					ScaleEntity e, size, size, size
					ShowEntity e
					fo_props = fo_props + 1
				EndIf
			Next
		Next
	Next

	; The city wall and its gates at the end of the path.
	stone = JourneyTexture(TEX_ROCK, 64)
	gx# = FO_LENGTH + 20 : gz# = ForestPathZ(FO_LENGTH)
	gy# = ForestGroundY(gx, gz)
	For i = -6 To 6
		If i <> 0 Then
			w = JourneyBox(0, gx, gy - 2, gz + i * 10, 4, 14, 10, 170, 165, 155) : EntityTexture w, stone
		EndIf
	Next
	For i = -1 To 1 Step 2
		tw = CreateCylinder(12, True, JourneyScene) : ScaleEntity tw, 4, 11, 4 : PositionEntity tw, gx, gy + 7, gz + i * 7 : EntityTexture tw, stone
		roof = CreateCone(12, True, JourneyScene) : ScaleEntity roof, 5, 4, 5 : PositionEntity roof, gx, gy + 22, gz + i * 7 : EntityColor roof, 120, 50, 40
	Next
	fo_gate = CreatePivot(JourneyScene) : PositionEntity fo_gate, gx - 2, gy, gz - 4
	gate = JourneyBox(fo_gate, 0, 0, 4, 0.5, 9, 8, 110, 80, 50) : EntityTexture gate, bark

	fo_insects = JourneyPsCreate(Int(20000 * JourneyScale * FO_CPU) + 100, JourneyTexture(TEX_PARTICLE, 16), 3, 90, 0.05, 0, 0, 255, 240, 160)
	fo_active = 0 : fo_activations = 0 : fo_swaps = 0 : fo_fled = 0
	fo_lod0 = 40 * 40 * JourneyDetail * FO_LOD : fo_lod1 = 100 * 100 * JourneyDetail * FO_LOD
	If fo_lod1 < 60 * 60 Then fo_lod1 = 60 * 60
	GameQuestAdd "The Road to Town", "Follow the path to the city"
End Function

Function ForestUpdate(frame, u#)
	EventStep u
	; Along the path, eyes 1.7 above the ground, looking a little ahead and around now and then; a stop at the gates.
	x# = u * FO_LENGTH * 0.98
	If u > 0.97 Then x = FO_LENGTH * 0.98 - 4
	z# = ForestPathZ(x)
	ax# = x + 6 : az# = ForestPathZ(ax)
	PositionEntity fo_camera, x, ForestGroundY(x, z) + 1.7, z
	RotateEntity fo_camera, 4, -ATan2(ax - x, az - z) + Sin(frame * 0.7) * 25 * (Sin(frame * 0.13) > 0.6), 0
	JourneyStep fo_step, fo_camera, True

	; Chunks: shown when near, hidden when far.
	fo_active = 0
	For cz = 0 To FO_CZ - 1
		For cx = 0 To FO_CX - 1
			mx# = -80 + (cx + 0.5) * FO_CHUNK - x : mz# = -200 + (cz + 0.5) * FO_CHUNK - z
			near = mx * mx + mz * mz < FO_NEAR * FO_NEAR
			If near <> ForestShown(cx, cz) Then
				If near Then ShowEntity ForestRoot(cx, cz) Else HideEntity ForestRoot(cx, cz)
				ForestShown(cx, cz) = near
				fo_activations = fo_activations + 1
			EndIf
			If near Then fo_active = fo_active + 1
		Next
	Next

	; Levels of detail of the trees of the shown chunks.
	For t.ForestTree = Each ForestTree
		If ForestShown(t\cx, t\cz) Then
			dx# = t\x - x : dz# = t\z - z
			d# = dx * dx + dz * dz
			If t\small Then d = d * 2.5
			If d < fo_lod0 Then
				lod = 0
			ElseIf d < fo_lod1 Then
				lod = 1
			Else
				lod = 2
			EndIf
			If lod <> t\lod Then
				ForestTreeLod t, lod
				fo_swaps = fo_swaps + 1
			EndIf
		ElseIf t\lod >= 0 Then
			ForestTreeLod t, -1
		EndIf
	Next

	; Animals of the shown chunks: graze, wander to a spot nearby, or flee from the player.
	GameMapBegin x, z, EntityYaw(fo_camera), 60
	For a.ForestAnimal = Each ForestAnimal
		cx = Int(Floor((a\x + 80) / FO_CHUNK)) : cz = Int(Floor((a\z + 200) / FO_CHUNK))
		If cx >= 0 And cz >= 0 Then
			If cx < FO_CX And cz < FO_CZ Then
				If ForestShown(cx, cz) Then ForestAnimalStep a, x, z
			EndIf
		EndIf
	Next
	UpdateWorld

	; Insects around the player, birds in the trees.
	For k = 0 To Int(15 * JourneyScale * FO_CPU)
		ix# = x + BenchRnd(-25, 25) : iz# = z + BenchRnd(-25, 25)
		JourneyPsEmit fo_insects, 4, ix, ForestGroundY(ix, iz) + BenchRnd(0.5, 3), iz, 0.03, 0.01
	Next
	JourneyPsUpdate fo_insects, fo_camera
	If (frame Mod 30) = 0 Then
		n = 0
		For t.ForestTree = Each ForestTree
			If t\lod = 1 Then
				n = n + 1
				If n = 1 + (frame / 30) Mod 7 Then
					perch = ForestPerch((frame / 30) And 7)
					PositionEntity perch, t\x, t\y, t\z
					JourneyEmitAir fo_bird, perch
					Exit
				EndIf
			EndIf
		Next
	EndIf
	JourneyAudioUpdate fo_camera

	If Event(0.3) Then GameGive ITEM_MUSHROOM, 2 : GameXp 25
	If Event(0.6) Then GameGive ITEM_APPLE, 3 : GameXp 25
	If Event(0.9) Then GameQuestUpdate "The Road to Town", "Enter the city gates", False
	If Between(0.95, 1.01) Then RotateEntity fo_gate, 0, Blend(0.95, 0.99) * 80, 0
	If Event(0.99) Then GameQuestUpdate "The Road to Town", "Done", True
	GameHud fo_camera, frame
End Function

Function ForestAnimalStep(a.ForestAnimal, px#, pz#)
	dx# = a\x - px : dz# = a\z - pz
	d# = Sqr(dx * dx + dz * dz)
	If d < 18 Then
		; Flee: away from the player, faster.
		If a\state <> 2 Then fo_fled = fo_fled + 1
		a\state = 2
		a\tx = a\x + dx / (d + 0.01) * 20 : a\tz = a\z + dz / (d + 0.01) * 20
		sp# = a\speed * 3
	Else
		a\timer = a\timer - 1
		If a\timer <= 0 Then
			; Done grazing or walking: pick a spot nearby and walk, or graze for a while.
			If a\state = 0 Then
				a\state = 1 : a\tx = a\x + BenchRnd(-15, 15) : a\tz = a\z + BenchRnd(-15, 15) : a\timer = 300
			Else
				a\state = 0 : a\timer = JourneyRndInt(60, 240)
			EndIf
		EndIf
		sp# = a\speed
		If a\state = 0 Then sp = 0
	EndIf
	If sp > 0 Then
		mx# = a\tx - a\x : mz# = a\tz - a\z
		m# = Sqr(mx * mx + mz * mz)
		If m < 0.5 Then
			a\state = 0 : a\timer = JourneyRndInt(60, 240)
		Else
			a\x = a\x + mx / m * sp : a\z = a\z + mz / m * sp
			JourneyFace a\ent, mx, mz, 0
		EndIf
	EndIf
	y# = ForestGroundY(a\x, a\z)
	; The animation follows what it does: look around (1), walk (2) or run (3).
	If a\state = 2 Then
		anim = 3
	ElseIf sp > 0 Then
		anim = 2
	Else
		anim = 1
	EndIf
	If anim <> a\anim Then
		a\anim = anim
		Animate a\ent, 1, 0.5 + (anim - 1) * 0.4, anim, 8
	EndIf
	PositionEntity a\ent, a\x, y, a\z
	GameMapDot a\x, a\z, $C08040
End Function

Function ForestResult$()
	Return " chunks=" + fo_chunks + " props=" + fo_props + " active=" + fo_active + " trees=" + fo_trees + " plants=" + fo_plants + " floratris=" + fo_floratris + " flowers=" + fo_flowers + " swaps=" + fo_swaps + " activations=" + fo_activations + " animals=" + fo_animals + " fled=" + fo_fled + " insects=" + fo_insects\alive + " sounds=" + JourneySoundsPlayed + " voices=" + JourneyVoices + GameResult$()
End Function

Function ForestFree()
	Delete Each ForestTree
	Delete Each ForestAnimal
End Function
