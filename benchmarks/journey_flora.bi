; Plants and rocks made in code, the way tree generators build them: a trunk and branches as tubes that bend and taper, branches on
; branches, cards of leaves at the tips, ferns as curved fronds of leaflets, rocks as lumpy spheres. Bark and rock have the three
; layers of JourneyMaterial (normal map, colour, baked ambient occlusion) and ambient occlusion in the vertex colours as well (darker
; at the foot and inside the crown). A species is built at two levels of detail from the same random numbers, so both have the same
; shape: level 0 with every ring and leaf (about 20000 to 60000 triangles), level 1 with few.

Const FLORA_OAK = 0, FLORA_PINE = 1, FLORA_BIRCH = 2, FLORA_DEAD = 3, FLORA_BUSH = 4, FLORA_FERN = 5, FLORA_ROCK = 6
Const FLORA_SPECIES = 7

Global FloraState
Global FloraMesh, FloraBarkSurf, FloraLeafSurf, FloraBarkBrush, FloraLeafBrush
Global FloraSides, FloraRings, FloraLeaves#, FloraLeafSize#, FloraTris

; Random numbers of their own, so that building plants does not change the random numbers of the segment.
Function FloraSeed(s)
	FloraState = s
End Function

Function FloraRnd#(low#, high#)
	FloraState = FloraState * 1103515245 + 12345
	v = (FloraState Shr 8) And $FFFFFF
	Return low + (high - low) * v / 16777216.0
End Function

; The surface to add n vertices and tris triangles to: a new one when the current one would pass 65000 vertices, or the triangles that
; the original draws of a surface (JourneySurfaceMax). Bark has more triangles than vertices.
Function FloraBark(n, tris)
	If FloraBarkSurf = 0 Then FloraBarkSurf = CreateSurface(FloraMesh, FloraBarkBrush)
	If CountVertices(FloraBarkSurf) + n > 65000 Or CountTriangles(FloraBarkSurf) + tris > JourneySurfaceMax() Then FloraBarkSurf = CreateSurface(FloraMesh, FloraBarkBrush)
	Return FloraBarkSurf
End Function

; The same for leaves, which have fewer triangles than vertices.
Function FloraLeafs(n)
	If FloraLeafSurf = 0 Then FloraLeafSurf = CreateSurface(FloraMesh, FloraLeafBrush)
	If CountVertices(FloraLeafSurf) + n > 65000 Then FloraLeafSurf = CreateSurface(FloraMesh, FloraLeafBrush)
	Return FloraLeafSurf
End Function

