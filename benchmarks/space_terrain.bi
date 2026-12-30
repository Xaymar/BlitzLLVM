; The ground of Arden (local layer, 1 unit = 1 m, the pole frame): a square of 164 km cut into a quadtree of chunks, from one of 164 km
; down to 80 m. Every frame the tree is walked from the top: a chunk near the camera (for its size) is split into its four children, a
; far one is drawn as it is. Chunks are built when they are first needed, a few per frame (the height of every vertex from fractal noise
; with fine detail, normals from the heights around it, colours by height and slope, skirts that hide the cracks between levels), and
; freed when they are no longer needed: flying low and fast, chunks stream in ahead and out behind all the time. Until its four children
; are built, a chunk stays as it is: what is near sharpens over a few frames, as in games that stream their worlds.
;
; The ground carries two grey detail textures over its colours (fine grain every 8 m, broad patches every 512 m). Forests (by a noise
; mask) are trees on the two finest levels (modelled trees, CopyEntity) and cards of trees on the coarser ones, so that a forest is a
; forest from afar too; meadows have grass and flowers (crossed quads in one mesh per chunk), bushes and rocks.
;
; Over it: the sea (a grid of waves around the camera, moved on the CPU every frame, over a plane out to the horizon), clouds (eight
; stacked layers, 7 to 8.3 km up) and, while the ship comes down, the glow of the heat of entering the air.

Const TE_CPU# = 2.0                  ; chunks built per frame, the waves (times the scale)
Const TE_GPU# = 1.5                  ; how near chunks split, trees, grass and flowers per chunk (times the detail)
Const TE_TUFTS# = 2.5                ; tufts of grass per finest chunk, on top of TE_GPU (cheap triangles, fill on the GPU)
Const TE_TREECARDS# = 2.0                ; tree cards per chunk, on top of TE_GPU
Const TE_HALF# = 81920.0
Const TE_LEVELS = 11
Const TE_GRID = 16
Const TE_TOP# = 2600.0
Const TE_CITYX# = 12000.0, TE_CITYZ# = 0.0, TE_CITYR# = 2200.0, TE_CITYH# = 260.0
Const TE_WAVESIZE# = 2400.0

Global te_on, te_root.TeNode, te_detail, te_macro, te_water, te_wave, te_wavesurf, te_waven, te_wavesteps
Global te_built, te_freed, te_live, te_shown, te_budget#, te_split#, te_tris, te_near#, te_fulltrees, te_cardd#, te_modelchunks
Global te_clouds, te_heat.JourneyPs, te_trees, te_cards, te_grass, te_scatter, te_bladetex, te_cardtex, te_frame
Dim TeH#(TE_GRID + 2, TE_GRID + 2)
Dim TeTree(4, 1)

; A tree, bush or rock of a finest chunk (kind: which TeTree), with a copy of its model only while the chunk is near enough.
Type TeTreeAt
	Field kind, x#, y#, z#, yaw#, scale#
	Field ent, lod                    ; the copy (0: none) and its level of detail
	Field nxt.TeTreeAt                ; the next one of the chunk
End Type

Type TeNode
	Field x0#, z0#, size#, level
	Field mesh, built, shown
	Field trees.TeTreeAt, nearon      ; finest chunks: the first of its trees, whether any is in full detail
	Field cardm, carded               ; finest chunks: the trees as cards, whether those are drawn instead of the models
	Field c0.TeNode, c1.TeNode, c2.TeNode, c3.TeNode
	Field used
End Type

; The height of the ground at x, z: hills and ridged mountains with fine detail, the sea below 0, a plateau for the city.
Function TeHeight#(x#, z#)
	n# = JourneyFractal(x * 0.00011 + 5, z * 0.00011 + 9, 6)
	r# = 1 - Abs(JourneyNoise(x * 0.0004 + 31, z * 0.0004 + 17) * 2 - 1)
	f# = JourneyNoise(x * 0.004 + 13, z * 0.004 + 3) + JourneyNoise(x * 0.019 + 7, z * 0.019 + 29) * 0.3
	h# = n * n * 2600 - 420 + r * r * 380 * n + (f - 0.65) * 26 * n
	dx# = x - TE_CITYX : dz# = z - TE_CITYZ
	d# = Sqr(dx * dx + dz * dz)
	If d < TE_CITYR * 2 Then
		t# = (d - TE_CITYR) / TE_CITYR
		If t < 0 Then t = 0
		t = t * t * (3 - 2 * t)
		h = TE_CITYH + (h - TE_CITYH) * t
	EndIf
	Return h
