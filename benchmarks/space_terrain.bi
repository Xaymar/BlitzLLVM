; The ground of Arden (local layer, 1 unit = 1 m): a square of 82 km cut into a quadtree of chunks, from one of 82 km down to 320 m.
; Every frame the tree is walked from the top: a chunk near the camera (for its size) is split into its four children, a far one
; is drawn as it is. Chunks are built when they are first needed, a few per frame (the height of every vertex from fractal noise,
; normals from the heights around it, colours by height and slope, skirts that hide the cracks between levels), and freed when they are
; no longer needed. Until its four children are built, a chunk stays as it is: what is near sharpens over a few frames, as in games
; that stream their worlds. The finest two levels carry trees and rocks.
;
; Over it: the sea (a plane), clouds (crossed quads, streamed in chunks of 8 km) and, while the ship comes down, the glow of the heat
; of entering the air.

Const TE_CPU# = 1.0                  ; chunks built per frame (times the scale)
Const TE_GPU# = 1.0                  ; how near chunks split (times the detail); trees per chunk
Const TE_HALF# = 40960.0
Const TE_LEVELS = 8
Const TE_GRID = 24
Const TE_TOP# = 1900.0
Const TE_CITYX# = 12000.0, TE_CITYZ# = 0.0, TE_CITYR# = 2200.0, TE_CITYH# = 260.0
Const TE_CLOUD# = 8192.0

Global te_on, te_root.TeNode, te_tex, te_water, te_built, te_freed, te_live, te_shown, te_budget, te_split#, te_tris
Global te_clouds, te_cloudtex, te_heat.JourneyPs, te_trees, te_scatter
Dim TeH#(TE_GRID + 2, TE_GRID + 2)
Dim TeTree(3, 1)
Dim TeCloudMesh(19, 19)

Type TeNode
	Field x0#, z0#, size#, level
	Field mesh, built, shown
	Field c0.TeNode, c1.TeNode, c2.TeNode, c3.TeNode
	Field used
End Type

; The height of the ground at x, z: hills and ridged mountains, the sea below 0, a plateau for the city.
Function TeHeight#(x#, z#)
	n# = JourneyFractal(x * 0.00011 + 5, z * 0.00011 + 9, 6)
	r# = 1 - Abs(JourneyNoise(x * 0.0004 + 31, z * 0.0004 + 17) * 2 - 1)
	h# = n * n * 2600 - 420 + r * r * 380 * n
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

Function TerrainCreate()
	te_tex = JourneyTexture(TEX_GRASS, 256)
	ScaleTexture te_tex, 48, 48
	te_water = CreatePlane(4, JourneyScene)
	EntityColor te_water, 40, 90, 130
	EntityAlpha te_water, 0.75
	EntityShininess te_water, 0.7
	HideEntity te_water
	For k = 0 To 3
		Select k
			Case 0 : sp = FLORA_PINE
			Case 1 : sp = FLORA_OAK
			Case 2 : sp = FLORA_BIRCH
			Default : sp = FLORA_BUSH
		End Select
		For lod = 0 To 1
			TeTree(k, lod) = FloraBuild(sp, lod, 300 + k * 17, JourneyTexture(TEX_LEAVES, 128))
			ScaleMesh TeTree(k, lod), 2, 2, 2
		Next
	Next
	te_cloudtex = JourneyTexture(TEX_PARTICLE, 64)
	te_heat = JourneyPsCreate(Int(6000 * JourneyScale * TE_CPU) + 200, JourneyTexture(TEX_PARTICLE, 32), 3, 30, 1.5, 0.25, 0, 255, 140, 60)
	te_budget = Int(4 * JourneyScale * TE_CPU) + 1
	te_split = 1.7 * Sqr(JourneyDetail * TE_GPU)
	te_scatter = Int(30 * JourneyDetail * TE_GPU) + 2
	te_built = 0 : te_freed = 0 : te_trees = 0
End Function

