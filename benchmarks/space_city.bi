; The city on Arden (local layer) at dusk: a megacity of towers around the spaceport. The towers stand where a jittered grid of cells
; puts them (no streets on a grid), taller towards the middle, with a few arcologies a kilometre high; tiered blocks, round and eight
; sided towers, set-backs, rings and spires, sky bridges, red beacons, neon signs up their walls, and their windows lit (a second
; texture added over the walls, so that they glow whatever the light). The city streams in chunks of 320 m: far away plain shapes with
; their lit windows and the big signs, near with every detail. Hover cars stream along sky lanes (rings around the middle and lines
; across it) at several heights, their lights on; people walk on the plaza around the landing pad (skinned walkers), searchlights
; sweep the smog over the roofs, and the pad's lights blink. A reverb on everything (BlitzLLVM).

Const CT_CPU# = 3.0                  ; walkers and cars: CPU per frame (times the scale)
Const CT_GPU# = 2.0                  ; details, signs and lights of the towers near the camera (times the detail)
Const CT_BLOCK# = 80.0
Const CT_BLOCKS = 48                 ; cells across
Const CT_CHUNK = 4                   ; cells per chunk, across
Const CT_CHUNKS = 12                 ; chunks across
Const CT_PADX# = 11500.0, CT_PADZ# = 0.0
Const CT_AVEX# = 11520.0             ; the street along z the ship flies down to the spaceport (on a cell edge)
Const CT_LANES = 14
Const CT_LIGHTS = 15

Global ct_on, ct_built, ct_freed, ct_towers, ct_signs, ct_tex, ct_lit, ct_neon, ct_glow, ct_walker, ct_car, ct_pad, ct_walkers, ct_cars
Global ct_bands, ct_turns, ct_spawned, ct_padshown, ct_reverb, ct_crowd, ct_x0#, ct_z0#, ct_smog, ct_beacons
Dim CtFar(CT_CHUNKS - 1, CT_CHUNKS - 1), CtNear(CT_CHUNKS - 1, CT_CHUNKS - 1)
Dim CtLight(CT_LIGHTS), CtSearch(5)
Dim CtLaneKind(CT_LANES - 1), CtLaneA#(CT_LANES - 1), CtLaneB#(CT_LANES - 1), CtLaneY#(CT_LANES - 1), CtLaneR#(CT_LANES - 1)

Type CtPerson
	Field ent, x#, z#, tx#, tz#, speed#, wait, moving
End Type

Type CtCar
	Field ent, lane, t#, speed#, x#, y#, z#
End Type

