; The city on Arden (local layer): towers on a grid of blocks around the spaceport, streamed in chunks of 8 x 8 blocks. A chunk far
; away is built as plain boxes, a near one with its details (floors of windows, roofs with machinery, spires); both are made from code
; when needed, one chunk per frame, and freed when the camera is far. Hover cars fly along the streets at several heights, people walk
; on the plaza around the landing pad (skinned walkers), and the pad's lights blink. A reverb on everything (BlitzLLVM).

Const CT_CPU# = 1.0                  ; walkers and cars: CPU per frame (times the scale)
Const CT_GPU# = 1.0                  ; detail of the towers near the camera (times the detail)
Const CT_BLOCK# = 80.0
Const CT_BLOCKS = 48                 ; blocks across
Const CT_CHUNK = 8                   ; blocks per chunk, across
Const CT_CHUNKS = 6                  ; chunks across
Const CT_PADX# = 11500.0, CT_PADZ# = 0.0

Global ct_on, ct_built, ct_freed, ct_near, ct_towers, ct_tex, ct_walker, ct_car, ct_pad, ct_walkers, ct_cars, ct_turns, ct_spawned
Global ct_padshown, ct_reverb, ct_crowd, ct_lights, ct_x0#, ct_z0#
Dim CtFar(CT_CHUNKS - 1, CT_CHUNKS - 1), CtNear(CT_CHUNKS - 1, CT_CHUNKS - 1), CtLod(CT_CHUNKS - 1, CT_CHUNKS - 1)
Dim CtLight(15)

Type CtPerson
	Field ent, x#, z#, tx#, tz#, speed#, wait, moving
End Type

Type CtCar
	Field ent, x#, y#, z#, dir, speed#
End Type