; A tube from x0, y0, z0 to x1, y1, z1, radius r0 to r1, ambient occlusion ao0 to ao1 (0 dark, 1 none), texture v from v0 on.
Global FloraUX#, FloraUY#, FloraUZ#, FloraWX#, FloraWY#, FloraWZ#
Function FloraFrame(dx#, dy#, dz#)
	; Two directions across dx, dy, dz (a unit vector).
	If Abs(dy) < 0.9 Then
		ux# = dz : uy# = 0 : uz# = -dx
	Else
		ux# = 0 : uy# = -dz : uz# = dy
	EndIf
	l# = Sqr(ux * ux + uy * uy + uz * uz)
	FloraUX = ux / l : FloraUY = uy / l : FloraUZ = uz / l
	FloraWX = dy * FloraUZ - dz * FloraUY : FloraWY = dz * FloraUX - dx * FloraUZ : FloraWZ = dx * FloraUY - dy * FloraUX
End Function

Function FloraTube(x0#, y0#, z0#, x1#, y1#, z1#, r0#, r1#, ao0#, ao1#, v0#)
	dx# = x1 - x0 : dy# = y1 - y0 : dz# = z1 - z0
	l# = Sqr(dx * dx + dy * dy + dz * dz)
	If l < 0.0001 Then Return
	dx = dx / l : dy = dy / l : dz = dz / l
	FloraFrame dx, dy, dz
	sides = FloraSides : rings = FloraRings
	surf = FloraBark((sides + 1) * (rings + 1), 2 * sides * rings)
	b = CountVertices(surf)
	For j = 0 To rings
		t# = Float(j) / rings
		r# = r0 + (r1 - r0) * t
		cx# = x0 + (x1 - x0) * t : cy# = y0 + (y1 - y0) * t : cz# = z0 + (z1 - z0) * t
		ao# = ao0 + (ao1 - ao0) * t
		c = 255 * ao
		For k = 0 To sides
			a# = k * 360.0 / sides
			nx# = FloraUX * Cos(a) + FloraWX * Sin(a) : ny# = FloraUY * Cos(a) + FloraWY * Sin(a) : nz# = FloraUZ * Cos(a) + FloraWZ * Sin(a)
			v = AddVertex(surf, cx + nx * r, cy + ny * r, cz + nz * r, Float(k) / sides * 2, v0 + t * l * 0.5)
			VertexNormal surf, v, nx, ny, nz
			VertexColor surf, v, c, c, c
		Next
	Next
	For j = 0 To rings - 1
		For k = 0 To sides - 1
			v = b + j * (sides + 1) + k
			AddTriangle surf, v, v + sides + 1, v + 1
			AddTriangle surf, v + 1, v + sides + 1, v + sides + 2
			FloraTris = FloraTris + 2
		Next
	Next
End Function

; A card of leaves at x, y, z, facing a random way, size s, ambient occlusion ao, tinted r, g, b.
Function FloraLeaf(x#, y#, z#, s#, ao#, r, g, b)
	dx# = FloraRnd(-1, 1) : dy# = FloraRnd(-0.3, 1) : dz# = FloraRnd(-1, 1)
	l# = Sqr(dx * dx + dy * dy + dz * dz) + 0.0001
	FloraFrame dx / l, dy / l, dz / l
	surf = FloraLeafs(4)
	h# = s / 2
	v = AddVertex(surf, x - FloraUX * h - FloraWX * h, y - FloraUY * h - FloraWY * h, z - FloraUZ * h - FloraWZ * h, 0, 1)
	AddVertex surf, x + FloraUX * h - FloraWX * h, y + FloraUY * h - FloraWY * h, z + FloraUZ * h - FloraWZ * h, 1, 1
	AddVertex surf, x + FloraUX * h + FloraWX * h, y + FloraUY * h + FloraWY * h, z + FloraUZ * h + FloraWZ * h, 1, 0
	AddVertex surf, x - FloraUX * h + FloraWX * h, y - FloraUY * h + FloraWY * h, z - FloraUZ * h + FloraWZ * h, 0, 0
	For k = 0 To 3
		VertexNormal surf, v + k, dx / l, dy / l, dz / l
		VertexColor surf, v + k, r * ao, g * ao, b * ao
	Next
	AddTriangle surf, v, v + 1, v + 2
	AddTriangle surf, v, v + 2, v + 3
	FloraTris = FloraTris + 2
End Function

; A branch from x, y, z along dx, dy, dz (unit), in three bending pieces, with branches of its own and leaves at the tips.
; droop pulls it down (pines), spread is how far children turn away, kids how many children, depth how many levels are left.
Function FloraBranch(x#, y#, z#, dx#, dy#, dz#, length#, radius#, depth, kids, spread#, droop#, leafy, ao#, cr, cg, cb)
	px# = x : py# = y : pz# = z
	r# = radius
	For piece = 1 To 3
		dx = dx + FloraRnd(-0.25, 0.25) : dy = dy + FloraRnd(-0.15, 0.2) - droop : dz = dz + FloraRnd(-0.25, 0.25)
		l# = Sqr(dx * dx + dy * dy + dz * dz)
		dx = dx / l : dy = dy / l : dz = dz / l
		nx# = px + dx * length / 3 : ny# = py + dy * length / 3 : nz# = pz + dz * length / 3
		FloraTube px, py, pz, nx, ny, nz, r, r * 0.8, ao, ao + 0.05, 0
		; Children from this piece.
		If depth > 0 And piece > 1 Then
			For c = 1 To kids
				If FloraRnd(0, 1) < 0.5 Then
					FloraFrame dx, dy, dz
					a# = FloraRnd(0, 360) : tilt# = spread * FloraRnd(0.7, 1.2)
					cdx# = dx * Cos(tilt) + (FloraUX * Cos(a) + FloraWX * Sin(a)) * Sin(tilt)
					cdy# = dy * Cos(tilt) + (FloraUY * Cos(a) + FloraWY * Sin(a)) * Sin(tilt)
					cdz# = dz * Cos(tilt) + (FloraUZ * Cos(a) + FloraWZ * Sin(a)) * Sin(tilt)
					t# = FloraRnd(0.2, 1)
					FloraBranch px + (nx - px) * t, py + (ny - py) * t, pz + (nz - pz) * t, cdx, cdy, cdz, length * 0.62, r * 0.55, depth - 1, kids, spread, droop, leafy, ao + 0.12, cr, cg, cb
				EndIf
			Next
		EndIf
		px = nx : py = ny : pz = nz
		r = r * 0.8
	Next
	; Leaves around the tip.
	If leafy And depth <= 1 Then
		n = Int(FloraLeaves * (2 - depth))
		For k = 1 To n
			s# = FloraLeafSize * FloraRnd(0.7, 1.2)
			FloraLeaf px + FloraRnd(-1, 1) * length * 0.4, py + FloraRnd(-0.5, 1) * length * 0.3, pz + FloraRnd(-1, 1) * length * 0.4, s, ao + FloraRnd(0, 0.3), cr, cg, cb
		Next
	EndIf
End Function

; A fern: fronds that arch out of the middle, each a curved row of leaflet cards.
Function FloraFern(fronds, leaflets)
	For f = 1 To fronds
		a# = f * 360.0 / fronds + FloraRnd(-10, 10)
		len# = FloraRnd(0.8, 1.3)
		For k = 0 To leaflets - 1
			t# = Float(k) / leaflets
			r# = len * t
			h# = Sin(t * 150) * 0.45 * len
			x# = Cos(a) * r : z# = Sin(a) * r
			s# = 0.18 * (1 - t * 0.7)
			For side = -1 To 1 Step 2
				lx# = x - Sin(a) * side * s * 0.6 : lz# = z + Cos(a) * side * s * 0.6
				FloraLeaf lx, h, lz, s, 0.55 + t * 0.45, 140, 210, 110
			Next
		Next
	Next
End Function

; A rock: a sphere of 6 x n x n squares, pushed in and out by value noise, darker where pushed in.
Function FloraRock(n)
	surf = FloraBark(6 * (n + 1) * (n + 1), 12 * n * n)
	For face = 0 To 5
		b = CountVertices(surf)
		For j = 0 To n
			For i = 0 To n
				u# = Float(i) / n * 2 - 1 : v# = Float(j) / n * 2 - 1
				Select face
					Case 0 : x# = 1 : y# = v : z# = -u
					Case 1 : x# = -1 : y# = v : z# = u
					Case 2 : x# = u : y# = 1 : z# = -v
					Case 3 : x# = u : y# = -1 : z# = v
					Case 4 : x# = u : y# = v : z# = 1
					Default : x# = -u : y# = v : z# = -1
				End Select
				l# = Sqr(x * x + y * y + z * z)
				x = x / l : y = y / l : z = z / l
				bump# = JourneyFractal(x * 2 + 7, y * 2 + z * 1.7 + 3, 4)
				r# = 0.7 + bump * 0.6
				vv = AddVertex(surf, x * r * 1.3, y * r * 0.8, z * r, Float(i) / n * 2, Float(j) / n * 2)
				c = 255 * (0.45 + bump * 0.55)
				VertexColor surf, vv, c, c, c
			Next
		Next
		For j = 0 To n - 1
			For i = 0 To n - 1
				vv = b + j * (n + 1) + i
				AddTriangle surf, vv, vv + n + 1, vv + 1
				AddTriangle surf, vv + 1, vv + n + 1, vv + n + 2
				FloraTris = FloraTris + 2
			Next
		Next
	Next
End Function

; Builds one species at level of detail lod (0 full, 1 coarse), hidden, as a mesh standing on its origin.
Function FloraBuild(species, lod, seed, leaves)
	FloraSeed seed
	FloraMesh = CreateMesh(JourneyScene)
	FloraBarkSurf = 0 : FloraLeafSurf = 0
	kind = TEX_BARK
	If species = FLORA_ROCK Then kind = TEX_ROCK
	JourneyMaterial kind, 128
	FloraBarkBrush = CreateBrush()
	For layer = 0 To 2
		BrushTexture FloraBarkBrush, JourneyMatTex(kind, layer), 0, layer
	Next
	BrushFX FloraBarkBrush, 2
	Select species
		Case FLORA_BIRCH : BrushColor FloraBarkBrush, 255, 250, 235
		Case FLORA_DEAD : BrushColor FloraBarkBrush, 170, 165, 160
	End Select
	FloraLeafBrush = CreateBrush()
	If leaves <> 0 Then BrushTexture FloraLeafBrush, leaves
	BrushFX FloraLeafBrush, 2 + 16
	If lod = 0 Then
		FloraSides = 14 : FloraRings = 4 : FloraLeaves = 24 : FloraLeafSize = 0.9
	Else
		FloraSides = 5 : FloraRings = 1 : FloraLeaves = 5 : FloraLeafSize = 1.9
	EndIf
	FloraTris = 0
	Select species
		Case FLORA_OAK
			FloraBranch 0, 0, 0, 0, 1, 0, 6, 0.5, 4, 3, 50, 0, True, 0.35, 120, 200, 100
		Case FLORA_PINE
			; A straight trunk and whorls of drooping branches, shorter towards the top.
			FloraTube 0, 0, 0, 0, 16, 0, 0.4, 0.05, 0.35, 0.9, 0
			For w = 0 To 10
				h# = 3 + w * 1.2
				For k = 0 To 5
					a# = k * 60 + w * 23
					FloraBranch 0, h, 0, Cos(a), -0.1, Sin(a), (1 - w / 12.0) * 5 + 0.6, 0.09, 1, 3, 40, 0.1, True, 0.45, 70, 130, 80
				Next
			Next
		Case FLORA_BIRCH
			FloraBranch 0, 0, 0, 0, 1, 0, 9, 0.28, 3, 4, 32, -0.05, True, 0.4, 170, 220, 120
		Case FLORA_DEAD
			FloraBranch 0, 0, 0, 0, 1, 0, 6, 0.45, 4, 3, 55, 0, False, 0.3, 0, 0, 0
		Case FLORA_BUSH
			For k = 0 To 7
				a# = k * 45
				FloraBranch 0, 0, 0, Cos(a) * 0.6, 1, Sin(a) * 0.6, 1.4, 0.06, 2, 3, 40, 0, True, 0.3, 110, 180, 90
			Next
		Case FLORA_FERN
			If lod = 0 Then FloraFern 14, 18 Else FloraFern 7, 6
		Case FLORA_ROCK
			If lod = 0 Then FloraRock 48 Else FloraRock 8
	End Select
	FreeBrush FloraBarkBrush : FreeBrush FloraLeafBrush
	HideEntity FloraMesh
	Return FloraMesh
End Function