; The walls: dark panels of metal and glass, a floor every 4 m and a window every 2 m (the texture repeats every 32 m); lit: the
; windows that are lit, in patches (whole floors of offices, flats here and there), the rest black, added over the walls.
Function CtTexture(lit)
	tex = CreateTexture(128, 128, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To 127
		For x = 0 To 127
			n# = JourneyNoise(x * 0.3, y * 0.3)
			wx = x / 8 : wy = y / 16
			win = (y Mod 16) >= 4 And (y Mod 16) < 14 And (x Mod 8) >= 1 And (x Mod 8) < 7
			on# = JourneyNoise(wx * 0.45 + 7, wy * 0.8 + 3) * 0.75 + JourneyNoise(wx * 3.1 + 1, wy * 2.3 + 9) * 0.25
			If lit Then
				c = 0
				If win And on > 0.57 Then
					If JourneyNoise(wx * 0.3 + 1, wy * 0.5) > 0.45 Then c = JourneyRGB(255, 185, 105) Else c = JourneyRGB(130, 195, 255)
					If (y Mod 16) = 13 Then c = 0
				EndIf
			ElseIf win Then
				c = JourneyRGB(18 + n * 12, 24 + n * 14, 34 + n * 18)
			ElseIf (y Mod 64) < 2 Then
				c = JourneyRGB(90 + n * 20, 90 + n * 20, 100 + n * 20)
			Else
				c = JourneyRGB(48 + n * 18, 50 + n * 18, 58 + n * 20)
			EndIf
			WritePixelFast x, y, c, buffer
		Next
	Next
	UnlockBuffer buffer
	If lit Then TextureBlend tex, 3
	Return tex
End Function

; The signs: columns of blocky glyphs, white on transparent (tinted by the vertex colours, added).
Function CtNeonTexture()
	tex = CreateTexture(64, 256, 1 + 2)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To 255
		For x = 0 To 63
			a = 0
			gx = (x - 6) / 13 : gy = (y - 6) / 13
			If x >= 6 And x < 58 And y >= 6 And y < 250 Then
				If JourneyNoise(gx * 1.7 + (x Mod 13) * 0.41 + 3, gy * 1.3 + (y Mod 13) * 0.37) > 0.5 And (x Mod 13) < 10 And (y Mod 13) < 10 Then a = 255
			EndIf
			If x < 3 Or x > 60 Or y < 3 Or y > 252 Then a = 200
			WritePixelFast x, y, (a Shl 24) Or $FFFFFF, buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

; A prism of n sides (4: a box w x d, more: round with radius w/2), its base at x, y, z, h tall, turned by a; walls textured every
; 32 m, a flat roof.
Function CtPrism(s, n, x#, y#, z#, w#, h#, d#, a#, r, g, b)
	For k = 0 To n - 1
		a0# = a + k * 360.0 / n + 180.0 / n : a1# = a + (k + 1) * 360.0 / n + 180.0 / n
		If n = 4 Then
			fx# = w / 2 * 1.4142 : fz# = d / 2 * 1.4142
		Else
			fx# = w / 2 : fz# = w / 2
		EndIf
		ax# = x + Cos(a0) * fx : az# = z + Sin(a0) * fz : bx# = x + Cos(a1) * fx : bz# = z + Sin(a1) * fz
		l# = Sqr((bx - ax) * (bx - ax) + (bz - az) * (bz - az))
		v = AddVertex(s, ax, y + h, az, 0, -y / 32 - h / 32) : AddVertex s, bx, y + h, bz, l / 32, -y / 32 - h / 32
		AddVertex s, bx, y, bz, l / 32, -y / 32 : AddVertex s, ax, y, az, 0, -y / 32
		nx# = bz - az : nz# = ax - bx : nl# = Sqr(nx * nx + nz * nz) + 0.0001
		For q = 0 To 3
			VertexNormal s, v + q, -nx / nl, 0, -nz / nl
			VertexColor s, v + q, r, g, b
		Next
		AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
	Next
	c = AddVertex(s, x, y + h, z, 0, 0)
	VertexNormal s, c, 0, 1, 0 : VertexColor s, c, r * 0.7, g * 0.7, b * 0.7
	For k = 0 To n - 1
		a0# = a + k * 360.0 / n + 180.0 / n : a1# = a + (k + 1) * 360.0 / n + 180.0 / n
		If n = 4 Then
			fx# = w / 2 * 1.4142 : fz# = d / 2 * 1.4142
		Else
			fx# = w / 2 : fz# = w / 2
		EndIf
		v = AddVertex(s, x + Cos(a0) * fx, y + h, z + Sin(a0) * fz, 0, 0)
		AddVertex s, x + Cos(a1) * fx, y + h, z + Sin(a1) * fz, 0, 0
		VertexNormal s, v, 0, 1, 0 : VertexNormal s, v + 1, 0, 1, 0
		VertexColor s, v, r * 0.7, g * 0.7, b * 0.7 : VertexColor s, v + 1, r * 0.7, g * 0.7, b * 0.7
		AddTriangle s, c, v + 1, v
	Next
End Function

; A sign: a glowing quad on the wall at x, z facing out along angle a, from height y up h, w wide, in colour r, g, b.
Function CtSign(s, x#, y#, z#, a#, w#, h#, r, g, b)
	dx# = Cos(a + 90) * w / 2 : dz# = Sin(a + 90) * w / 2
	ox# = Cos(a) * 0.6 : oz# = Sin(a) * 0.6
	v = AddVertex(s, x + ox - dx, y + h, z + oz - dz, 0, 0) : AddVertex s, x + ox + dx, y + h, z + oz + dz, 1, 0
	AddVertex s, x + ox + dx, y, z + oz + dz, 1, 1 : AddVertex s, x + ox - dx, y, z + oz - dz, 0, 1
	For q = 0 To 3
		VertexColor s, v + q, r, g, b
	Next
	AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
	ct_signs = ct_signs + 1
End Function

; A band of neon round a tier (n sides like CtPrism, w x d, turned by a) at height y, h tall, just outside the walls.
Function CtBand(s, n, x#, y#, z#, w#, h#, d#, a#, r, g, b)
	For k = 0 To n - 1
		a0# = a + k * 360.0 / n + 180.0 / n : a1# = a + (k + 1) * 360.0 / n + 180.0 / n
		If n = 4 Then
			fx# = w / 2 * 1.4142 + 0.8 : fz# = d / 2 * 1.4142 + 0.8
		Else
			fx# = w / 2 + 0.8 : fz# = w / 2 + 0.8
		EndIf
		ax# = x + Cos(a0) * fx : az# = z + Sin(a0) * fz : bx# = x + Cos(a1) * fx : bz# = z + Sin(a1) * fz
		v = AddVertex(s, ax, y + h, az, 0, 0) : AddVertex s, bx, y + h, bz, 1, 0
		AddVertex s, bx, y, bz, 1, 1 : AddVertex s, ax, y, az, 0, 1
		For q = 0 To 3
			VertexColor s, v + q, r, g, b
		Next
		AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
	Next
	ct_bands = ct_bands + 1
End Function

; A neon colour in CtNR, CtNG, CtNB.
Global CtNR, CtNG, CtNB
Function CtNeonColour()
	Select JourneyRndInt(0, 4)
		Case 0 : CtNR = 255 : CtNG = 60 : CtNB = 200
		Case 1 : CtNR = 60 : CtNG = 230 : CtNB = 255
		Case 2 : CtNR = 180 : CtNG = 80 : CtNB = 255
		Case 3 : CtNR = 255 : CtNG = 200 : CtNB = 60
		Default : CtNR = 80 : CtNG = 255 : CtNB = 140
	End Select
End Function

; The towers of chunk ci, cj: near with every detail, else the plain shapes (with their lit windows and big signs); from the cells' own
; seeds, so both levels match. Three meshes: the walls, the signs and lights (added), parented to the walls.
Function CtChunk(ci, cj, near)
	m = CreateMesh(JourneyScene)
	s = CreateSurface(m)
	glow = CreateMesh(m)
	gs = CreateSurface(glow)
	band = CreateMesh(m)
	bs = CreateSurface(band)
	saved = BenchState
	For bj = 0 To CT_CHUNK - 1
		For bi = 0 To CT_CHUNK - 1
			i = ci * CT_CHUNK + bi : j = cj * CT_CHUNK + bj
			BenchSeedRnd i * 7919 + j * 104729 + 3
			x# = ct_x0 + (i + 0.5) * CT_BLOCK + BenchRnd(-22, 22) : z# = ct_z0 + (j + 0.5) * CT_BLOCK + BenchRnd(-22, 22)
			d# = Sqr((x - TE_CITYX) ^ 2 + (z - TE_CITYZ) ^ 2)
			dx# = x - CT_PADX : dz# = z - CT_PADZ
			; The spaceport, its plaza and the way in from the west stay free; the city thins out towards its edge.
			free = dx * dx + dz * dz < 280 * 280 Or (x < CT_PADX And Abs(dz) < 110) Or d > TE_CITYR * 0.98
			If free = False And BenchRnd(0, 1) < 0.85 - d / TE_CITYR * 0.35 Then
				k# = 1 - d / TE_CITYR
				; Low blocks at the edge, towers further in (wider the taller), and a few arcologies.
				h# = BenchRnd(20, 50) + 380 * k * k * BenchRnd(0.2, 1.2)
				w# = BenchRnd(34, 60) + h * 0.06 : dd# = BenchRnd(34, 60) + h * 0.06
				If BenchRnd(0, 1) < 0.025 And d < TE_CITYR * 0.6 And Abs(x - CT_AVEX) > 160 Then h = BenchRnd(700, 1050) : w = BenchRnd(150, 210) : dd = w * BenchRnd(0.7, 1.0)
				shape = JourneyRndInt(0, 3)
				sides = 4
				If shape = 1 Then sides = 12
				If shape = 2 Then sides = 8
				; Turned a little from the street grid at most (streets run along x and z).
				a# = (BenchRnd(0, 90) - 45) * 0.18
				g = JourneyRndInt(70, 125)
				If CountVertices(s) > 50000 Then s = CreateSurface(m)
				If CountVertices(gs) > 50000 Then gs = CreateSurface(glow)
				If CountVertices(bs) > 50000 Then bs = CreateSurface(band)
				; A podium: a low wide block of shops with a band of neon on the street.
				CtNeonColour()
				pw# = CT_BLOCK * BenchRnd(0.75, 0.95) : ph# = BenchRnd(8, 22)
				If w <= 140 Then
					; Room for the streets and sidewalks: the podium inside its cell, the tower on the podium.
					If pw > 54 Then pw = 54
					If w > pw - 4 Then w = pw - 4
					If dd > pw - 4 Then dd = pw - 4
					lim# = (CT_BLOCK - 18 - pw * 1.13) / 2
					cx0# = ct_x0 + (i + 0.5) * CT_BLOCK : cz0# = ct_z0 + (j + 0.5) * CT_BLOCK
					If x > cx0 + lim Then x = cx0 + lim
					If x < cx0 - lim Then x = cx0 - lim
					If z > cz0 + lim Then z = cz0 + lim
					If z < cz0 - lim Then z = cz0 - lim
				EndIf
				tr.CtTower = Null
				If near Then tr = CtTowerNew(m, x, z, a, sides, i * 31 + j)
				CtPrism s, 4, x, TE_CITYH, z, pw, ph, pw * BenchRnd(0.7, 1.0), a, g * 0.8, g * 0.8, g * 0.85
				CtBand bs, 4, x, TE_CITYH + ph * 0.55, z, pw, 1.6, pw * BenchRnd(0.7, 1.0), a, CtNR, CtNG, CtNB
				; Tiers: each narrower than the one below.
				y# = TE_CITYH : tw# = w : td# = dd : left# = h
				bandc = JourneyRndInt(0, 2)
				CtNeonColour()
				tiers = 1 + Int(h / 180)
				If tiers > 4 Then tiers = 4
				For t = 1 To tiers
					th# = left / (tiers - t + 1) * BenchRnd(0.8, 1.2)
					If t = tiers Then th = left
					v0 = CountVertices(s)
					CtPrism s, sides, x, y, z, tw, th, td, a, g, g, g + 12
					If tr <> Null Then CtTowerTier tr, s, v0, y, th, tw, td
					; Neon along the top of the tier, and on some up its walls every few floors.
					CtBand bs, sides, x, y + th - 3, z, tw, 1.2, td, a, CtNR, CtNG, CtNB
					If bandc = 0 Then
						For f = 1 To Int(th / 60)
							CtBand bs, sides, x, y + f * 60, z, tw, 0.8, td, a, CtNR, CtNG, CtNB
						Next
					EndIf
					If near And t < tiers Then
						; A ring platform at the set-back.
						CtPrism s, sides, x, y + th - 2, z, tw * 1.15, 2, td * 1.15, a, 90, 90, 100
					EndIf
					y = y + th : left = left - th : tw = tw * 0.72 : td = td * 0.72
				Next
				ct_towers = ct_towers + 1
				; Signs up the walls, a beacon on the roof.
				signs = 1 + Int(h / 150)
				If near Then signs = signs + Int(3 * JourneyDetail * CT_GPU)
				For t = 1 To signs
					CtNeonColour()
					sa# = a + JourneyRndInt(0, 3) * 90
					sw# = BenchRnd(8, 16) : sh# = sw * BenchRnd(2.5, 5)
					sy# = TE_CITYH + BenchRnd(25, h * 0.45 + 25)
					CtSign gs, x + Cos(sa) * w * 0.5, sy, z + Sin(sa) * dd * 0.5, sa, sw, sh, CtNR, CtNG, CtNB
				Next
				If h > 150 Then
					v = AddVertex(gs, x - 3, y + 6, z, 0, 0) : AddVertex gs, x + 3, y + 6, z, 1, 0 : AddVertex gs, x + 3, y, z, 1, 1 : AddVertex gs, x - 3, y, z, 0, 1
					For q = 0 To 3
						VertexColor gs, v + q, 255, 40, 30
					Next
					AddTriangle gs, v, v + 1, v + 2 : AddTriangle gs, v, v + 2, v + 3
					ct_beacons = ct_beacons + 1
				EndIf
				If near Then
					; Machinery on the roof, a spire on the tall ones, a sky bridge to the east on some.
					For t = 1 To Int(6 * JourneyDetail * CT_GPU)
						CtPrism s, 4, x + BenchRnd(-tw, tw) * 0.3, y, z + BenchRnd(-td, td) * 0.3, BenchRnd(2, 7), BenchRnd(1, 5), BenchRnd(2, 7), a, 70, 70, 78
					Next
					If h > 400 Then CtPrism s, 6, x, y, z, tw * 0.25, h * 0.08, tw * 0.25, 0, 90, 90, 105
					by# = h * 0.4
					If by < 60 Then by = 60
					If h > 120 And BenchRnd(0, 1) < 0.35 Then CtPrism s, 4, x + CT_BLOCK / 2, TE_CITYH + by, z, CT_BLOCK - w * 0.5, 5, 7, 0, 100, 100, 110
				EndIf
			EndIf
		Next
	Next
	CtStreets m, ci, cj, near
	BenchState = saved
	EntityTexture m, ct_tex, 0, 0
	EntityTexture m, ct_lit, 0, 1
	EntityFX m, 2
	EntityTexture glow, ct_neon
	EntityBlend glow, 3
	EntityFX glow, 1 + 2 + 16
	EntityBlend band, 3
	EntityFX band, 1 + 2 + 16
	If SpHidden("signs") Then HideEntity glow : HideEntity band
	Return m
End Function

; Where a car of a lane is at t (0 to 1), in CtCX, CtCY, CtCZ, and its heading in CtCA: rings around the middle and lines across.
Global CtCX#, CtCY#, CtCZ#, CtCA#
Function CtLanePos(lane, t#)
	If CtLaneKind(lane) = 0 Then
		an# = t * 360 + CtLaneA(lane)
		CtCX = TE_CITYX + Cos(an) * CtLaneR(lane) : CtCZ = TE_CITYZ + Sin(an) * CtLaneR(lane) * 0.85
		CtCY = CtLaneY(lane) + Sin(an * 3) * 12
		CtCA = an + 90
	Else
		r# = TE_CITYR * 0.95
		ax# = TE_CITYX + Cos(CtLaneA(lane)) * r : az# = TE_CITYZ + Sin(CtLaneA(lane)) * r
		bx# = TE_CITYX + Cos(CtLaneB(lane)) * r : bz# = TE_CITYZ + Sin(CtLaneB(lane)) * r
		CtCX = ax + (bx - ax) * t : CtCZ = az + (bz - az) * t : CtCY = CtLaneY(lane)
		CtCA = ATan2(bz - az, bx - ax)
	EndIf
End Function

Function CityCreate()
	ct_tex = CtTexture(False)
	ct_lit = CtTexture(True)
	ct_neon = CtNeonTexture()
	ct_glow = JourneyTexture(TEX_PARTICLE, 32)
	CityDetailCreate()
	ct_x0 = TE_CITYX - CT_BLOCKS * CT_BLOCK / 2 : ct_z0 = TE_CITYZ - CT_BLOCKS * CT_BLOCK / 2
	ct_walker = JourneyWalker()
	; A hover car: a dark wedge, its lights (white in front, red behind) added.
	ct_car = CreateMesh(JourneyScene)
	s = CreateSurface(ct_car)
	SpPart s, 0, 0, 0, 0, 0, 2.4, 1.0, 5.2, 0, 0, 0, 70, 75, 90
	SpPart s, 3, 6, 0, 0.5, 0.4, 1.8, 0.7, 2.4, 0, 0, 0, 30, 40, 60
	EntityFX ct_car, 2
	lights = CreateMesh(ct_car)
	ls = CreateSurface(lights)
	For e = -1 To 1 Step 2
		For f = 0 To 1
			If f = 0 Then lz# = 2.7 : lr = 255 : lg = 250 : lb = 230 Else lz# = -2.7 : lr = 255 : lg = 30 : lb = 30
			v = AddVertex(ls, e * 0.8 - 0.35, 0.35, lz, 0, 0) : AddVertex ls, e * 0.8 + 0.35, 0.35, lz, 1, 0
			AddVertex ls, e * 0.8 + 0.35, -0.35, lz, 1, 1 : AddVertex ls, e * 0.8 - 0.35, -0.35, lz, 0, 1
			For q = 0 To 3
				VertexColor ls, v + q, lr, lg, lb
			Next
			AddTriangle ls, v, v + 1, v + 2 : AddTriangle ls, v, v + 2, v + 3
		Next
	Next
	EntityTexture lights, ct_glow
	EntityBlend lights, 3
	EntityFX lights, 1 + 2 + 16
	HideEntity ct_car
	; The sky lanes.
	For k = 0 To CT_LANES - 1
		CtLaneKind(k) = k Mod 2
		CtLaneA(k) = BenchRnd(0, 360) : CtLaneB(k) = CtLaneA(k) + BenchRnd(120, 240)
		CtLaneR(k) = BenchRnd(400, 1800)
		CtLaneY(k) = TE_CITYH + 70 + (k Mod 5) * 55 + BenchRnd(0, 20)
	Next
	; The landing pad: a disc with lights around it.
	ct_pad = CreateCylinder(32, True, JourneyScene)
	ScaleEntity ct_pad, 40, 0.5, 40
	PositionEntity ct_pad, CT_PADX, TE_CITYH + 0.3, CT_PADZ
	EntityColor ct_pad, 90, 95, 100
	EntityTexture ct_pad, JourneyTexture(TEX_METAL, 64)
	For k = 0 To CT_LIGHTS
		CtLight(k) = CreateSprite(ct_pad)
		PositionEntity CtLight(k), CT_PADX + Cos(k * 22.5) * 42, TE_CITYH + 1.5, CT_PADZ + Sin(k * 22.5) * 42, True
		ScaleSprite CtLight(k), 2.5, 2.5
		EntityTexture CtLight(k), ct_glow
		EntityBlend CtLight(k), 3
		EntityColor CtLight(k), 120, 255, 160
		EntityFX CtLight(k), 1
	Next
	; Searchlights sweeping the sky, and smog over the roofs.
	For k = 0 To 5
		CtSearch(k) = CreateCone(12, False, ct_pad)
		RotateMesh CtSearch(k), 180, 0, 0
		PositionMesh CtSearch(k), 0, 1, 0
		ScaleEntity CtSearch(k), 45, 700, 45, True
		PositionEntity CtSearch(k), TE_CITYX + Cos(k * 60 + 15) * 1300, TE_CITYH, TE_CITYZ + Sin(k * 60 + 15) * 1300, True
		EntityColor CtSearch(k), 170, 200, 255
		EntityAlpha CtSearch(k), 0.1
		EntityBlend CtSearch(k), 3
		EntityFX CtSearch(k), 1 + 16
	Next
	ct_smog = CreateMesh(ct_pad)
	s = CreateSurface(ct_smog)
	For k = 1 To Int(60 * JourneyDetail * CT_GPU) + 10
		a# = BenchRnd(0, 360) : sr# = BenchRnd(0, TE_CITYR)
		x# = TE_CITYX + Cos(a) * sr : z# = TE_CITYZ + Sin(a) * sr : y# = TE_CITYH + BenchRnd(90, 260)
		w# = BenchRnd(250, 600)
		v = AddVertex(s, x - w, y, z - w, 0, 0) : AddVertex s, x + w, y, z - w, 1, 0 : AddVertex s, x + w, y, z + w, 1, 1 : AddVertex s, x - w, y, z + w, 0, 1
		For q = 0 To 3
			VertexColor s, v + q, 160, 110, 120, 0.3
		Next
		AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
	Next
	EntityTexture ct_smog, JourneyTexture(TEX_PARTICLE, 64)
	EntityFX ct_smog, 1 + 2 + 16 + 32
	If SpHidden("smog") Then HideEntity ct_smog
	If SpHidden("search") Then
		For k = 0 To 5
			HideEntity CtSearch(k)
		Next
	EndIf
	HideEntity ct_pad
	ct_crowd = JourneyLoadSound(JOURNEY_STREAM$, True)
	ct_walkers = Int(500 * JourneyScale * CT_CPU) + 10
	ct_cars = Int(900 * JourneyScale * CT_CPU) + 10
	If SpHidden("walkers") Then ct_walkers = 0
	If SpHidden("cars") Then ct_cars = 0
	ct_built = 0 : ct_freed = 0 : ct_towers = 0 : ct_turns = 0 : ct_spawned = 0 : ct_signs = 0 : ct_beacons = 0 : ct_bands = 0
End Function

; One frame of the city; on: in reach (chunks, people and cars stream in), otherwise everything goes again.
Function CityUpdate(on, frame)
	If SpHidden("city") Then on = False
	cx# = EntityX(sp_cam, True) : cz# = EntityZ(sp_cam, True)
	made = False
	For cj = 0 To CT_CHUNKS - 1
		For ci = 0 To CT_CHUNKS - 1
			mx# = ct_x0 + (ci + 0.5) * CT_CHUNK * CT_BLOCK - cx : mz# = ct_z0 + (cj + 0.5) * CT_CHUNK * CT_BLOCK - cz
			d# = Sqr(mx * mx + mz * mz)
			want = 0
			If on Then
				If d < 9000 Then want = 1
				If d < 1400 And SpHidden("near") = False Then want = 2
			EndIf
			; Far: plain shapes; near: the details as well (the plain ones hidden).
			If want >= 1 And CtFar(ci, cj) = 0 And made = False Then CtFar(ci, cj) = CtChunk(ci, cj, False) : made = True : ct_built = ct_built + 1
			If want = 2 And CtNear(ci, cj) = 0 And made = False Then CtNear(ci, cj) = CtChunk(ci, cj, True) : made = True : ct_built = ct_built + 1
			If want < 2 And CtNear(ci, cj) <> 0 Then CtTowersFree CtNear(ci, cj) : FreeEntity CtNear(ci, cj) : CtNear(ci, cj) = 0 : ct_freed = ct_freed + 1
			If want < 1 And CtFar(ci, cj) <> 0 Then FreeEntity CtFar(ci, cj) : CtFar(ci, cj) = 0 : ct_freed = ct_freed + 1
			If CtFar(ci, cj) <> 0 Then
				If CtNear(ci, cj) <> 0 Then HideEntity CtFar(ci, cj) Else ShowEntity CtFar(ci, cj)
			EndIf
		Next
	Next
	If on = False Then
		For p.CtPerson = Each CtPerson
			FreeEntity p\ent : Delete p
		Next
		For c.CtCar = Each CtCar
			FreeEntity c\ent : Delete c
		Next
		If ct_padshown Then ct_padshown = False : HideEntity ct_pad
		Return
	EndIf
	CityDetailUpdate cx, EntityY(sp_cam, True), cz
	If ct_padshown = False Then
		ct_padshown = True
		ShowEntity ct_pad
		JourneyEmit ct_crowd, ct_pad
	EndIf
	; The reverb of the streets once among the towers (not while the city is only on the horizon: it is on everything, the engine too).
	If ct_reverb = 0 And (cx - TE_CITYX) * (cx - TE_CITYX) + (cz - TE_CITYZ) * (cz - TE_CITYZ) < TE_CITYR * TE_CITYR * 0.8 Then
		ct_reverb = JourneyKeepFx(JourneyReverb(0.6, 0.25))
	EndIf
	For k = 0 To CT_LIGHTS
		If ((frame / 8 + k) Mod 16) < 2 Then EntityAlpha CtLight(k), 1 Else EntityAlpha CtLight(k), 0.3
	Next
	For k = 0 To 5
		RotateEntity CtSearch(k), 25 + Sin(frame * 0.7 + k * 40) * 15, frame * 0.5 + k * 60, 0
	Next
	; People and cars arrive a few per frame.
	n = 0
	For p.CtPerson = Each CtPerson
		n = n + 1
	Next
	k = 0
	While n < ct_walkers And k < 16
		p.CtPerson = New CtPerson
		p\ent = CopyEntity(ct_walker, JourneyScene)
		ShowEntity p\ent
		JourneyTint p\ent, JourneyRndInt(120, 255), JourneyRndInt(120, 255), JourneyRndInt(120, 255)
		a# = BenchRnd(0, 360) : r# = BenchRnd(60, 240)
		p\x = CT_PADX + Cos(a) * r : p\z = CT_PADZ + Sin(a) * r
		p\tx = p\x : p\tz = p\z
		p\speed = BenchRnd(0.03, 0.06) : p\moving = -1
		SetAnimTime p\ent, BenchRnd(0, JourneyWalkFrames)
		n = n + 1 : k = k + 1 : ct_spawned = ct_spawned + 1
	Wend
	n = 0
	For c.CtCar = Each CtCar
		n = n + 1
	Next
	k = 0
	While n < ct_cars And k < 24
		c.CtCar = New CtCar
		c\ent = CopyEntity(ct_car, JourneyScene)
		ShowEntity c\ent
		EntityColor c\ent, JourneyRndInt(60, 140), JourneyRndInt(60, 140), JourneyRndInt(70, 160)
		c\lane = JourneyRndInt(0, CT_LANES - 1)
		c\t = BenchRnd(0, 1)
		c\speed = BenchRnd(0.0004, 0.0009)
		If JourneyRndInt(0, 1) Then c\speed = -c\speed
		n = n + 1 : k = k + 1 : ct_spawned = ct_spawned + 1
	Wend
	For c.CtCar = Each CtCar
		c\t = c\t + c\speed
		If c\t > 1 Then c\t = c\t - 1
		If c\t < 0 Then c\t = c\t + 1
		CtLanePos c\lane, c\t
		c\x = CtCX : c\y = CtCY : c\z = CtCZ
		PositionEntity c\ent, c\x, c\y, c\z
		If c\speed > 0 Then RotateEntity c\ent, 0, 90 - CtCA, 0 Else RotateEntity c\ent, 0, -90 - CtCA, 0
	Next
	For p.CtPerson = Each CtPerson
		moving = True
		If p\wait > 0 Then
			p\wait = p\wait - 1 : moving = False
		Else
			dx# = p\tx - p\x : dz# = p\tz - p\z
			d# = Sqr(dx * dx + dz * dz)
			If d < 0.4 Then
				a# = BenchRnd(0, 360) : r# = BenchRnd(60, 240)
				p\tx = CT_PADX + Cos(a) * r : p\tz = CT_PADZ + Sin(a) * r
				p\wait = JourneyRndInt(0, 120)
				ct_turns = ct_turns + 1
			Else
				p\x = p\x + dx / d * p\speed : p\z = p\z + dz / d * p\speed
				JourneyFace p\ent, dx, dz, 0
			EndIf
		EndIf
		If moving <> p\moving Then
			If moving Then Animate p\ent, 1, JourneyWalkSpeed(p\speed) Else Animate p\ent, 1, 0.05
			p\moving = moving
		EndIf
		PositionEntity p\ent, p\x, TE_CITYH, p\z
	Next
End Function

Function CityResult$()
	Return " city_built=" + ct_built + " city_freed=" + ct_freed + " towers=" + ct_towers + " signs=" + ct_signs + " bands=" + ct_bands + " walkers=" + ct_walkers + " cars=" + ct_cars + " spawned=" + ct_spawned + " turns=" + ct_turns + CityDetailResult$()
End Function

Function CityFree()
	Delete Each CtPerson
	Delete Each CtTower
	Delete Each CtCar
End Function
