; The city on Arden up close: streets between the blocks (asphalt with lane markings, sidewalks with curbs, street lights), and the
; towers near the camera rebuilt as real facades: every window modelled (piers, a sill, reveals, glass lit or dark) and rooms behind
; some of them (floor, walls, ceiling, a lamp, a desk). A facade is put together from a few window modules (AddMesh of a moved copy),
; a few hundred windows a frame, and replaces the flat textured wall of its side of the tower (moved into a point while it stands).

Const CT_CLOSE# = 160.0              ; sides of towers within this many metres of the camera get their facades (times sqrt(detail * CT_GPU))
Const CT_KEEP# = 1.15                ; and keep them until they are this many times as far away
Const CT_FRONT# = 25.0               ; a side gets its facade when the camera is this far from coming round to it
Const CT_FLOOR# = 4.0                ; floor height
Const CT_SILL# = 0.9, CT_HEAD# = 3.4 ; a window from here to here above its floor
Const CT_WIN# = 3.0                  ; width of a window module
Const CT_BUILD = 900                 ; windows added to facades per frame at most (about)
Const CT_SIDES = 12                  ; sides of a tower at most
Const CT_PART = 1500                 ; windows in one mesh of a facade (about): a surface of Blitz3D holds 65535 vertices at most
Const CT_ROAD# = 5.0                 ; half the width of the asphalt
Const CT_WALK# = 3.0                 ; width of a sidewalk

Global ct_roadtex, ct_wallbrush, ct_darkbrush, ct_litbrush, ct_roombrush, ct_closed#, ct_closebuilt, ct_closefreed, ct_windows, ct_rooms
Global ct_streets, ct_lamps, ct_closenow
Dim CtWinTpl(4), CtTmp(4), CtTX#(4), CtTY#(4), CtTZ#(4)                      ; 0 dark, 1 lit warm, 2 lit cool, 3 dim (blinds), 4 open with a room

Type CtTower
	Field chunk, x#, z#, a#, sides, tiers
	Field ty#[3], th#[3], tw#[3], td#[3], ts[3], tv[3]
	Field seed
	; The facade of side q of tier k is number k * CT_SIDES + q: its pivot, whether it is complete, or the floor it is at; the mesh being
	; filled (a child of the pivot), its surface of the walls, its windows.
	Field close[47], done[47], row[47], part[47], wall[47], wins[47]
End Type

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