Function TeNew.TeNode(x0#, z0#, size#, level)
	n.TeNode = New TeNode
	n\x0 = x0 : n\z0 = z0 : n\size = size : n\level = level
	Return n
End Function

; Builds the mesh of a chunk: the grid with its normals and colours, the skirts, and on the finest levels trees and rocks.
Function TeBuild(n.TeNode)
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
			v = AddVertex(s, x, h, z, x / 64, z / 64)
			nx# = TeH(i, j + 1) - TeH(i + 2, j + 1) : nz# = TeH(i + 1, j) - TeH(i + 1, j + 2) : ny# = stp * 2
			l# = Sqr(nx * nx + ny * ny + nz * nz)
			VertexNormal s, v, nx / l, ny / l, nz / l
			slope# = 1 - ny / l
			If h < 6 Then
				VertexColor s, v, 210, 200, 150
			ElseIf slope > 0.35 Or h > 1500 Then
				g = 150 - slope * 60
				If h > 1700 Then g = 245
				VertexColor s, v, g, g, g * 1.02
			Else
				VertexColor s, v, 120 + h * 0.05, 170 - h * 0.04, 90
			EndIf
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
	EntityTexture n\mesh, te_tex
	EntityFX n\mesh, 2
	te_tris = te_tris + CountTriangles(s)
	; Trees and rocks on the finest two levels, from the chunk's own seed.
	If n\level >= TE_LEVELS - 1 Then
		saved = BenchState
		BenchSeedRnd Int(n\x0 * 3.1 + n\z0 * 7.7) Xor 4242
		lod = TE_LEVELS - n\level
		For t = 1 To te_scatter
			x# = n\x0 + BenchRnd(0, n\size) : z# = n\z0 + BenchRnd(0, n\size)
			h# = TeHeight(x, z)
			dx# = x - TE_CITYX : dz# = z - TE_CITYZ
			If h > 10 And h < 1300 And dx * dx + dz * dz > TE_CITYR * TE_CITYR Then
				k = JourneyRndInt(0, 3)
				e = CopyEntity(TeTree(k, lod), n\mesh)
				PositionEntity e, x, h - 0.5, z, True
				TurnEntity e, 0, BenchRnd(0, 360), 0
				ShowEntity e
				te_trees = te_trees + 1
			EndIf
		Next
		BenchState = saved
	EndIf
	HideEntity n\mesh
	n\built = True : n\shown = False
	te_built = te_built + 1
End Function

; Frees the meshes of the children of n and below, and the children.
Function TeFreeBelow(n.TeNode)
	If n\c0 = Null Then Return
	TeFree n\c0 : TeFree n\c1 : TeFree n\c2 : TeFree n\c3
	n\c0 = Null : n\c1 = Null : n\c2 = Null : n\c3 = Null
End Function

Function TeFree(n.TeNode)
	TeFreeBelow n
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
	If n\built = False And te_budget > 0 Then TeBuild n : te_budget = te_budget - 1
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
	If n\built = False And te_budget > 0 And (split = False Or TeReady(n) = False) Then TeBuild n : te_budget = te_budget - 1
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

; The clouds: a grid of 20 x 20 chunks of 8 km over the ground, each a mesh of crossed quads made when the camera comes near.
Function TeCloud(i, j)
	m = CreateMesh(JourneyScene)
	s = CreateSurface(m)
	saved = BenchState
	BenchSeedRnd i * 31 + j * 977 + 5
	x0# = -TE_HALF + i * TE_CLOUD : z0# = -TE_HALF + j * TE_CLOUD
	For p = 1 To Int(12 * JourneyDetail * TE_GPU) + 2
		x# = x0 + BenchRnd(0, TE_CLOUD) : z# = z0 + BenchRnd(0, TE_CLOUD) : y# = BenchRnd(2600, 4200)
		w# = BenchRnd(400, 1200) : h# = w * 0.35
		For q = 0 To 2
			a# = q * 60 + BenchRnd(0, 60)
			dx# = Cos(a) * w : dz# = Sin(a) * w
			v = AddVertex(s, x - dx, y + h, z - dz, 0, 0) : AddVertex s, x + dx, y + h, z + dz, 1, 0
			AddVertex s, x + dx, y - h, z + dz, 1, 1 : AddVertex s, x - dx, y - h, z - dz, 0, 1
			For k = 0 To 3
				VertexColor s, v + k, 255, 255, 255, 0.55
			Next
			AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
		Next
	Next
	BenchState = saved
	EntityTexture m, te_cloudtex
	EntityFX m, 2 + 16 + 32
	te_clouds = te_clouds + 1
	Return m
End Function

; One frame of the ground: on (it is in reach) walks the tree, or frees it all; the clouds near the camera; the water under it.
Function TerrainUpdate(on)
	te_on = on
	If on = False Then
		If te_root <> Null Then TeFree te_root : te_root = Null
		For j = 0 To 19
			For i = 0 To 19
				If TeCloudMesh(i, j) <> 0 Then FreeEntity TeCloudMesh(i, j) : TeCloudMesh(i, j) = 0 : te_clouds = te_clouds - 1
			Next
		Next
		HideEntity te_water
		Return
	EndIf
	If te_root = Null Then te_root = TeNew(-TE_HALF, -TE_HALF, TE_HALF * 2, 0)
	cx# = EntityX(sp_cam, True) : cy# = EntityY(sp_cam, True) : cz# = EntityZ(sp_cam, True)
	te_budget = Int(4 * JourneyScale * TE_CPU) + 1
	te_shown = 0
	TeWalk te_root, cx, cy, cz
	ShowEntity te_water
	PositionEntity te_water, cx, 0, cz
	; Clouds within 3 chunks, made one per frame at most.
	ci = Int(Floor((cx + TE_HALF) / TE_CLOUD)) : cj = Int(Floor((cz + TE_HALF) / TE_CLOUD))
	made = False
	For j = 0 To 19
		For i = 0 To 19
			want = Abs(i - ci) <= 2 And Abs(j - cj) <= 2
			If want And TeCloudMesh(i, j) = 0 And made = False Then TeCloudMesh(i, j) = TeCloud(i, j) : made = True
			If want = False And TeCloudMesh(i, j) <> 0 Then FreeEntity TeCloudMesh(i, j) : TeCloudMesh(i, j) = 0 : te_clouds = te_clouds - 1
		Next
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
	Return " chunks_built=" + te_built + " chunks_freed=" + te_freed + " chunks_shown=" + te_shown + " ground_tris=" + te_tris + " trees=" + te_trees + " clouds=" + te_clouds
End Function

Function TerrainFree()
	Delete Each TeNode
	te_root = Null
End Function
