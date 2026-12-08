; The city on Arden up close: streets between the blocks (asphalt with lane markings, sidewalks with curbs, street lights).

Const CT_ROAD# = 5.0                 ; half the width of the asphalt
Const CT_WALK# = 3.0                 ; width of a sidewalk

Global ct_roadtex, ct_streets, ct_lamps

; The asphalt: dark, grainy, a dashed line down the middle and solid lines along the edges (u across, v along: 1 per 16 m).
Function CtRoadTexture()
	tex = CreateTexture(64, 128, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To 127
		For x = 0 To 63
			n# = JourneyNoise(x * 0.7 + 3, y * 0.7 + 11) * 0.6 + JourneyNoise(x * 0.11, y * 0.05) * 0.4
			c = 30 + n * 22
			r = c : g = c : b = c + 4
			If (x = 3 Or x = 60) Then r = 200 : g = 200 : b = 190
			If (x = 31 Or x = 32) And (y Mod 64) < 32 Then r = 230 : g = 190 : b = 60
			WritePixelFast x, y, JourneyRGB(r, g, b), buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

Function CityDetailCreate()
	ct_roadtex = CtRoadTexture()
	ct_streets = 0 : ct_lamps = 0
End Function

; The streets of chunk ci, cj into mesh parent: along the west and south edge of every cell, not over the plaza nor out of town.
; near: with sidewalks, curbs and street lights.
Function CtStreets(parent, ci, cj, near)
	m = CreateMesh(parent)
	s = CreateSurface(m)
	lamps = 0
	If near Then
		lamps = CreateMesh(parent)
		ls = CreateSurface(lamps)
	EndIf
	y# = TE_CITYH + 0.06
	For bj = 0 To CT_CHUNK - 1
		For bi = 0 To CT_CHUNK - 1
			i = ci * CT_CHUNK + bi : j = cj * CT_CHUNK + bj
			x0# = ct_x0 + i * CT_BLOCK : z0# = ct_z0 + j * CT_BLOCK
			For e = 0 To 1
				; e 0: along z at x0 (the west edge), e 1: along x at z0 (the south edge), short of the crossings.
				If e = 0 Then mx# = x0 : mz# = z0 + CT_BLOCK / 2 Else mx# = x0 + CT_BLOCK / 2 : mz# = z0
				dx# = mx - CT_PADX : dz# = mz - CT_PADZ
				d# = Sqr((mx - TE_CITYX) ^ 2 + (mz - TE_CITYZ) ^ 2)
				If dx * dx + dz * dz > 300 * 300 And d < TE_CITYR * 0.95 Then
					If e = 0 Then
						CtStreetPiece s, ls, near, x0, z0, 0, 1, CT_BLOCK, y
					Else
						CtStreetPiece s, ls, near, x0 + CT_ROAD + CT_WALK, z0, 1, 0, CT_BLOCK - 2 * (CT_ROAD + CT_WALK), y
					EndIf
				EndIf
			Next
		Next
	Next
	EntityTexture m, ct_roadtex
	EntityFX m, 2
	If lamps <> 0 Then
		EntityTexture lamps, ct_glow
		EntityBlend lamps, 3
		EntityFX lamps, 1 + 2 + 16
	EndIf
End Function

; A piece of street from x, z along ux, uz (0/1), len long: asphalt; near also sidewalks with curbs on both sides and street lights.
Function CtStreetPiece(s, ls, near, x#, z#, ux#, uz#, ln#, y#)
	; Across the street: (uz, -ux) rotated; for a street along z the left side is -x.
	px# = uz : pz# = ux
	ex# = x + ux * ln : ez# = z + uz * ln
	r = CT_ROAD
	v = AddVertex(s, x - px * r, y, z - pz * r, 0, 0) : AddVertex s, x + px * r, y, z + pz * r, 1, 0
	AddVertex s, ex + px * r, y, ez + pz * r, 1, ln / 16 : AddVertex s, ex - px * r, y, ez - pz * r, 0, ln / 16
	For q = 0 To 3
		VertexNormal s, v + q, 0, 1, 0 : VertexColor s, v + q, 255, 255, 255
	Next
	AddTriangle s, v, v + 3, v + 2 : AddTriangle s, v, v + 2, v + 1
	ct_streets = ct_streets + 1
	If near = False Then Return
	For side = -1 To 1 Step 2
		a# = CT_ROAD * side : b# = (CT_ROAD + CT_WALK) * side
		; Sidewalk top (0.18 up), grey pavement (from a corner of the asphalt texture: u, v of the dark grain), and the curb.
		v = AddVertex(s, x + px * a, y + 0.18, z + pz * a, 0.5, 0.1) : AddVertex s, x + px * b, y + 0.18, z + pz * b, 0.55, 0.1
		AddVertex s, ex + px * b, y + 0.18, ez + pz * b, 0.55, 0.2 : AddVertex s, ex + px * a, y + 0.18, ez + pz * a, 0.5, 0.2
		AddVertex s, x + px * a, y, z + pz * a, 0.5, 0.1 : AddVertex s, ex + px * a, y, ez + pz * a, 0.5, 0.2
		For q = 0 To 5
			VertexNormal s, v + q, 0, 1, 0 : VertexColor s, v + q, 150, 150, 155
		Next
		VertexColor s, v + 4, 180, 180, 185 : VertexColor s, v + 5, 180, 180, 185
		AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
		AddTriangle s, v + 4, v, v + 3 : AddTriangle s, v + 4, v + 3, v + 5
		AddTriangle s, v, v + 4, v + 5 : AddTriangle s, v, v + 5, v + 3
		; Street lights every 20 m on this side: a pole, an arm over the road, a glowing head.
		For t = 1 To Int(ln / 20)
			lx# = x + ux * (t * 20 - 10) + px * (b - side * 0.6) : lz# = z + uz * (t * 20 - 10) + pz * (b - side * 0.6)
			CtPole s, lx, y + 0.18, lz, 0.12, 7.5
			hx# = lx - px * side * 2.2 : hz# = lz - pz * side * 2.2
			CtPole s, (lx + hx) / 2, y + 7.4, (lz + hz) / 2, 1.2, 0.12
			k = AddVertex(ls, hx - 1.6, y + 7.3, hz - 1.6, 0, 0) : AddVertex ls, hx + 1.6, y + 7.3, hz - 1.6, 1, 0
			AddVertex ls, hx + 1.6, y + 7.3, hz + 1.6, 1, 1 : AddVertex ls, hx - 1.6, y + 7.3, hz + 1.6, 0, 1
			For q = 0 To 3
				VertexColor ls, k + q, 255, 210, 150
			Next
			AddTriangle ls, k, k + 1, k + 2 : AddTriangle ls, k, k + 2, k + 3
			ct_lamps = ct_lamps + 1
		Next
	Next
End Function

; A thin dark box (w across, h tall) standing on x, y, z, for poles and arms (on the street surface, from its darkest texels).
Function CtPole(s, x#, y#, z#, w#, h#)
	For k = 0 To 3
		a0# = k * 90 + 45 : a1# = a0 + 90
		f# = w * 0.7071
		v = AddVertex(s, x + Cos(a0) * f, y + h, z + Sin(a0) * f, 0.3, 0.3) : AddVertex s, x + Cos(a1) * f, y + h, z + Sin(a1) * f, 0.31, 0.3
		AddVertex s, x + Cos(a1) * f, y, z + Sin(a1) * f, 0.31, 0.31 : AddVertex s, x + Cos(a0) * f, y, z + Sin(a0) * f, 0.3, 0.31
		For q = 0 To 3
			VertexNormal s, v + q, Cos(a0 + 45), 0, Sin(a0 + 45) : VertexColor s, v + q, 70, 72, 80
		Next
		AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
	Next
End Function

Function CityDetailResult$()
	Return " streets=" + ct_streets + " lamps=" + ct_lamps
End Function