; The facades: dark glass and concrete with floors of windows, some lit.
Function CtTexture()
	tex = CreateTexture(128, 128, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To 127
		For x = 0 To 127
			n# = JourneyNoise(x * 0.3, y * 0.3)
			If (y Mod 16) < 4 Or (x Mod 16) < 2 Then
				c = JourneyRGB(150 + n * 30, 150 + n * 30, 155 + n * 30)
			ElseIf JourneyNoise(x / 16 * 3.1 + 7, y / 16 * 2.3 + 3) > 0.6 Then
				c = JourneyRGB(250, 220, 150)
			Else
				c = JourneyRGB(40 + n * 30, 60 + n * 30, 80 + n * 40)
			EndIf
			WritePixelFast x, y, c, buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

; A box of w x h x d with its base at x, y, z on surf, its texture repeating every 16 m (a floor of windows is 4 m).
Function CtBox(s, x#, y#, z#, w#, h#, d#, r, g, b)
	For f = 0 To 4
		Select f
			Case 0 : ax# = x - w / 2 : az# = z - d / 2 : bx# = x + w / 2 : bz# = z - d / 2 : l# = w
			Case 1 : ax# = x + w / 2 : az# = z - d / 2 : bx# = x + w / 2 : bz# = z + d / 2 : l# = d
			Case 2 : ax# = x + w / 2 : az# = z + d / 2 : bx# = x - w / 2 : bz# = z + d / 2 : l# = w
			Case 3 : ax# = x - w / 2 : az# = z + d / 2 : bx# = x - w / 2 : bz# = z - d / 2 : l# = d
		End Select
		If f < 4 Then
			v = AddVertex(s, ax, y + h, az, 0, 0) : AddVertex s, bx, y + h, bz, l / 16, 0
			AddVertex s, bx, y, bz, l / 16, h / 16 : AddVertex s, ax, y, az, 0, h / 16
			nx# = bz - az : nz# = ax - bx : nl# = Sqr(nx * nx + nz * nz)
			For k = 0 To 3
				VertexNormal s, v + k, -nx / nl, 0, -nz / nl
			Next
		Else
			v = AddVertex(s, x - w / 2, y + h, z - d / 2, 0, 0) : AddVertex s, x - w / 2, y + h, z + d / 2, 0, 0.1
			AddVertex s, x + w / 2, y + h, z + d / 2, 0.1, 0.1 : AddVertex s, x + w / 2, y + h, z - d / 2, 0.1, 0
			For k = 0 To 3
				VertexNormal s, v + k, 0, 1, 0
			Next
		EndIf
		For k = 0 To 3
			VertexColor s, v + k, r, g, b
		Next
		AddTriangle s, v, v + 1, v + 2 : AddTriangle s, v, v + 2, v + 3
	Next
End Function

; The towers of chunk ci, cj: near with their details, else plain boxes; from the chunk's own seed, so both levels match.
Function CtChunk(ci, cj, near)
	m = CreateMesh(JourneyScene)
	s = CreateSurface(m)
	saved = BenchState
	For bj = 0 To CT_CHUNK - 1
		For bi = 0 To CT_CHUNK - 1
			i = ci * CT_CHUNK + bi : j = cj * CT_CHUNK + bj
			BenchSeedRnd i * 7919 + j * 104729 + 3
			x# = ct_x0 + (i + 0.5) * CT_BLOCK : z# = ct_z0 + (j + 0.5) * CT_BLOCK
			dx# = x - CT_PADX : dz# = z - CT_PADZ
			; The spaceport and its plaza stay free.
			If dx * dx + dz * dz > 260 * 260 Then
				d# = Sqr((x - TE_CITYX) ^ 2 + (z - TE_CITYZ) ^ 2)
				h# = BenchRnd(20, 60) + 320 * (1 - d / TE_CITYR) ^ 2 * BenchRnd(0.4, 1.2)
				w# = BenchRnd(30, 56) : dd# = BenchRnd(30, 56)
				g = JourneyRndInt(150, 230)
				If CountVertices(s) > 60000 Then s = CreateSurface(m)
				CtBox s, x, TE_CITYH, z, w, h, dd, g, g, g + 10
				ct_towers = ct_towers + 1
				If near Then
					; Set-backs, machinery on the roofs, spires on the tall ones.
					If h > 120 Then CtBox s, x, TE_CITYH + h, z, w * 0.7, h * 0.25, dd * 0.7, g, g, g + 10 : h = h * 1.25
					For k = 1 To Int(8 * JourneyDetail * CT_GPU)
						CtBox s, x + BenchRnd(-w, w) * 0.3, TE_CITYH + h, z + BenchRnd(-dd, dd) * 0.3, BenchRnd(2, 8), BenchRnd(1, 5), BenchRnd(2, 8), 120, 120, 125
					Next
					If h > 200 Then CtBox s, x, TE_CITYH + h, z, 2, h * 0.3, 2, 200, 200, 210
				EndIf
			EndIf
		Next
	Next
	BenchState = saved
	EntityTexture m, ct_tex
	EntityFX m, 2
	Return m
End Function

Function CityCreate()
	ct_tex = CtTexture()
	ct_x0 = TE_CITYX - CT_BLOCKS * CT_BLOCK / 2 : ct_z0 = TE_CITYZ - CT_BLOCKS * CT_BLOCK / 2
	ct_walker = JourneyWalker()
	ct_car = CreateMesh(JourneyScene)
	s = CreateSurface(ct_car)
	SpPart s, 0, 0, 0, 0, 0, 2.2, 1.2, 5, 0, 0, 0, 200, 200, 210
	SpPart s, 3, 6, 0, 0.6, 0.6, 1.8, 0.8, 2.2, 0, 0, 0, 40, 60, 90
	SpPart s, 0, 0, 0, -0.2, -2.6, 2.0, 0.3, 0.2, 0, 0, 0, 255, 60, 40
	EntityFX ct_car, 2
	HideEntity ct_car
	; The landing pad: a disc with lights around it.
	ct_pad = CreateCylinder(32, True, JourneyScene)
	ScaleEntity ct_pad, 40, 0.5, 40
	PositionEntity ct_pad, CT_PADX, TE_CITYH + 0.3, CT_PADZ
	EntityColor ct_pad, 90, 95, 100
	EntityTexture ct_pad, JourneyTexture(TEX_METAL, 64)
	glow = JourneyTexture(TEX_PARTICLE, 32)
	For k = 0 To 15
		CtLight(k) = CreateSprite(JourneyScene)
		PositionEntity CtLight(k), CT_PADX + Cos(k * 22.5) * 42, TE_CITYH + 1.5, CT_PADZ + Sin(k * 22.5) * 42
		ScaleSprite CtLight(k), 2.5, 2.5
		EntityTexture CtLight(k), glow
		EntityBlend CtLight(k), 3
		EntityColor CtLight(k), 120, 255, 160
		EntityFX CtLight(k), 1
	Next
	HideEntity ct_pad
	For k = 0 To 15
		HideEntity CtLight(k)
	Next
	ct_crowd = JourneyLoadSound(JOURNEY_STREAM$, True)
	ct_walkers = Int(500 * JourneyScale * CT_CPU) + 10
	ct_cars = Int(600 * JourneyScale * CT_CPU) + 10
	ct_built = 0 : ct_freed = 0 : ct_towers = 0 : ct_turns = 0 : ct_spawned = 0
End Function

; One frame of the city; on: in reach (chunks, people and cars stream in), otherwise everything goes again.
Function CityUpdate(on, frame)
	cx# = EntityX(sp_cam, True) : cz# = EntityZ(sp_cam, True)
	made = False
	For cj = 0 To CT_CHUNKS - 1
		For ci = 0 To CT_CHUNKS - 1
			mx# = ct_x0 + (ci + 0.5) * CT_CHUNK * CT_BLOCK - cx : mz# = ct_z0 + (cj + 0.5) * CT_CHUNK * CT_BLOCK - cz
			d# = Sqr(mx * mx + mz * mz)
			want = 0
			If on Then
				If d < 6000 Then want = 1
				If d < 1400 Then want = 2
			EndIf
			; Far: plain boxes; near: the details as well (the plain ones hidden).
			If want >= 1 And CtFar(ci, cj) = 0 And made = False Then CtFar(ci, cj) = CtChunk(ci, cj, False) : made = True : ct_built = ct_built + 1
			If want = 2 And CtNear(ci, cj) = 0 And made = False Then CtNear(ci, cj) = CtChunk(ci, cj, True) : made = True : ct_built = ct_built + 1
			If want < 2 And CtNear(ci, cj) <> 0 Then FreeEntity CtNear(ci, cj) : CtNear(ci, cj) = 0 : ct_freed = ct_freed + 1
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
		If ct_padshown Then
			ct_padshown = False
			HideEntity ct_pad
			For k = 0 To 15
				HideEntity CtLight(k)
			Next
		EndIf
		Return
	EndIf
	If ct_padshown = False Then
		ct_padshown = True
		ShowEntity ct_pad
		For k = 0 To 15
			ShowEntity CtLight(k)
		Next
		JourneyEmit ct_crowd, ct_pad
		If ct_reverb = 0 Then ct_reverb = JourneyKeepFx(JourneyReverb(0.6, 0.25))
	EndIf
	For k = 0 To 15
		If ((frame / 8 + k) Mod 16) < 2 Then EntityAlpha CtLight(k), 1 Else EntityAlpha CtLight(k), 0.3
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
	While n < ct_cars And k < 16
		c.CtCar = New CtCar
		c\ent = CopyEntity(ct_car, JourneyScene)
		ShowEntity c\ent
		EntityColor c\ent, JourneyRndInt(120, 255), JourneyRndInt(120, 255), JourneyRndInt(120, 255)
		c\dir = JourneyRndInt(0, 3)
		lane = JourneyRndInt(0, CT_BLOCKS - 1)
		c\y = TE_CITYH + 30 + JourneyRndInt(0, 4) * 25
		If c\dir < 2 Then
			c\z = ct_z0 + lane * CT_BLOCK + 3 + 6 * c\dir : c\x = ct_x0 + BenchRnd(0, CT_BLOCKS * CT_BLOCK)
		Else
			c\x = ct_x0 + lane * CT_BLOCK + 3 + 6 * (c\dir - 2) : c\z = ct_z0 + BenchRnd(0, CT_BLOCKS * CT_BLOCK)
		EndIf
		c\speed = BenchRnd(0.6, 1.4)
		Select c\dir
			Case 0 : RotateEntity c\ent, 0, -90, 0
			Case 1 : RotateEntity c\ent, 0, 90, 0
			Case 2 : RotateEntity c\ent, 0, 0, 0
			Default : RotateEntity c\ent, 0, 180, 0
		End Select
		n = n + 1 : k = k + 1 : ct_spawned = ct_spawned + 1
	Wend
	size# = CT_BLOCKS * CT_BLOCK
	For c.CtCar = Each CtCar
		Select c\dir
			Case 0 : c\x = c\x + c\speed
			Case 1 : c\x = c\x - c\speed
			Case 2 : c\z = c\z + c\speed
			Default : c\z = c\z - c\speed
		End Select
		If c\x > ct_x0 + size Then c\x = c\x - size
		If c\x < ct_x0 Then c\x = c\x + size
		If c\z > ct_z0 + size Then c\z = c\z - size
		If c\z < ct_z0 Then c\z = c\z + size
		PositionEntity c\ent, c\x, c\y, c\z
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
	Return " city_built=" + ct_built + " city_freed=" + ct_freed + " towers=" + ct_towers + " walkers=" + ct_walkers + " cars=" + ct_cars + " spawned=" + ct_spawned + " turns=" + ct_turns
End Function

Function CityFree()
	Delete Each CtPerson
	Delete Each CtCar
End Function