; A quad from four corners (front: clockwise as seen from where it faces), one colour, uv 0..1.
Function CtQuad(s, x0#, y0#, z0#, x1#, y1#, z1#, x2#, y2#, z2#, x3#, y3#, z3#, r, g, b)
	v = AddVertex(s, x0, y0, z0, 0, 0) : AddVertex s, x1, y1, z1, 1, 0 : AddVertex s, x2, y2, z2, 1, 1 : AddVertex s, x3, y3, z3, 0, 1
	For q = 0 To 3
		VertexColor s, v + q, r, g, b
	Next
	AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
	Return v
End Function

; One window module: CT_WIN wide, a floor high, along +x, facing +z (the wall plane at z = 0). kind: see CtWinTpl.
Function CtWindowModule(kind)
	m = CreateMesh(JourneyScene)
	w = CreateSurface(m, ct_wallbrush)
	gx0# = 0.5 : gx1# = CT_WIN : gy0# = CT_SILL : gy1# = CT_HEAD : gz# = -0.25
	; The pier (the wall over and under the windows is one band for the whole side, CtFacadeSide); the reveals (sides and top of the opening) and the sill.
	CtQuad w, 0, gy1, 0, gx0, gy1, 0, gx0, gy0, 0, 0, gy0, 0, 104, 108, 120
	CtQuad w, gx0, gy1, gz, gx0, gy1, 0, gx0, gy0, 0, gx0, gy0, gz, 62, 66, 74
	CtQuad w, gx1, gy1, 0, gx1, gy1, gz, gx1, gy0, gz, gx1, gy0, 0, 62, 66, 74
	CtQuad w, gx0, gy1, gz, gx1, gy1, gz, gx1, gy1, 0, gx0, gy1, 0, 54, 58, 66
	CtQuad w, gx0, gy0, 0.12, gx1, gy0, 0.12, gx1, gy0, gz, gx0, gy0, gz, 150, 150, 160
	CtQuad w, gx0, gy0, 0.12, gx0, gy0 - 0.08, 0.12, gx1, gy0 - 0.08, 0.12, gx1, gy0, 0.12, 120, 120, 130
	Select kind
		Case 0
			g = CreateSurface(m, ct_darkbrush)
			CtQuad g, gx0, gy1, gz, gx1, gy1, gz, gx1, gy0, gz, gx0, gy0, gz, 22, 30, 44
		Case 1, 2, 3
			g = CreateSurface(m, ct_litbrush)
			If kind = 1 Then r = 255 : gg = 190 : b = 120
			If kind = 2 Then r = 150 : gg = 205 : b = 255
			If kind = 3 Then r = 120 : gg = 95 : b = 70
			CtQuad g, gx0, gy1, gz, gx1, gy1, gz, gx1, gy0, gz, gx0, gy0, gz, r, gg, b
			If kind = 3 Then
				; Blinds: darker slats across the glass.
				For k = 1 To 6
					y# = gy0 + k * 0.36
					CtQuad g, gx0, y + 0.08, gz + 0.01, gx1, y + 0.08, gz + 0.01, gx1, y, gz + 0.01, gx0, y, gz + 0.01, 70, 56, 44
				Next
			EndIf
		Default
			; A room behind an open window: lit inside (fullbright), deeper than the reveal.
			g = CreateSurface(m, ct_roombrush)
			rz# = -4.0 : fy# = 0.1 : cy# = 3.9
			CtQuad g, gx0, fy, gz, gx1, fy, gz, gx1, fy, rz, gx0, fy, rz, 120, 88, 64
			CtQuad g, gx0, cy, rz, gx1, cy, rz, gx1, cy, gz, gx0, cy, gz, 225, 222, 212
			CtQuad g, gx0, cy, rz, gx1, cy, rz, gx1, fy, rz, gx0, fy, rz, 205, 190, 165
			CtQuad g, gx0, cy, gz, gx0, cy, rz, gx0, fy, rz, gx0, fy, gz, 190, 180, 160
			CtQuad g, gx1, cy, rz, gx1, cy, gz, gx1, fy, gz, gx1, fy, rz, 190, 180, 160
			CtQuad g, gx0, gy0, gz, gx1, gy0, gz, gx1, fy, gz, gx0, fy, gz, 96, 100, 112
			CtQuad g, gx0, cy, gz, gx1, cy, gz, gx1, gy1, gz, gx0, gy1, gz, 96, 100, 112
			; The lamp and a desk.
			CtQuad g, 1.3, cy - 0.05, -2.4, 2.2, cy - 0.05, -2.4, 2.2, cy - 0.05, -1.6, 1.3, cy - 0.05, -1.6, 255, 245, 215
			CtQuad g, 1.0, 0.85, -2.6, 2.5, 0.85, -2.6, 2.5, 0.85, -1.8, 1.0, 0.85, -1.8, 140, 100, 70
			CtQuad g, 1.0, 0.85, -1.8, 2.5, 0.85, -1.8, 2.5, fy, -1.8, 1.0, fy, -1.8, 100, 72, 50
	End Select
	HideEntity m
	Return m
End Function

Function CityDetailCreate()
	ct_roadtex = CtRoadTexture()
	ct_wallbrush = CreateBrush() : BrushFX ct_wallbrush, 2 + 16
	ct_darkbrush = CreateBrush() : BrushFX ct_darkbrush, 2 + 16 : BrushShininess ct_darkbrush, 0.8
	ct_litbrush = CreateBrush() : BrushFX ct_litbrush, 1 + 2 + 16
	ct_roombrush = CreateBrush() : BrushFX ct_roombrush, 1 + 2 + 16
	For k = 0 To 4
		CtWinTpl(k) = CtWindowModule(k)
	Next
	ct_closed = CT_CLOSE * Sqr(JourneyDetail * CT_GPU)
	ct_closebuilt = 0 : ct_closefreed = 0 : ct_windows = 0 : ct_rooms = 0 : ct_streets = 0 : ct_lamps = 0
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

; A tower of a near chunk, its tiers as CtPrism made them (surface and first vertex of their walls), for its facade later.
Function CtTowerNew.CtTower(chunk, x#, z#, a#, sides, seed)
	t.CtTower = New CtTower
	t\chunk = chunk : t\x = x : t\z = z : t\a = a : t\sides = sides : t\seed = seed
	Return t
End Function

Function CtTowerTier(t.CtTower, s, v0, y#, h#, w#, d#)
	If t\tiers > 3 Then Return
	k = t\tiers
	t\ts[k] = s : t\tv[k] = v0 : t\ty[k] = y : t\th[k] = h : t\tw[k] = w : t\td[k] = d
	t\tiers = k + 1
End Function

; The corners of side k of a prism as CtPrism makes it (in CtAX, CtAZ, CtBX, CtBZ).
Global CtAX#, CtAZ#, CtBX#, CtBZ#
Function CtCorners(n, x#, z#, w#, d#, a#, k)
	a0# = a + k * 360.0 / n + 180.0 / n : a1# = a + (k + 1) * 360.0 / n + 180.0 / n
	If n = 4 Then
		fx# = w / 2 * 1.4142 : fz# = d / 2 * 1.4142
	Else
		fx# = w / 2 : fz# = w / 2
	EndIf
	CtAX = x + Cos(a0) * fx : CtAZ = z + Sin(a0) * fz : CtBX = x + Cos(a1) * fx : CtBZ = z + Sin(a1) * fz
End Function

; The flat wall of side q of tier k: gone (moved into one point) while the facade stands, back where CtPrism put it when it goes.
Function CtTierWall(t.CtTower, k, q, shown)
	s = t\ts[k] : v = t\tv[k] + q * 4
	y# = t\ty[k] : h# = t\th[k]
	If shown Then
		CtCorners t\sides, t\x, t\z, t\tw[k], t\td[k], t\a, q
		VertexCoords s, v, CtAX, y + h, CtAZ : VertexCoords s, v + 1, CtBX, y + h, CtBZ
		VertexCoords s, v + 2, CtBX, y, CtBZ : VertexCoords s, v + 3, CtAX, y, CtAZ
	Else
		For e = 0 To 3
			VertexCoords s, v + e, t\x, y, t\z
		Next
	EndIf
End Function

; Facade n of tower t gets a mesh to put windows into: the first one, or the next one when the last is full.
Function CtFacadePart(t.CtTower, n)
	If t\part[n] <> 0 And t\wins[n] < CT_PART Then Return
	t\part[n] = CreateMesh(t\close[n])
	t\wall[n] = CreateSurface(t\part[n], ct_wallbrush)
	t\wins[n] = 0
End Function

; Side q of tier k of tower t as a facade into the meshes of its close pivot, a grid of window modules floor by floor: from floor f0
; on, until the floors of this side are done or about win windows are added. Returns the next floor (-1: the side is done).
Function CtFacadeSide(t.CtTower, k, q, f0, win)
	n = k * CT_SIDES + q
	y0# = t\ty[k] : h# = t\th[k]
	floors = Int(h / CT_FLOOR)
	CtCorners t\sides, t\x, t\z, t\tw[k], t\td[k], t\a, q
	dx# = CtBX - CtAX : dz# = CtBZ - CtAZ
	ln# = Sqr(dx * dx + dz * dz)
	cols = Int(ln / CT_WIN)
	If floors < 1 Or cols < 1 Then Return -1
	If f0 = 0 And h - floors * CT_FLOOR > 0.05 Then
		; What is left above the last floor: a plain band of wall.
		top# = y0 + floors * CT_FLOOR
		CtFacadePart t, n
		CtQuad t\wall[n], CtAX, y0 + h, CtAZ, CtBX, y0 + h, CtBZ, CtBX, top, CtBZ, CtAX, top, CtAZ, 96, 100, 112
	EndIf
	ux# = dx / ln : uz# = dz / ln
	cw# = ln / cols
	yaw# = ATan2(uz, ux)
	; A copy of every module, stretched to the side's columns and turned to face out of it (its +z turned this way points into the
	; tower, so it is mirrored).
	For v = 0 To 4
		CtTmp(v) = CopyMesh(CtWinTpl(v), JourneyScene)
		ScaleMesh CtTmp(v), cw / CT_WIN, 1, -1
		RotateMesh CtTmp(v), 0, yaw, 0
		CtTX(v) = 0 : CtTY(v) = 0 : CtTZ(v) = 0
	Next
	f = f0
	added = 0
	While f < floors And added < win
		CtFacadePart t, n
		fy# = y0 + f * CT_FLOOR
		; The wall from the windows of the floor below up to these ones, and over the topmost.
		low# = fy
		If f > 0 Then low = fy - CT_FLOOR + CT_HEAD
		CtQuad t\wall[n], CtAX, fy + CT_SILL, CtAZ, CtBX, fy + CT_SILL, CtBZ, CtBX, low, CtBZ, CtAX, low, CtAZ, 96, 100, 112
		If f = floors - 1 Then CtQuad t\wall[n], CtAX, fy + CT_FLOOR, CtAZ, CtBX, fy + CT_FLOOR, CtBZ, CtBX, fy + CT_HEAD, CtBZ, CtAX, fy + CT_HEAD, CtAZ, 96, 100, 112
		For c = 0 To cols - 1
			; Lit windows in patches (whole floors of offices, flats here and there), some open onto their rooms, more low down.
			on# = JourneyNoise(c * 0.45 + t\seed * 0.37 + q * 3.1, (fy / CT_FLOOR) * 0.8 + 3) * 0.75 + JourneyNoise(c * 3.1 + q, fy * 0.57 + t\seed) * 0.25
			kind = 0
			If on > 0.55 Then
				kind = 1 + Int(JourneyNoise(c * 0.2 + 5, fy * 0.1 + t\seed) * 2.99)
				room# = 0.06
				If fy - TE_CITYH < 50 Then room = 0.3
				If JourneyNoise(c * 1.7 + 11, fy * 0.9 + q * 5) < room Then kind = 4 : ct_rooms = ct_rooms + 1
			EndIf
			px# = CtAX + ux * cw * c : py# = fy : pz# = CtAZ + uz * cw * c
			PositionMesh CtTmp(kind), px - CtTX(kind), py - CtTY(kind), pz - CtTZ(kind)
			CtTX(kind) = px : CtTY(kind) = py : CtTZ(kind) = pz
			AddMesh CtTmp(kind), t\part[n]
			ct_windows = ct_windows + 1
		Next
		added = added + cols
		t\wins[n] = t\wins[n] + cols
		f = f + 1
	Wend
	For v = 0 To 4
		FreeEntity CtTmp(v)
	Next
	If f >= floors Then Return -1
	Return f
End Function

; One frame: facades for the sides of towers that are near the camera and turned to it (about CT_BUILD windows a frame), away again
; when they are far or turned away. A side that is turned away can't be seen, and the top of a tall tower is far away from the street.
Function CityDetailUpdate(cx#, cy#, cz#)
	budget = CT_BUILD
	ct_closenow = 0
	For t.CtTower = Each CtTower
		dx# = t\x - cx : dz# = t\z - cz
		For k = 0 To t\tiers - 1
			dy# = 0
			If t\ty[k] > cy Then dy = t\ty[k] - cy
			If t\ty[k] + t\th[k] < cy Then dy = cy - t\ty[k] - t\th[k]
			d# = Sqr(dx * dx + dy * dy + dz * dz)
			For q = 0 To t\sides - 1
				n = k * CT_SIDES + q
				If d < ct_closed Or t\close[n] <> 0 Then
					; How far in front of the side the camera is.
					CtCorners t\sides, t\x, t\z, t\tw[k], t\td[k], t\a, q
					ex# = CtBX - CtAX : ez# = CtBZ - CtAZ
					front# = (ez * (cx - CtAX) - ex * (cz - CtAZ)) / Sqr(ex * ex + ez * ez)
					If t\close[n] = 0 Then
						If front > -CT_FRONT And budget > 0 Then
							t\close[n] = CreatePivot(t\chunk)
							HideEntity t\close[n]
						EndIf
					ElseIf d > ct_closed * CT_KEEP Or front < -CT_FRONT * 2 Then
						CtFacadeFree t, k, q
					EndIf
				EndIf
				If t\close[n] <> 0 Then
					While t\done[n] = False And budget > 0
						had = ct_windows
						t\row[n] = CtFacadeSide(t, k, q, t\row[n], budget)
						budget = budget - (ct_windows - had) - 20
						If t\row[n] < 0 Then
							t\done[n] = True
							CtTierWall t, k, q, False
							ShowEntity t\close[n]
							ct_closebuilt = ct_closebuilt + 1
						EndIf
					Wend
					If t\done[n] Then ct_closenow = ct_closenow + 1
				EndIf
			Next
		Next
	Next
End Function

; Side q of tier k back to its flat wall: the facade freed.
Function CtFacadeFree(t.CtTower, k, q)
	n = k * CT_SIDES + q
	If t\done[n] Then CtTierWall t, k, q, True
	FreeEntity t\close[n]
	t\close[n] = 0 : t\done[n] = False : t\row[n] = 0 : t\part[n] = 0 : t\wall[n] = 0 : t\wins[n] = 0
	ct_closefreed = ct_closefreed + 1
End Function

; The towers of a near chunk that is freed (its meshes, the facades among them, go with it).
Function CtTowersFree(chunk)
	For t.CtTower = Each CtTower
		If t\chunk = chunk Then Delete t
	Next
End Function

Function CityDetailResult$()
	Return " streets=" + ct_streets + " lamps=" + ct_lamps + " facades=" + ct_closebuilt + " facades_now=" + ct_closenow + " windows=" + ct_windows + " rooms=" + ct_rooms
End Function