End Function

; How much forest there is at x, z (0 none, 1 dense).
Function TeForest#(x#, z#)
	f# = (JourneyNoise(x * 0.0006 + 3, z * 0.0006 + 8) - 0.42) * 4
	If f < 0 Then f = 0
	If f > 1 Then f = 1
	Return f
End Function

; The colour of the ground at height h with slope (0 flat, 1 a wall), in TeR, TeG, TeB: sea, beach, grass, rock, snow.
Global TeR, TeG, TeB
Function TeColour(h#, slope#)
	If h < 0 Then
		TeR = 40 : TeG = 90 : TeB = 130
	ElseIf h < 6 Then
		TeR = 210 : TeG = 200 : TeB = 150
	ElseIf slope > 0.35 Or h > 1500 Then
		g = 150 - slope * 60
		If h > 1700 Then g = 245
		TeR = g : TeG = g : TeB = g * 1.02
	Else
		TeR = 120 + h * 0.05 : TeG = 170 - h * 0.04 : TeB = 90
	EndIf
End Function

; The city's ground over TeR, TeG, TeB: dark concrete and asphalt, fading into the land around it.
Function TeCityTint(x#, z#)
	dx# = x - TE_CITYX : dz# = z - TE_CITYZ
	d# = Sqr(dx * dx + dz * dz) / TE_CITYR
	If d < 1.15 Then
		t# = (d - 0.85) / 0.3
		If t < 0 Then t = 0
		g# = 34 + JourneyNoise(x * 0.02, z * 0.02) * 16
		TeR = g + (TeR - g) * t : TeG = g + (TeG - g) * t : TeB = g * 1.1 + (TeB - g * 1.1) * t
	EndIf
End Function

; A grey texture to multiply over the colours of the ground: noise at scale k (fine grain or broad patches), lo to 255.
Function TeGreyTexture(size, k#, lo, seed)
	tex = CreateTexture(size, size, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To size - 1
		For x = 0 To size - 1
			n# = JourneyFractal(x * k / size + seed, y * k / size + seed * 3, 4)
			g = lo + (255 - lo) * n
			WritePixelFast x, y, JourneyRGB(g, g, g), buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

; Blades of grass (masked: the rest has alpha 0).
Function TeBladeTexture(size)
	tex = CreateTexture(size, size, 1 + 4 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To size - 1
		For x = 0 To size - 1
			WritePixelFast x, y, 0, buffer
		Next
	Next
	For b = 0 To 23
		x0# = JourneyNoise(b * 3.7, 1) * size : lean# = (JourneyNoise(b * 1.3, 5) - 0.5) * size * 0.5
		top# = size * (0.1 + JourneyNoise(b * 2.1, 9) * 0.5)
		For y = Int(top) To size - 1
			t# = (size - y) / Float(size - top)
			x = Int(x0 + lean * t * t)
			w = Int((1 - t) * 3) + 1
			For k = 0 To w - 1
				If x + k >= 0 And x + k < size Then WritePixelFast x + k, y, JourneyRGB(60 + t * 90, 110 + t * 100, 40 + t * 30), buffer
			Next
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

Function TerrainCreate()
	te_detail = TeGreyTexture(256, 24, 150, 3)
	TextureBlend te_detail, 2
	ScaleTexture te_detail, 3, 3
	te_macro = TeGreyTexture(256, 6, 140, 17)
	TextureBlend te_macro, 2
	ScaleTexture te_macro, 40, 40
	te_bladetex = TeBladeTexture(64)
	te_cardtex = JourneyTexture(TEX_LEAVES, 128)
	; The sea: a plane out to the horizon and, near the camera, a grid of waves over it.
	te_water = CreatePlane(4, JourneyScene)
	PositionEntity te_water, 0, -2.5, 0
	EntityColor te_water, 25, 60, 90
	HideEntity te_water
	te_waven = Int(48 * Sqr(JourneyScale * TE_CPU)) + 16
	te_wave = CreateMesh(JourneyScene)
	te_wavesurf = CreateSurface(te_wave)
	For j = 0 To te_waven
		For i = 0 To te_waven
			AddVertex te_wavesurf, i * TE_WAVESIZE / te_waven - TE_WAVESIZE / 2, 0, j * TE_WAVESIZE / te_waven - TE_WAVESIZE / 2
		Next
	Next
	For j = 0 To te_waven - 1
		For i = 0 To te_waven - 1
			v = j * (te_waven + 1) + i
			AddTriangle te_wavesurf, v, v + te_waven + 1, v + 1
			AddTriangle te_wavesurf, v + 1, v + te_waven + 1, v + te_waven + 2
		Next
	Next
	EntityColor te_wave, 25, 60, 90
	EntityShininess te_wave, 0.9
	HideEntity te_wave
	For k = 0 To 4
		Select k
			Case 0 : sp = FLORA_PINE
			Case 1 : sp = FLORA_OAK
			Case 2 : sp = FLORA_BIRCH
			Case 3 : sp = FLORA_BUSH
			Default : sp = FLORA_ROCK
		End Select
		For lod = 0 To 1
			If k = 4 Then leaves = 0 Else leaves = JourneyTexture(TEX_LEAVES, 128)
			TeTree(k, lod) = FloraBuild(sp, lod, 300 + k * 17, leaves)
			If k < 3 Then ScaleMesh TeTree(k, lod), 2.2, 2.2, 2.2 Else ScaleMesh TeTree(k, lod), 1.5, 1.5, 1.5
		Next
	Next
	TeCloudCreate()
	te_heat = JourneyPsCreate(Int(6000 * JourneyScale * TE_CPU) + 200, JourneyTexture(TEX_PARTICLE, 32), 3, 30, 1.5, 0.25, 0, 255, 140, 60)
	te_budget = 8 * JourneyScale * TE_CPU + 2
	te_split = 2.2 * Sqr(JourneyDetail * TE_GPU)
	te_near = 70 * Sqr(JourneyDetail * TE_GPU)
	te_cardd = 180 * Sqr(JourneyDetail * TE_GPU)
	te_scatter = Int(60 * JourneyDetail * TE_GPU) + 2
	te_built = 0 : te_freed = 0 : te_trees = 0 : te_cards = 0 : te_grass = 0 : te_wavesteps = 0 : te_frame = 0
End Function

Function TeNew.TeNode(x0#, z0#, size#, level)
	n.TeNode = New TeNode
	n\x0 = x0 : n\z0 = z0 : n\size = size : n\level = level
	Return n
End Function

; A crossed pair of quads (a clump of grass, a card of a tree) at x, y, z: w wide, h tall, turned by a, coloured r, g, b; planes 1: one
; quad.
Function TeCross(surf, x#, y#, z#, w#, h#, a#, r, g, b, planes = 2)
	For q = 0 To planes - 1
		dx# = Cos(a + q * 90) * w / 2 : dz# = Sin(a + q * 90) * w / 2
		v = AddVertex(surf, x - dx, y + h, z - dz, 0, 0)
		AddVertex surf, x + dx, y + h, z + dz, 1, 0
		AddVertex surf, x + dx, y, z + dz, 1, 1
		AddVertex surf, x - dx, y, z - dz, 0, 1
		For k = 0 To 3
			VertexNormal surf, v + k, 0, 1, 0
			VertexColor surf, v + k, r, g, b
		Next
		AddTriangle surf, v, v + 1, v + 2 : AddTriangle surf, v, v + 2, v + 3
	Next
End Function

; Builds the mesh of a chunk: the grid with its normals and colours, the skirts; then what grows on it, by level: modelled trees,
; bushes and rocks on the two finest, grass and flowers on the finest, cards of trees on the coarser ones near them.
Function TeBuild(n.TeNode)
	trees0 = te_trees : cards0 = te_cards : grass0 = te_grass
	stp# = n\size / TE_GRID
	For j = 0 To TE_GRID + 2
		For i = 0 To TE_GRID + 2
			TeH(i, j) = TeHeight(n\x0 + (i - 1) * stp, n\z0 + (j - 1) * stp)
		Next
	Next
	n\mesh = CreateMesh(JourneyScene)
	s = CreateSurface(n\mesh)
	For j = 0 To TE_GRID
		For i = 0 To TE_GRID
			h# = TeH(i + 1, j + 1)
			x# = n\x0 + i * stp : z# = n\z0 + j * stp
			v = AddVertex(s, x, h, z, x / 8, z / 8)
			nx# = TeH(i, j + 1) - TeH(i + 2, j + 1) : nz# = TeH(i + 1, j) - TeH(i + 1, j + 2) : ny# = stp * 2
			l# = Sqr(nx * nx + ny * ny + nz * nz)
			VertexNormal s, v, nx / l, ny / l, nz / l
			TeColour h, 1 - ny / l
			TeCityTint x, z
			; Forests darker; brighter overall, as the detail textures multiply it down.
			fo# = 1 - TeForest(x, z) * 0.35
			VertexColor s, v, JourneyClamp(TeR * 1.45 * fo), JourneyClamp(TeG * 1.45 * fo), JourneyClamp(TeB * 1.45 * fo)
		Next
	Next
	For j = 0 To TE_GRID - 1
		For i = 0 To TE_GRID - 1
			v = j * (TE_GRID + 1) + i
			AddTriangle s, v, v + TE_GRID + 1, v + 1
			AddTriangle s, v + 1, v + TE_GRID + 1, v + TE_GRID + 2
		Next
	Next
	; Skirts: every edge goes down by a little of the chunk's size, so that no gap shows where a finer chunk meets a coarser one.
	drop# = stp * 1.5
	For e = 0 To 3
		For k = 0 To TE_GRID - 1
			Select e
				Case 0 : a = k : b = k + 1
				Case 1 : a = TE_GRID * (TE_GRID + 1) + k + 1 : b = TE_GRID * (TE_GRID + 1) + k
				Case 2 : a = (k + 1) * (TE_GRID + 1) : b = k * (TE_GRID + 1)
				Default : a = k * (TE_GRID + 1) + TE_GRID : b = (k + 1) * (TE_GRID + 1) + TE_GRID
			End Select
			va = AddVertex(s, VertexX(s, a), VertexY(s, a) - drop, VertexZ(s, a), VertexU(s, a), VertexV(s, a))
			vb = AddVertex(s, VertexX(s, b), VertexY(s, b) - drop, VertexZ(s, b), VertexU(s, b), VertexV(s, b))
			VertexColor s, va, VertexRed(s, a), VertexGreen(s, a), VertexBlue(s, a)
			VertexColor s, vb, VertexRed(s, b), VertexGreen(s, b), VertexBlue(s, b)
			VertexNormal s, va, 0, 1, 0 : VertexNormal s, vb, 0, 1, 0
			AddTriangle s, a, b, vb : AddTriangle s, a, vb, va
		Next
	Next
	EntityTexture n\mesh, te_detail, 0, 0
	EntityTexture n\mesh, te_macro, 0, 1
	EntityFX n\mesh, 2
	te_tris = te_tris + CountTriangles(s)
	saved = BenchState
	BenchSeedRnd Int(n\x0 * 3.1 + n\z0 * 7.7) Xor (4242 + n\level)
	If n\level = TE_LEVELS Then
		; Trees in the forests, bushes and rocks in the meadows (modelled, from their own seed), on the finest chunks only. A tree is
		; a card in one mesh for the whole chunk, until the chunk is near enough for a copy of its model, coarse or full (TeTreeLod):
		; even coarse, thousands of modelled trees drew hundreds of millions of triangles a frame.
		n\cardm = CreateMesh(n\mesh)
		cs = CreateSurface(n\cardm)
		For t = 1 To te_scatter
			x# = n\x0 + BenchRnd(0, n\size) : z# = n\z0 + BenchRnd(0, n\size)
			h# = TeHeight(x, z)
			dx# = x - TE_CITYX : dz# = z - TE_CITYZ
			If h > 8 And h < 1400 And dx * dx + dz * dz > TE_CITYR * TE_CITYR * 1.4 Then
				k = -1
				If BenchRnd(0, 1) < TeForest(x, z) Then
					k = JourneyRndInt(0, 2)
				Else
					c# = BenchRnd(0, 1)
					If c < 0.12 Then k = 3 Else If c < 0.16 Then k = 4
				EndIf
				If k >= 0 And k < 3 And SpHidden("near-trees") Then k = -1
				If k >= 3 And SpHidden("bushes") Then k = -1
				If k >= 0 Then
					yaw# = BenchRnd(0, 360) : sc# = BenchRnd(0.8, 1.25)
					tr.TeTreeAt = New TeTreeAt
					tr\kind = k : tr\x = x : tr\y = h - 0.5 : tr\z = z : tr\yaw = yaw : tr\scale = sc
					tr\nxt = n\trees : n\trees = tr
					If k < 3 Then TeCross cs, x, h - 1, z, 13 * sc, 22 * sc, yaw, 70, 115, 60
					te_trees = te_trees + 1
				EndIf
			EndIf
		Next
		EntityTexture n\cardm, te_cardtex
		EntityFX n\cardm, 2 + 16
		n\carded = True
	EndIf
	If n\level = TE_LEVELS Then
		; Grass, flowering where there is no forest.
		fol = CreateMesh(n\mesh)
		fs = CreateSurface(fol)
		For t = 1 To Int(160 * JourneyDetail * TE_GPU * TE_TUFTS) + 8
			x# = n\x0 + BenchRnd(0, n\size) : z# = n\z0 + BenchRnd(0, n\size)
			h# = TeHeight(x, z)
			dx# = x - TE_CITYX : dz# = z - TE_CITYZ
			If h > 4 And h < 1300 And dx * dx + dz * dz > TE_CITYR * TE_CITYR * 1.2 Then
				r = 255 : g = 255 : b = 255
				If TeForest(x, z) < 0.3 And JourneyRndInt(0, 3) = 0 Then
					Select JourneyRndInt(0, 3)
						Case 0 : r = 255 : g = 120 : b = 120
						Case 1 : r = 255 : g = 240 : b = 110
						Case 2 : r = 240 : g = 240 : b = 255
						Default : r = 210 : g = 140 : b = 255
					End Select
				EndIf
				If SpHidden("grass") = False Then
					TeCross fs, x, h - 0.2, z, BenchRnd(1.2, 2.4), BenchRnd(0.7, 1.6), BenchRnd(0, 180), r, g, b
					te_grass = te_grass + 1
				EndIf
			EndIf
		Next
		EntityTexture fol, te_bladetex
		EntityFX fol, 2 + 16
	ElseIf n\level >= TE_LEVELS - 4 And n\level < TE_LEVELS Then
		; Cards of trees: what a forest is from afar (as dense as the trees, fewer on the coarsest level).
		fol = CreateMesh(n\mesh)
		fs = CreateSurface(fol)
		count = Int(n\size * n\size / 150.0 * JourneyDetail * TE_GPU * TE_TREECARDS) + 4
		If count > 6000 Then count = 6000
		For t = 1 To count
			x# = n\x0 + BenchRnd(0, n\size) : z# = n\z0 + BenchRnd(0, n\size)
			If BenchRnd(0, 1) < TeForest(x, z) Then
				h# = TeHeight(x, z)
				dx# = x - TE_CITYX : dz# = z - TE_CITYZ
				If h > 8 And h < 1400 And dx * dx + dz * dz > TE_CITYR * TE_CITYR * 1.4 Then
					ht# = BenchRnd(16, 26)
					If SpHidden("far-forest") = False Then
						; Nobody can tell a cross from a single, wider quad on the two coarsest levels, and it has half the vertices.
						If n\level < TE_LEVELS - 2 Then planes = 1 : wide# = 0.85 Else planes = 2 : wide# = 0.6
						TeCross fs, x, h - 1, z, ht * wide, ht, BenchRnd(0, 180), 70, 115, 60, planes
						te_cards = te_cards + 1
					EndIf
				EndIf
			EndIf
		Next
		EntityTexture fol, te_cardtex
		EntityFX fol, 2 + 16
	EndIf
	BenchState = saved
	HideEntity n\mesh
	n\built = True : n\shown = False
	te_built = te_built + 1
	; What it cost out of the budget of the frame: the chunk and what grows on it (so that no frame builds many forests at once).
	te_budget = te_budget - 1 - (te_trees - trees0) / 30.0 - (te_cards - cards0) / 600.0 - (te_grass - grass0) / 300.0
End Function

; Frees the meshes of the children of n and below, and the children.
Function TeFreeBelow(n.TeNode)
	If n\c0 = Null Then Return
	TeFree n\c0 : TeFree n\c1 : TeFree n\c2 : TeFree n\c3
	n\c0 = Null : n\c1 = Null : n\c2 = Null : n\c3 = Null
End Function

Function TeFree(n.TeNode)
	TeFreeBelow n
	While n\trees <> Null
		tr.TeTreeAt = n\trees : n\trees = tr\nxt
		Delete tr
	Wend
	If n\built Then
		te_tris = te_tris - CountTriangles(GetSurface(n\mesh, 1))
		FreeEntity n\mesh
		te_freed = te_freed + 1
	EndIf
	Delete n
End Function

Function TeShow(n.TeNode, shown)
	If n\built = False Then Return
	If shown <> n\shown Then
		If shown Then ShowEntity n\mesh Else HideEntity n\mesh
		n\shown = shown
	EndIf
	If shown Then te_shown = te_shown + 1
End Function

; Hides n and everything below it (a chunk that is not needed at all, as its parent is drawn).
Function TeHideAll(n.TeNode)
	TeShow n, False
	If n\c0 <> Null Then TeHideAll n\c0 : TeHideAll n\c1 : TeHideAll n\c2 : TeHideAll n\c3
End Function

; Whether n and its subtree can draw the ground of n now: it is built, or its four children can.
Function TeReady(n.TeNode)
	If n\built Then Return True
	If n\c0 = Null Then Return False
	Return TeReady(n\c0) And TeReady(n\c1) And TeReady(n\c2) And TeReady(n\c3)
End Function

; A child that is waiting for its siblings: hidden, built when the budget allows.
Function TePrepare(n.TeNode)
	TeHideAll n
	If n\built = False And te_budget > 0 Then TeBuild n
End Function

; Walks the tree: decides what is split, builds what is missing (within the budget), shows the chunks that draw the ground.
Function TeWalk(n.TeNode, cx#, cy#, cz#)
	n\used = True
	half# = n\size / 2
	dx# = Abs(cx - (n\x0 + half)) - half : dz# = Abs(cz - (n\z0 + half)) - half
	If dx < 0 Then dx = 0
	If dz < 0 Then dz = 0
	dy# = cy - TE_TOP
	If dy < 0 Then dy = 0
	d# = Sqr(dx * dx + dy * dy + dz * dz)
	split = n\level < TE_LEVELS And d < n\size * te_split
	; A chunk that is not built yet keeps drawing through its children while they are there.
	If split = False And n\built = False And n\c0 <> Null Then split = True
	If n\built = False And te_budget > 0 And (split = False Or TeReady(n) = False) Then TeBuild n
	If split Then
		If n\c0 = Null Then
			n\c0 = TeNew(n\x0, n\z0, half, n\level + 1) : n\c1 = TeNew(n\x0 + half, n\z0, half, n\level + 1)
			n\c2 = TeNew(n\x0, n\z0 + half, half, n\level + 1) : n\c3 = TeNew(n\x0 + half, n\z0 + half, half, n\level + 1)
		EndIf
		If TeReady(n\c0) And TeReady(n\c1) And TeReady(n\c2) And TeReady(n\c3) Then
			TeShow n, False
			TeWalk n\c0, cx, cy, cz : TeWalk n\c1, cx, cy, cz : TeWalk n\c2, cx, cy, cz : TeWalk n\c3, cx, cy, cz
		Else
			; Not ready yet: this chunk draws, the children are built in the background.
			TeShow n, True
			TePrepare n\c0 : TePrepare n\c1 : TePrepare n\c2 : TePrepare n\c3
		EndIf
	Else
		TeShow n, True
		TeFreeBelow n
	EndIf
End Function

; The clouds: layers stacked over each other between 7 and 8.3 km up, each one quad over the whole ground with a texture of cloud
; cover (one noise for all). One layer is the cover as it is; the ones farther above and below it take more noise away, so the
; clouds thin out towards their tops and bottoms (the trick Stranded 2.5 uses for its volumetric looking clouds). Lit warm on top.
Const TE_CLOUDLAYERS = 8, TE_CLOUDBASE = 2
Dim TeCloudLayer(TE_CLOUDLAYERS - 1)

Function TeCloudCreate()
	size = JourneyPow2(Int(512 * Sqr(JourneyDetail * TE_GPU)))
	If size < 128 Then size = 128
	For k = 0 To TE_CLOUDLAYERS - 1
		tex = CreateTexture(size, size, 1 + 2 + 16 + 32)
		buffer = TextureBuffer(tex)
		LockBuffer buffer
		off# = Abs(k - TE_CLOUDBASE)
		For y = 0 To size - 1
			For x = 0 To size - 1
				n# = JourneyFractal(x * 8.0 / size + 40, y * 8.0 / size + 70, 5)
				mn# = JourneyNoise(x * 40.0 / size + k * 5.3, y * 40.0 / size + k * 2.9)
				t# = 0.5 + off * 0.03 + off * mn * 0.05
				a = JourneyClamp((n - t) * 1400)
				WritePixelFast x, y, (a Shl 24) Or $FFFFFF, buffer
			Next
		Next
		UnlockBuffer buffer
		m = CreateMesh(JourneyScene)
		s = CreateSurface(m)
		ly# = 7000 + k * 180
		AddVertex s, -TE_HALF, ly, -TE_HALF, 0, 0 : AddVertex s, TE_HALF, ly, -TE_HALF, 1, 0
		AddVertex s, TE_HALF, ly, TE_HALF, 1, 1 : AddVertex s, -TE_HALF, ly, TE_HALF, 0, 1
		AddTriangle s, 0, 2, 1 : AddTriangle s, 0, 3, 2
		EntityTexture m, tex
		lit = 175 + k * 11
		EntityColor m, lit + 20, lit, lit * 0.95
		EntityFX m, 1 + 16
		HideEntity m
		TeCloudLayer(k) = m
	Next
End Function

; The waves of the sea near the camera: the grid snapped to its own spacing under the camera, every vertex moved by four waves (their
; height and their slope for the normal), on the CPU every frame.
Function TeWaves(cx#, cz#)
	sp# = TE_WAVESIZE / te_waven
	gx# = Floor(cx / sp) * sp : gz# = Floor(cz / sp) * sp
	PositionEntity te_wave, gx, 0, gz
	t# = te_frame * 3.0
	v = 0
	For j = 0 To te_waven
		z# = gz + j * sp - TE_WAVESIZE / 2
		For i = 0 To te_waven
			x# = gx + i * sp - TE_WAVESIZE / 2
			p1# = x * 6 + z * 2 + t : p2# = x * -2 + z * 5 + t * 0.8 : p3# = x * 11 - z * 9 + t * 1.7 : p4# = x * 3 + z * 13 - t * 1.3
			y# = Sin(p1) * 0.9 + Sin(p2) * 0.7 + Sin(p3) * 0.25 + Sin(p4) * 0.2
			dx# = Cos(p1) * 0.9 * 6 - Cos(p2) * 0.7 * 2 + Cos(p3) * 0.25 * 11 + Cos(p4) * 0.2 * 3
			dz# = Cos(p1) * 0.9 * 2 + Cos(p2) * 0.7 * 5 - Cos(p3) * 0.25 * 9 + Cos(p4) * 0.2 * 13
			dx = dx * 0.01745 : dz = dz * 0.01745
			VertexCoords te_wavesurf, v, i * sp - TE_WAVESIZE / 2, y, j * sp - TE_WAVESIZE / 2
			l# = Sqr(dx * dx + 1 + dz * dz)
			VertexNormal te_wavesurf, v, -dx / l, 1 / l, -dz / l
			v = v + 1
		Next
	Next
	te_wavesteps = te_wavesteps + 1
End Function

; One frame of the ground: on (it is in reach) walks the tree, or frees it all; the clouds near the camera; the sea.
Function TerrainUpdate(on)
	te_on = on
	te_frame = te_frame + 1
	If on = False Then
		If te_root <> Null Then TeFree te_root : te_root = Null
		For k = 0 To TE_CLOUDLAYERS - 1
			HideEntity TeCloudLayer(k)
		Next
		HideEntity te_water : HideEntity te_wave
		Return
	EndIf
	If te_root = Null Then te_root = TeNew(-TE_HALF, -TE_HALF, TE_HALF * 2, 0)
	; The camera in the scene's coordinates (the scene may be moved to another sector, JourneyOrigin).
	cx# = EntityX(sp_cam, True) + JourneyOrX : cy# = EntityY(sp_cam, True) + JourneyOrY : cz# = EntityZ(sp_cam, True) + JourneyOrZ
	te_budget = 8 * JourneyScale * TE_CPU + 2
	te_shown = 0
	TeWalk te_root, cx, cy, cz
	TeTreeLod cx, cy, cz
	; The sea is one plane out to the local camera's far plane, where it ends in a straight edge. While the orbit layer still draws
	; the planet (sp_sky), that edge would cut across the planet's ground, so the sea shows once the orbit layer is off.
	If SpHidden("sea") Or sp_sky Then HideEntity te_water Else ShowEntity te_water
	PositionEntity te_water, cx, -2.5, cz
	If cy < 6000 And SpHidden("sea") = False Then
		ShowEntity te_wave
		TeWaves cx, cz
	Else
		HideEntity te_wave
	EndIf
	For k = 0 To TE_CLOUDLAYERS - 1
		If SpHidden("clouds") Then HideEntity TeCloudLayer(k) Else ShowEntity TeCloudLayer(k)
	Next
	te_clouds = TE_CLOUDLAYERS
End Function

; Tree tr of chunk n gets a copy of its model at level lod (0 full, 1 coarse), or none (-1): only the one that is drawn exists.
Function TeTreeSet(n.TeNode, tr.TeTreeAt, lod)
	If tr\ent <> 0 Then
		If tr\lod = lod Then Return
		FreeEntity tr\ent
		tr\ent = 0
	EndIf
	If lod < 0 Then Return
	tr\ent = CopyEntity(TeTree(tr\kind, lod), n\mesh)
	tr\lod = lod
	PositionEntity tr\ent, tr\x, tr\y, tr\z
	RotateEntity tr\ent, 0, tr\yaw, 0
	ScaleEntity tr\ent, tr\scale, tr\scale, tr\scale
	ShowEntity tr\ent
End Function

; The trees of the shown finest chunks: as cards beyond te_cardd of the camera, modelled nearer, in full detail within te_near (a
; full model has up to a hundred thousand triangles, a coarse one up to twelve thousand; thousands of them drew hundreds of millions of
; triangles a frame).
Function TeTreeLod(cx#, cy#, cz#)
	te_fulltrees = 0 : te_modelchunks = 0
	For n.TeNode = Each TeNode
		If n\cardm <> 0 And n\shown Then
			half# = n\size / 2
			dx# = Abs(cx - (n\x0 + half)) - half : dz# = Abs(cz - (n\z0 + half)) - half
			If dx < 0 Then dx = 0
			If dz < 0 Then dz = 0
			dy# = cy - TE_TOP
			If dy < 0 Then dy = 0
			d2# = dx * dx + dz * dz + dy * dy
			; Cards while far, the models while near.
			carded = d2 > te_cardd * te_cardd
			near = carded = False And d2 < te_near * te_near
			If near Or n\nearon Or carded <> n\carded Then
				If carded Then ShowEntity n\cardm Else HideEntity n\cardm
				tr.TeTreeAt = n\trees
				While tr <> Null
					lod = 1
					If carded Then lod = -1
					If near Then
						ex# = tr\x - cx : ey# = tr\y - cy : ez# = tr\z - cz
						If ex * ex + ey * ey + ez * ez < te_near * te_near Then lod = 0 : te_fulltrees = te_fulltrees + 1
					EndIf
					TeTreeSet n, tr, lod
					tr = tr\nxt
				Wend
				n\carded = carded : n\nearon = near
			EndIf
			If carded = False Then te_modelchunks = te_modelchunks + 1
		EndIf
	Next
End Function

; The glow of the air heated in front of the ship, while it comes in fast (heat 0 to 1).
Function TerrainHeat(heat#)
	If heat > 0 Then
		For k = 1 To Int(heat * 12 * JourneyScale * TE_CPU) + 1
			TFormPoint BenchRnd(-4, 4), BenchRnd(-3, 3), 10 + BenchRnd(0, 6), sp_ship, 0
			JourneyPsEmit te_heat, 1, TFormedX(), TFormedY(), TFormedZ(), 0.3, 0.2
		Next
	EndIf
	JourneyPsUpdate te_heat, sp_cam
End Function

Function TerrainResult$()
	Return " chunks_built=" + te_built + " chunks_freed=" + te_freed + " chunks_shown=" + te_shown + " ground_tris=" + te_tris + " trees=" + te_trees + " full_trees=" + te_fulltrees + " model_chunks=" + te_modelchunks + " cards=" + te_cards + " grass=" + te_grass + " waves=" + te_wavesteps + " clouds=" + te_clouds
End Function

Function TerrainFree()
	Delete Each TeNode
	Delete Each TeTreeAt
	te_root = Null
End Function
