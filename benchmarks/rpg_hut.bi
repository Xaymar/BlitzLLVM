; RPG segment 1, the hut: a furnished room lit by a fire and candles. The player gets up from the bed, takes potions, coins, a key and
; a mushroom from the table and the shelf (CameraPick shows what is aimed at, LinePick takes it), opens a chest, equips the armour in
; it through the inventory window, and walks out of the door. The HUD, the sword in hand and the inventory are the single-surface UI.

Global hut_camera
Global hut_fireps.JourneyPs, hut_firelight, hut_lid, hut_door, hut_sword, hut_step
Global hut_picks, hut_aims, hut_hits, hut_props, hut_boards, hut_fades, hut_swaps, hut_near
Dim HutItem(7), HutItemKind(7), HutTaken(7)
Const HUT_TEXTURES = 64, HUT_BOOKMAX = 511, HUT_CANDLEMAX = 255, HUT_CHIPMAX = 16383
Global hut_haze.JourneyPs, hut_smoke.JourneyPs
Global hut_clutter, hut_candles, hut_bodies, hut_books, hut_chips, hut_nextchip, hut_respawns
Dim HutTex(HUT_TEXTURES - 1)
Dim HutCandle(HUT_CANDLEMAX), HutCandlePhase#(HUT_CANDLEMAX)
Dim HutShelfBody(3), HutBook(HUT_BOOKMAX), HutChip(HUT_CHIPMAX)
Dim HutSegX0#(5), HutSegZ0#(5), HutSegX1#(5), HutSegZ1#(5), HutSegNX#(5), HutSegNZ#(5)
; Scale and detail are multiplied by these, tuned on Areldir (7 Dec 2026, third run: CPU 1.8 ms, GPU 12.8 ms with the haze and smoke
; still on the scale) toward 8 ms each.
Const HUT_CPU# = 10.0, HUT_GPU# = 1.2
Const HUT_VARIANTS = 4
Dim HutProfileX#(64), HutProfileY#(64), HutProfileNX#(64), HutProfileNY#(64)
Dim HutBoardMesh(HUT_VARIANTS - 1, 2)

; A board in three levels of detail, crossfaded by its distance to the camera: level 0 (about 10000 triangles, every groove of the
; grain) up to 2 units, level 1 (about 1000) from 2.8 to 6, level 2 (268) beyond 7.5. Only what is drawn is there: one copy of a
; template, and in between two, linked with EntityCrossFade (HutBoardShow).
Type HutPlank
	Field lod[2], shown                ; the copies (0: none), and which are there: 1, 2 and 4 for the levels 0, 1 and 2
	Field variant, tone
	Field x0#, y0#, z0#, x1#, y1#, z1#
End Type

; An item on the table or the shelf that can be picked up: a small shape that picks as a box.
Function HutPickable(index, kind, x#, y#, z#)
	Select ItemIcon(kind) Mod 16
		Case 0 : e = CreateCylinder(8, True, JourneyScene) : ScaleEntity e, 0.06, 0.1, 0.06 : EntityColor e, 200, 40, 50
		Case 5 : e = CreateCylinder(10, True, JourneyScene) : ScaleEntity e, 0.12, 0.02, 0.12 : EntityColor e, 230, 190, 40
		Case 6 : e = CreateCube(JourneyScene) : ScaleEntity e, 0.1, 0.02, 0.03 : EntityColor e, 210, 180, 80
		Default : e = CreateSphere(8, JourneyScene) : ScaleEntity e, 0.08, 0.06, 0.08 : EntityColor e, 200, 60, 50
	End Select
	PositionEntity e, x, y, z
	EntityPickMode e, 1
	EntityRadius e, 0.15
	NameEntity e, index
	HutItem(index) = e : HutItemKind(index) = kind : HutTaken(index) = False
End Function

; A board with bevelled edges, 1 x 1 x 1 along z, hidden: an octagon across with each of its 8 sides in `per` pieces, in `segs` pieces
; along its length. Level 0 and 1 carve the grain into it (grooves that wander along the board, a slight warp and a knot), the same
; shape at both levels so that the crossfade does not jump; level 2 is plain (8 x 16, 268 triangles).
Function HutBoardTemplate(variant, per, segs)
	m = CreateMesh(JourneyScene)
	surf = CreateSurface(m)
	c# = 0.18
	n = 8 * per
	For k = 0 To 7
		Select k
			Case 0 : ax# = -0.5 + c : ay# = 0.5 : bx# = 0.5 - c : by# = 0.5
			Case 1 : ax# = 0.5 - c : ay# = 0.5 : bx# = 0.5 : by# = 0.5 - c
			Case 2 : ax# = 0.5 : ay# = 0.5 - c : bx# = 0.5 : by# = -0.5 + c
			Case 3 : ax# = 0.5 : ay# = -0.5 + c : bx# = 0.5 - c : by# = -0.5
			Case 4 : ax# = 0.5 - c : ay# = -0.5 : bx# = -0.5 + c : by# = -0.5
			Case 5 : ax# = -0.5 + c : ay# = -0.5 : bx# = -0.5 : by# = -0.5 + c
			Case 6 : ax# = -0.5 : ay# = -0.5 + c : bx# = -0.5 : by# = 0.5 - c
			Default : ax# = -0.5 : ay# = 0.5 - c : bx# = -0.5 + c : by# = 0.5
		End Select
		For q = 0 To per - 1
			f# = Float(q) / per
			HutProfileX(k * per + q) = ax + (bx - ax) * f : HutProfileY(k * per + q) = ay + (by - ay) * f
			; Outwards, across the side.
			HutProfileNX(k * per + q) = by - ay : HutProfileNY(k * per + q) = ax - bx
		Next
	Next
	For k = 0 To n - 1
		l# = Sqr(HutProfileNX(k) * HutProfileNX(k) + HutProfileNY(k) * HutProfileNY(k))
		HutProfileNX(k) = HutProfileNX(k) / l : HutProfileNY(k) = HutProfileNY(k) / l
	Next
	HutProfileX(n) = HutProfileX(0) : HutProfileY(n) = HutProfileY(0) : HutProfileNX(n) = HutProfileNX(0) : HutProfileNY(n) = HutProfileNY(0)
	carve = per > 1
	For seg = 0 To segs
		z# = -0.5 + Float(seg) / segs
		warp# = Sin(z * 180 + variant * 50) * 0.03 * carve
		For k = 0 To n
			px# = HutProfileX(k) : py# = HutProfileY(k)
			If carve Then
				; Grooves of the grain: they wander a little across the board along its length; a knot in one place.
				u# = Float(k) / n * 360 * 6 + Sin(z * 300 + variant * 90 + k * 3) * 40
				g# = Sin(u) * 0.008
				kz# = z - (variant * 0.21 - 0.3) : ku# = Float(k) / n - 0.15 - variant * 0.2
				knot# = kz * kz * 60 + ku * ku * 200
				If knot < 1 Then g = g - (1 - knot) * 0.05
				px = px + HutProfileNX(k) * g : py = py + HutProfileNY(k) * g + warp
			EndIf
			AddVertex surf, px, py, z, Float(k) / n, Float(seg) / segs
		Next
	Next
	For seg = 0 To segs - 1
		For k = 0 To n - 1
			v = seg * (n + 1) + k
			AddTriangle surf, v, v + 1, v + n + 2
			AddTriangle surf, v, v + n + 2, v + n + 1
		Next
	Next
	For e = 0 To 1
		z# = -0.5 + e
		b = CountVertices(surf)
		For k = 0 To n - 1
			AddVertex surf, HutProfileX(k), HutProfileY(k), z, HutProfileX(k) + 0.5, HutProfileY(k) + 0.5
		Next
		For k = 1 To n - 2
			If e = 0 Then AddTriangle surf, b, b + k + 1, b + k Else AddTriangle surf, b, b + k, b + k + 1
		Next
	Next
	UpdateNormals m
	HideEntity m
	Return m
End Function

; A board of w x h x d centred at x, y, z, in a wood colour of its own. HutBoardLods places the copies of its levels of detail.
Function HutBoard(x#, y#, z#, w#, h#, d#, tex)
	b.HutPlank = New HutPlank
	b\x0 = x - w / 2 : b\y0 = y - h / 2 : b\z0 = z - d / 2
	b\x1 = x + w / 2 : b\y1 = y + h / 2 : b\z1 = z + d / 2
	b\variant = hut_boards Mod HUT_VARIANTS
	b\tone = JourneyRndInt(-25, 25)
	hut_boards = hut_boards + 1
End Function

; Level l of board b: a copy of its template, turned so that the length of the template runs along the longest side.
Function HutBoardCopy(b.HutPlank, l)
	w# = b\x1 - b\x0 : h# = b\y1 - b\y0 : d# = b\z1 - b\z0
	e = CopyEntity(HutBoardMesh(b\variant, l), JourneyScene)
	If h >= w And h >= d Then
		RotateEntity e, 90, 0, 0 : ScaleEntity e, w, d, h
	ElseIf w >= d Then
		RotateEntity e, 0, 90, 0 : ScaleEntity e, d, h, w
	Else
		ScaleEntity e, w, h, d
	EndIf
	PositionEntity e, (b\x0 + b\x1) / 2, (b\y0 + b\y1) / 2, (b\z0 + b\z1) / 2
	EntityColor e, 160 + b\tone, 115 + b\tone, 80 + b\tone
	ShowEntity e
	b\lod[l] = e
End Function

; Board b is drawn with the levels in shown (1, 2 and 4 for the levels 0, 1 and 2): copies the ones that are missing, frees the others.
Function HutBoardShow(b.HutPlank, shown)
	If b\shown = shown Then Return
	For l = 0 To 2
		If shown And (1 Shl l) Then
			; What was fading out or in is solid again (freeing the other one ended the crossfade).
			If b\lod[l] = 0 Then HutBoardCopy b, l Else EntityAlpha b\lod[l], 1
		ElseIf b\lod[l] <> 0 Then
			FreeEntity b\lod[l]
			b\lod[l] = 0
		EndIf
	Next
	b\shown = shown
	hut_swaps = hut_swaps + 1
End Function

; The level of detail of every board: the distance from the camera to the nearest point of the board picks the level, or the two
; levels that it crossfades between.
Function HutBoardLods()
	cx# = EntityX(hut_camera, True) : cy# = EntityY(hut_camera, True) : cz# = EntityZ(hut_camera, True)
	For b.HutPlank = Each HutPlank
		dx# = 0 : dy# = 0 : dz# = 0
		If cx < b\x0 Then dx = b\x0 - cx
		If cx > b\x1 Then dx = cx - b\x1
		If cy < b\y0 Then dy = b\y0 - cy
		If cy > b\y1 Then dy = cy - b\y1
		If cz < b\z0 Then dz = b\z0 - cz
		If cz > b\z1 Then dz = cz - b\z1
		d# = Sqr(dx * dx + dy * dy + dz * dz)
		If d <= 2 Then
			HutBoardShow b, 1
			hut_near = hut_near + 1
		ElseIf d < 2.8 Then
			HutBoardShow b, 1 + 2
			EntityCrossFade b\lod[0], b\lod[1], (d - 2) / 0.8
			hut_fades = hut_fades + 1
		ElseIf d <= 6 Then
			HutBoardShow b, 2
		ElseIf d < 7.5 Then
			HutBoardShow b, 2 + 4
			EntityCrossFade b\lod[1], b\lod[2], (d - 6) / 1.5
			hut_fades = hut_fades + 1
		Else
			HutBoardShow b, 4
		EndIf
	Next
End Function

; Takes the item that the camera aims at: a LinePick of 3 units along the view. Returns True if one was taken.
Function HutTake()
	TFormVector 0, 0, 3, hut_camera, 0
	hit = LinePick(EntityX(hut_camera, True), EntityY(hut_camera, True), EntityZ(hut_camera, True), TFormedX(), TFormedY(), TFormedZ())
	hut_picks = hut_picks + 1
	If hit = 0 Then Return False
	If EntityName(hit) = "" Then Return False
	i = Int(EntityName(hit))
	If HutItem(i) <> hit Then Return False
	If HutItemKind(i) = ITEM_COIN Then GameGive ITEM_COIN, 15 Else GameGive HutItemKind(i), 1
	GameFloatWorld "+" + ItemName(HutItemKind(i)), PickedX(), PickedY(), PickedZ(), 255, 230, 160
	GameXp 10
	EntityPickMode hit, 0
	HideEntity hit
	HutTaken(i) = True
	hut_hits = hut_hits + 1
	Return True
End Function

; 64 small textures (labels, cloth, glaze, wood), one of which each piece of clutter gets: the renderer can not put them in one batch.
Function HutTextures()
	For t = 0 To HUT_TEXTURES - 1
		tex = CreateTexture(32, 32, 1 + 8)
		buffer = TextureBuffer(tex)
		LockBuffer buffer
		r = 60 + (t * 53) Mod 180 : g = 50 + (t * 97) Mod 170 : b = 40 + (t * 31) Mod 160
		For y = 0 To 31
			For x = 0 To 31
				n# = JourneyNoise(x * 0.3 + t * 7, y * 0.3)
				Select t Mod 4
					Case 0 : If (y / 4) And 1 Then k# = 0.6 Else k# = 1.0
					Case 1 : If ((x / 8) + (y / 8)) And 1 Then k# = 0.7 Else k# = 1.0
					Case 2 : k# = 0.6 + n * 0.6
					Default : If y > 10 And y < 22 Then k# = 1.3 Else k# = 0.8
				End Select
				WritePixelFast x, y, JourneyRGB(r * k, g * k, b * k), buffer
			Next
		Next
		UnlockBuffer buffer
		HutTex(t) = tex
	Next
End Function

; A shelf along one wall from x0, z0 to x1, z1 (nx, nz into the room).
Function HutSegment(i, x0#, z0#, x1#, z1#, nx#, nz#)
	HutSegX0(i) = x0 : HutSegZ0(i) = z0 : HutSegX1(i) = x1 : HutSegZ1(i) = z1 : HutSegNX(i) = nx : HutSegNZ(i) = nz
End Function

; Shelves on the walls, four high and two rows deep, full of clutter: jars, boxes, pots and bottles, each a mesh of its own (no
; copies) with one of the 64 textures, and candles, each with a flickering light.
Function HutClutter(planks)
	HutSegment 0, -4.6, 3.83, -2.0, 3.83, 0, -1
	HutSegment 1, 2.0, 3.83, 4.6, 3.83, 0, -1
	HutSegment 2, -4.6, -3.83, -1.4, -3.83, 0, 1
	HutSegment 3, 1.4, -3.83, 4.6, -3.83, 0, 1
	HutSegment 4, -4.83, -3.6, -4.83, 3.6, 1, 0
	HutSegment 5, 4.83, -3.6, 4.83, 0.6, -1, 0
	target = Int(2000 * JourneyDetail * HUT_GPU) + 50
	chance# = target / 2300.0
	hut_candles = 0
	ncandles = Int(40 * JourneyDetail * HUT_GPU) + 3
	If ncandles > HUT_CANDLEMAX + 1 Then ncandles = HUT_CANDLEMAX + 1
	; Where the candles go: evenly along all the shelves, on the front rows.
	total# = 0
	For i = 0 To 5
		total = total + Sqr((HutSegX1(i) - HutSegX0(i)) ^ 2 + (HutSegZ1(i) - HutSegZ0(i)) ^ 2) * 4
	Next
	gap# = total / ncandles
	nextcandle# = gap / 2 : run# = 0
	For i = 0 To 5
		dx# = HutSegX1(i) - HutSegX0(i) : dz# = HutSegZ1(i) - HutSegZ0(i)
		l# = Sqr(dx * dx + dz * dz)
		dx = dx / l : dz = dz / l
		For level = 0 To 3
			y# = 1.75 + level * 0.35
			board = JourneyBox(0, (HutSegX0(i) + HutSegX1(i)) / 2 + HutSegNX(i) * 0.0, y - 0.04, (HutSegZ0(i) + HutSegZ1(i)) / 2 + HutSegNZ(i) * 0.0, Abs(dx) * l + Abs(HutSegNX(i)) * 0.34, 0.04, Abs(dz) * l + Abs(HutSegNZ(i)) * 0.34, 140, 95, 60)
			EntityTexture board, planks
			For row = 0 To 1
				depth# = -0.09 + row * 0.18
				t# = 0.05
				While t < l - 0.05
					w# = BenchRnd(0.04, 0.1)
					x# = HutSegX0(i) + dx * (t + w / 2) - HutSegNX(i) * depth
					z# = HutSegZ0(i) + dz * (t + w / 2) - HutSegNZ(i) * depth
					If row = 0 And run + t >= nextcandle And hut_candles < ncandles Then
						c = CreateCylinder(8, True, JourneyScene) : ScaleEntity c, 0.025, 0.07, 0.025 : PositionEntity c, x, y + 0.07, z
						EntityColor c, 240, 235, 210
						f = CreateSphere(6, c) : ScaleEntity f, 0.4, 0.5, 0.4 : PositionEntity f, 0, 1.4, 0 : EntityColor f, 255, 200, 90 : EntityFX f, 1
						light = CreateLight(2, JourneyScene) : PositionEntity light, x, y + 0.25, z : LightRange light, 2.5 : LightColor light, 120, 90, 50
						HutCandle(hut_candles) = light : HutCandlePhase(hut_candles) = hut_candles * 37.0
						hut_candles = hut_candles + 1
						nextcandle = nextcandle + gap
					ElseIf BenchRnd(0, 1) < chance Then
						kind = JourneyRndInt(0, 3)
						h# = BenchRnd(0.05, 0.22)
						Select kind
							Case 0 : e = CreateCylinder(12, True, JourneyScene) : ScaleEntity e, w / 2, h / 2, w / 2
							Case 1 : e = CreateCube(JourneyScene) : ScaleEntity e, w / 2, h / 2, BenchRnd(0.03, 0.07)
							Case 2 : e = CreateSphere(8, JourneyScene) : h = w : ScaleEntity e, w / 2, w / 2, w / 2
							Default
								e = CreateCylinder(10, True, JourneyScene) : ScaleEntity e, w / 3, h / 2, w / 3
								neck = CreateCylinder(6, True, e) : ScaleEntity neck, 0.4, 0.3, 0.4 : PositionEntity neck, 0, 1.3, 0
						End Select
						PositionEntity e, x, y + h / 2, z
						TurnEntity e, 0, BenchRnd(0, 360), 0
						EntityTexture e, HutTex(JourneyRndInt(0, HUT_TEXTURES - 1))
						hut_clutter = hut_clutter + 1
					EndIf
					t = t + w + 0.01
				Wend
			Next
			run = run + l
		Next
	Next
End Function

; The bookcase on the wall at x = 5: four boards (static bodies) with books and bottles on them (dynamic bodies). When the mushroom
; is taken the boards give way, and everything falls.
Function HutBookcase(planks)
	PhysicsGravity 0, -9.81, 0
	PhysicsDeterministic True
	ground = CreatePhysicsBody(1, 1, 6, 0.5, 5) : PositionEntity ground, 0, -0.5, 0
	wall = CreatePhysicsBody(1, 1, 0.1, 2, 5) : PositionEntity wall, 5.05, 1.6, 0
	wall = CreatePhysicsBody(1, 1, 0.1, 2, 5) : PositionEntity wall, -5.05, 1.6, 0
	wall = CreatePhysicsBody(1, 1, 6, 2, 0.1) : PositionEntity wall, 0, 1.6, 4.05
	wall = CreatePhysicsBody(1, 1, 6, 2, 0.1) : PositionEntity wall, 0, 1.6, -4.05
	hut_bodies = 5
	For s = 0 To 3
		; Static until they give way: a kinematic board placed before the first PhysicsUpdate sweeps from the origin to its place and
		; knocks the books away.
		body = CreatePhysicsBody(1, 1, 0.25, 0.025, 1.2)
		PositionEntity body, 4.7, 0.525 + s * 0.6, 2.4
		board = JourneyBox(body, 0, -0.025, 0, 0.5, 0.05, 2.4, 140, 95, 60) : EntityTexture board, planks
		HutShelfBody(s) = body
		hut_bodies = hut_bodies + 1
	Next
	hut_books = 0
	n = Int(300 * JourneyScale * HUT_CPU) + 24
	For s = 0 To 3
		top# = 0.55 + s * 0.6
		For row = 0 To 1
			x# = 4.57 + row * 0.26
			z# = 1.25
			While z < 3.5 And hut_books < n And hut_books <= HUT_BOOKMAX
				If JourneyRndInt(0, 3) = 0 Then
					th# = 0.09
					zc# = z + th / 2
					free = True
					; Room for the key and the mushroom on the front row.
					If row = 0 And s = 1 And Abs(zc - 2.0) < 0.15 Then free = False
					If row = 0 And s = 2 And Abs(zc - 2.9) < 0.15 Then free = False
					If free Then
						b = CreatePhysicsBody(5, 3, 0.045, 0.12, 0) : PositionEntity b, x, top + 0.122, zc
						v = CreateCylinder(12, True, b) : ScaleEntity v, 0.045, 0.12, 0.045
						EntityColor v, BenchRnd(40, 120), BenchRnd(80, 160), BenchRnd(40, 120) : EntityAlpha v, 0.8
					EndIf
				Else
					th# = BenchRnd(0.04, 0.07)
					h# = BenchRnd(0.2, 0.32)
					zc# = z + th / 2
					free = True
					If row = 0 And s = 1 And Abs(zc - 2.0) < 0.15 Then free = False
					If row = 0 And s = 2 And Abs(zc - 2.9) < 0.15 Then free = False
					If free Then
						b = CreatePhysicsBody(1, 3, 0.11, h / 2, th / 2) : PositionEntity b, x, top + h / 2 + 0.002, zc
						v = JourneyBox(b, 0, -h / 2, 0, 0.22, h, th, BenchRnd(60, 200), BenchRnd(30, 120), BenchRnd(20, 90))
						EntityTexture v, HutTex(JourneyRndInt(0, HUT_TEXTURES - 1))
					EndIf
				EndIf
				If free Then
					HutBook(hut_books) = b
					hut_books = hut_books + 1 : hut_bodies = hut_bodies + 1
				EndIf
				z = z + th + 0.008
			Wend
		Next
	Next
End Function

; Haze in the air and smoke from the fire: large soft sprites, blended (drawn over each other many times: fill rate).
; Haze and smoke are large blended sprites, so their cost is overdraw: they grow with the detail, not the scale.
Function HutAir()
	tex = JourneyTexture(TEX_PARTICLE, 64)
	hut_haze = JourneyPsCreate(Int(4000 * JourneyDetail * HUT_GPU) + 50, tex, 1, 600, 0.8, 0.002, 0, 200, 170, 130)
	hut_haze\alpha = 0.06 : hut_haze\fadein = True
	hut_smoke = JourneyPsCreate(Int(2400 * JourneyDetail * HUT_GPU) + 50, tex, 1, 360, 0.3, 0.004, -0.00002, 90, 85, 80)
	hut_smoke\alpha = 0.25 : hut_smoke\fadein = True
	; Already there when the segment starts.
	For f = 1 To 600
		HutAirStep()
	Next
End Function

Function HutAirStep()
	For k = 1 To hut_haze\cap / 600 + 1
		JourneyPsEmit hut_haze, 1, BenchRnd(-4.5, 4.5), BenchRnd(0.3, 3.0), BenchRnd(-3.5, 3.5), 0.002, 0
	Next
	JourneyPsEmit hut_smoke, hut_smoke\cap / 360 + 1, 0, 0.8, 3.4, 0.004, 0.004
	JourneyPsUpdate hut_haze, hut_camera
	JourneyPsUpdate hut_smoke, hut_camera
End Function

Function HutCreate()
	hut_camera = JourneyCamera(0, 0, 0, 60)
	JourneyListener hut_camera
	AmbientLight 35, 30, 30
	JourneyKeepFx JourneyReverb(0.25, 0.25)
	UiAttach hut_camera
	JourneyLoading "Loading the hut...", 0.3
	planks = JourneyTexture(TEX_BARK, 128)
	ScaleTexture planks, 0.5, 2
	stone = JourneyTexture(TEX_ROCK, 64)
	metal = JourneyTexture(TEX_METAL, 32)

	; The room: 10 x 8, 3.2 high, a door in the wall at z = -4, built of boards: the floor of boards 0.2 wide in two lengths, the walls
	; of upright boards 0.08 wide (shorter over the door), the ceiling of boards on beams, posts at the corners and every 2 units.
	For v = 0 To HUT_VARIANTS - 1
		JourneyLoading "Cutting boards...", 0.1 + 0.05 * v
		HutBoardMesh(v, 0) = HutBoardTemplate(v, 6, 104)
		HutBoardMesh(v, 1) = HutBoardTemplate(v, 2, 30)
		HutBoardMesh(v, 2) = HutBoardTemplate(v, 1, 16)
		For l = 0 To 2
			JourneyMaterialApply HutBoardMesh(v, l), TEX_BARK, 128, 0.5, 2
		Next
	Next
	hut_boards = 0 : hut_fades = 0 : hut_swaps = 0 : hut_near = 0
	For i = 0 To 99
		x# = -4.95 + i * 0.1
		cut# = BenchRnd(-2, 2)
		HutBoard x, -0.05, (-4 + cut) / 2, 0.095, 0.1, 4 + cut, planks
		HutBoard x, -0.05, (4 + cut) / 2, 0.095, 0.1, 4 - cut, planks
		HutBoard x, 3.25, 0, 0.095, 0.08, 8, planks
	Next
	; The walls at x = -5 and x = 5 (8 long) and at z = 4 and z = -4 (10 long, the door from x = -1 to 1).
	For i = 0 To 99
		z# = -3.96 + i * 0.08
		HutBoard -5, 1.6, z, 0.1, 3.2, 0.075, planks
		HutBoard 5, 1.6, z, 0.1, 3.2, 0.075, planks
	Next
	For i = 0 To 124
		x# = -4.96 + i * 0.08
		HutBoard x, 1.6, 4, 0.075, 3.2, 0.1, planks
		If x > -1.05 And x < 1.05 Then
			HutBoard x, 2.75, -4, 0.075, 0.9, 0.1, planks
		Else
			HutBoard x, 1.6, -4, 0.075, 3.2, 0.1, planks
		EndIf
	Next
	For i = 0 To 4
		HutBoard -4 + i * 2, 3.05, 0, 0.25, 0.3, 8, planks
	Next
	For i = 0 To 5
		HutBoard -5 + i * 2, 1.6, -3.85, 0.25, 3.2, 0.25, planks
		HutBoard -5 + i * 2, 1.6, 3.85, 0.25, 3.2, 0.25, planks
	Next
	For i = 0 To 3
		HutBoard -4.85, 1.6, -2 + i * 2 - 1, 0.25, 3.2, 0.25, planks
		HutBoard 4.85, 1.6, -2 + i * 2 - 1, 0.25, 3.2, 0.25, planks
	Next
	; The door, turning on its hinge at x = -1.
	hinge = CreatePivot(JourneyScene)
	PositionEntity hinge, -1, 0, -4
	hut_door = hinge
	d = JourneyBox(hinge, 1, 0, 0, 2, 2.2, 0.1, 120, 80, 50) : EntityTexture d, planks
	JourneyBox d, 0.8, -0.05, -0.8, 0.1, 0.1, 0.2, 60, 60, 60

	; The bed along the wall at x = -5.
	JourneyBox 0, -3.8, 0, 2.6, 2.2, 0.45, 1.2, 110, 70, 45
	JourneyBox 0, -3.8, 0.45, 2.6, 2.1, 0.15, 1.1, 210, 200, 180
	JourneyBox 0, -4.6, 0.6, 2.6, 0.4, 0.12, 0.8, 240, 240, 235
	JourneyBox 0, -3.5, 0.6, 2.6, 1.3, 0.05, 1.12, 140, 40, 40
	; The table and chairs in the middle.
	top = JourneyBox(0, 1, 0.8, 0.6, 1.8, 0.08, 1.1, 150, 100, 60) : EntityTexture top, planks
	For i = 0 To 3
		JourneyBox 0, 1 + ((i And 1) * 2 - 1) * 0.8, 0, 0.6 + ((i / 2) * 2 - 1) * 0.45, 0.08, 0.8, 0.08, 120, 80, 50
	Next
	For i = 0 To 1
		cx# = 1 + (i * 2 - 1) * 1.3
		JourneyBox 0, cx, 0.45, 0.6, 0.5, 0.06, 0.5, 130, 90, 55
		JourneyBox 0, cx + (i * 2 - 1) * 0.22, 0.45, 0.6, 0.06, 0.6, 0.5, 130, 90, 55
	Next
	; The bookcase on the wall at x = 5 (physics), the shelves of clutter and candles on the other walls, haze and smoke.
	JourneyLoading "Filling the shelves...", 0.4
	HutTextures()
	hut_props = 0 : hut_clutter = 0
	HutBookcase planks
	HutChips()
	HutClutter planks
	; Models: two chairs (40000 triangles each), a second table with mugs, barrels, jars, a heap of coins and a gem on the shelf.
	chair = JourneyModel("chair.glb", False)
	For i = 0 To 1
		e = CopyEntity(chair, JourneyScene) : ShowEntity e : ScaleEntity e, 1.2, 1.2, 1.2
		PositionEntity e, 1 + (i * 2 - 1) * 1.4, 0, 0.6 : TurnEntity e, 0, 90 - i * 180, 0
		hut_props = hut_props + 1
	Next
	table = JourneyModel("table.glb", False)
	e = CopyEntity(table, JourneyScene) : ShowEntity e : PositionEntity e, 2.8, 0, -2.4 : TurnEntity e, 0, 90, 0
	beer = JourneyModel("beer.glb", False)
	For i = 0 To 5
		e = CopyEntity(beer, JourneyScene) : ShowEntity e : ScaleEntity e, 0.6, 0.6, 0.6 : PositionEntity e, 2.6 + (i Mod 2) * 0.4, 0.95, -3.2 + i * 0.3
	Next
	barrel = JourneyModel("barrel.glb", False)
	small = JourneyModel("smallbarrel.glb", False)
	For i = 0 To 5
		If i < 3 Then e = CopyEntity(barrel, JourneyScene) Else e = CopyEntity(small, JourneyScene)
		ShowEntity e : PositionEntity e, 4.3 - (i Mod 3) * 0.8, 0, -3.3 + (i / 3) * 0.8 + 1.6 : TurnEntity e, 0, i * 47, 0
		hut_props = hut_props + 1
	Next
	jar = JourneyModel("jar1.glb", False)
	For i = 0 To 3
		e = CopyEntity(jar, JourneyScene) : ShowEntity e : ScaleEntity e, 0.3, 0.3, 0.3 : PositionEntity e, -1.8 + i * 0.7, 0, 3.5
		hut_props = hut_props + 1
	Next
	coins = JourneyModel("coins.glb", False)
	e = CopyEntity(coins, JourneyScene) : ShowEntity e : ScaleEntity e, 0.5, 0.5, 0.5 : PositionEntity e, 3.0, 0.95, -2.0
	gem = JourneyModel("gem.glb", False)
	e = CopyEntity(gem, JourneyScene) : ShowEntity e : ScaleEntity e, 2, 2, 2 : PositionEntity e, 2.7, 0.97, -1.9
	hut_props = hut_props + 2
	JourneyBox 0, 0.5, 0, -0.5, 3, 0.02, 2.2, 120, 40, 40

	; The fireplace in the wall at z = 4 with its fire, a flickering light and the sound of the fire.
	For i = 0 To 6
		st = JourneyBox(0, -1.5 + (i Mod 2) * 3, 0, 3.6, 0.5, 1.4, 0.6, 140, 135, 130) : EntityTexture st, stone
	Next
	st = JourneyBox(0, 0, 1.4, 3.6, 3.5, 0.4, 0.8, 140, 135, 130) : EntityTexture st, stone
	hut_fireps = JourneyPsCreate(Int(8000 * JourneyScale * HUT_CPU) + 100, JourneyTexture(TEX_PARTICLE, 32), 3, 40, 0.12, 0.006, -0.0004, 255, 150, 60)
	hut_firelight = CreateLight(2, JourneyScene)
	PositionEntity hut_firelight, 0, 0.6, 3.3
	LightRange hut_firelight, 8
	For i = 0 To 2
		candle = CreateCylinder(6, True, JourneyScene) : ScaleEntity candle, 0.03, 0.08, 0.03 : PositionEntity candle, 0.4 + i * 0.5, 0.92, 0.6 + (i - 1) * 0.3
		EntityColor candle, 240, 235, 210
		l = CreateLight(2, JourneyScene) : PositionEntity l, 0.4 + i * 0.5, 1.1, 0.6 + (i - 1) * 0.3 : LightColor l, 120, 90, 50 : LightRange l, 3
	Next
	fire = CreatePivot(JourneyScene) : PositionEntity fire, 0, 0.5, 3.4
	JourneyEmit JourneyLoadSound(JOURNEY_STREAM$, True), fire
	hut_step = JourneyLoadSound(JOURNEY_STEP$, False)
	JourneyLoading "Loading the hut...", 0.7

	; The chest by the wall, with its lid on a hinge.
	chest = JourneyBox(0, -4.2, 0, -3.1, 1.0, 0.55, 0.6, 120, 80, 40) : EntityTexture chest, planks
	hut_lid = CreatePivot(JourneyScene) : PositionEntity hut_lid, -4.2, 0.55, -3.4
	lid = JourneyBox(hut_lid, 0, 0, 0.3, 1.0, 0.12, 0.62, 110, 75, 35) : EntityTexture lid, planks
	band = JourneyBox(hut_lid, 0, -0.01, 0.3, 1.04, 0.14, 0.1, 80, 80, 90) : EntityTexture band, metal

	; What can be picked up.
	HutPickable 0, ITEM_HEALTH, 0.7, 0.94, 0.4
	HutPickable 1, ITEM_COIN, 1.2, 0.86, 0.5
	HutPickable 2, ITEM_HEALTH, 1.6, 0.94, 0.7
	HutPickable 3, ITEM_KEY, 4.6, 1.15, 2.0
	HutPickable 4, ITEM_MUSHROOM, 4.6, 1.75, 2.9

	HutAir()

	; The sword in the right hand.
	hut_sword = CreatePivot(hut_camera)
	PositionEntity hut_sword, 0.38, -0.38, 0.75
	RotateEntity hut_sword, -40, 15, -25
	ScaleEntity hut_sword, 1.3, 1.3, 1.3
	blade = JourneyBox(hut_sword, 0, 0.1, 0, 0.06, 0.7, 0.015, 200, 200, 215) : EntityTexture blade, metal : EntityShininess blade, 0.8
	JourneyBox hut_sword, 0, 0.07, 0, 0.25, 0.04, 0.05, 120, 90, 40
	JourneyBox hut_sword, 0, -0.08, 0, 0.04, 0.16, 0.04, 70, 45, 30

	; The script: lying in the bed, getting up, the table, the shelf, the chest, the door.
	PathClear()
	PathKey 0.00, -4.0, 0.75, 2.6, -90, -80
	PathKey 0.05, -4.0, 0.75, 2.6, -90, -80
	PathKey 0.10, -3.2, 1.6, 1.8, -120, 10
	PathLook 0.17, 0.4, 1.6, -0.3, 0.7, 0.94, 0.4
	PathLook 0.21, 0.4, 1.6, -0.3, 0.7, 0.94, 0.4
	PathLook 0.23, 0.6, 1.6, -0.2, 1.2, 0.86, 0.5
	PathLook 0.26, 0.6, 1.6, -0.2, 1.2, 0.86, 0.5
	PathLook 0.28, 1.0, 1.6, -0.1, 1.6, 0.94, 0.7
	PathLook 0.31, 1.0, 1.6, -0.1, 1.6, 0.94, 0.7
	PathLook 0.38, 3.2, 1.6, 2.0, 4.6, 1.15, 2.0
	PathLook 0.41, 3.2, 1.6, 2.0, 4.6, 1.15, 2.0
	PathLook 0.43, 3.4, 1.6, 2.6, 4.6, 1.75, 2.9
	PathLook 0.46, 3.4, 1.6, 2.6, 4.6, 1.75, 2.9
	PathLook 0.53, -3.3, 1.6, -2.3, -4.2, 0.6, -3.1
	PathLook 0.78, -3.3, 1.6, -2.3, -4.2, 0.6, -3.1
	PathLook 0.84, -0.2, 1.6, -1.5, 0, 1.4, -4
	PathLook 0.92, -0.2, 1.6, -2.6, 0, 1.4, -6
	PathLook 1.00, 0.0, 1.6, -5.5, 0, 1.4, -9

	hut_picks = 0 : hut_aims = 0 : hut_hits = 0
	GameQuestAdd "A New Day", "Gather your things"
End Function

Function HutUpdate(frame, u#)
	EventStep u
	PathApply hut_camera, u
	HutBoardLods()
	; Walking: the sword sways and the steps sound.
	If PathSpeed > 0.004 Then
		JourneyStep hut_step, hut_camera, True
		TurnEntity hut_sword, Sin(frame * 16) * 0.4, 0, 0
	EndIf

	; What is aimed at: a CameraPick in the middle of the window every frame, its name as the tooltip when it is near.
	GameTooltip$ = ""
	hut_aims = hut_aims + 1
	hit = CameraPick(hut_camera, UiW / 2, UiH / 2)
	If hit <> 0 Then
		If EntityName(hit) <> "" And EntityDistance(hit, hut_camera) < 3 Then
			i = Int(EntityName(hit))
			If HutItem(i) = hit Then GameTooltip$ = "Take " + ItemName(HutItemKind(i))
		EndIf
	EndIf
	If Event(0.205) Or Event(0.25) Or Event(0.30) Or Event(0.40) Or Event(0.45) Then HutTake()
	If Event(0.46) Then GameQuestUpdate "A New Day", "Open the chest", False
	; The bookcase gives way.
	If Event(0.47) Then
		For s = 0 To 3
			PhysicsBodyMotion HutShelfBody(s), 3
			PhysicsLinearVelocity HutShelfBody(s), -0.8 - s * 0.2, 0.3, 0, True
			PhysicsAngularVelocity HutShelfBody(s), 0, 0, 40 + s * 15, True
		Next
	EndIf
	HutDust()
	PhysicsUpdate 1.0 / 60

	; The chest: the lid opens, its loot goes into the inventory.
	If Between(0.53, 0.57) Then RotateEntity hut_lid, -Blend(0.53, 0.57) * 100, 0, 0
	If Event(0.575) Then
		GameGive ITEM_MAIL, 1
		GameGive ITEM_COIN, 40
		GameGive ItemRandomLoot(), 1
		GameGive ItemRandomLoot(), 1
		GameXp 40
	EndIf
	; The inventory: the cursor goes to the chain mail, drags it onto the body and lets go.
	If Event(0.59) Then GameInventoryOpen = True : GameCursorX = UiW / 2 : GameCursorY = UiH / 2
	If Between(0.59, 0.76) Then
		slot = GameFind(ITEM_MAIL)
		If slot >= 0 Then
			If EventTo < 0.65 Then
				t# = Blend(0.6, 0.65)
				GameCursorX = UiW / 2 + (GameSlotX(slot) - UiW / 2) * t : GameCursorY = UiH / 2 + (GameSlotY(slot) - UiH / 2) * t
			Else
				GameDragItem = ITEM_MAIL
				t# = Blend(0.65, 0.71)
				GameCursorX = GameSlotX(slot) + (GameEquipX(SLOT_BODY) - GameSlotX(slot)) * t
				GameCursorY = GameSlotY(slot) + (GameEquipY(SLOT_BODY) - GameSlotY(slot)) * t
			EndIf
			If Event(0.715) Then GameEquip slot : GameDragItem = 0
		EndIf
	EndIf
	If Event(0.76) Then GameInventoryOpen = False : GameQuestUpdate "A New Day", "Leave the hut", False
	; The door.
	If Between(0.86, 0.95) Then RotateEntity hut_door, 0, Blend(0.86, 0.93) * 100, 0
	If Event(0.97) Then GameQuestUpdate "A New Day", "Done", True

	; The fire and its light.
	JourneyPsEmit hut_fireps, 3, 0, 0.3, 3.4, 0.006, 0.02
	JourneyPsUpdate hut_fireps, hut_camera
	HutAirStep()
	For i = 0 To hut_candles - 1
		f# = 0.85 + Sin(frame * 19 + HutCandlePhase(i)) * 0.08 + Sin(frame * 53 + HutCandlePhase(i) * 3) * 0.07
		LightColor HutCandle(i), 120 * f, 90 * f, 50 * f
	Next
	f# = 0.8 + Sin(frame * 23) * 0.1 + Sin(frame * 7) * 0.1
	LightColor hut_firelight, 255 * f, 140 * f, 60 * f

	GameMapBegin EntityX(hut_camera), EntityZ(hut_camera), EntityYaw(hut_camera), 12
	For i = 0 To 4
		If HutTaken(i) = False Then GameMapDot EntityX(HutItem(i)), EntityZ(HutItem(i)), $FFD040
	Next
	GameMapDot -4.2, -3.1, $C08040
	GameMapDot 0, -4, $80FF80
	JourneyAudioUpdate hut_camera
	GameHud hut_camera, frame
End Function

Function HutResult$()
	Return " props=" + hut_props + " clutter=" + hut_clutter + " candles=" + hut_candles + " bodies=" + hut_bodies + " chips=" + hut_chips + " respawns=" + hut_respawns + " fallen=" + HutFallen() + " boards=" + hut_boards + " fades=" + hut_fades + " swaps=" + hut_swaps + " near=" + hut_near + " aims=" + hut_aims + " picks=" + hut_picks + " taken=" + hut_hits + GameResult$()
End Function

; How many of the books and bottles are on the floor (the physics is the same every run).
; Dust and wood chips that trickle from the ceiling boards as the old hut creaks (physics debris, as games of the PhysX days showed
; off): small sphere bodies, a steady stream so that many are awake every frame. Their cost is the physics on the CPU, so they grow
; with the scale.
Function HutChips()
	chip = CreateSphere(3, JourneyScene) : ScaleEntity chip, 0.025, 0.025, 0.025 : EntityColor chip, 120, 95, 70 : HideEntity chip
	hut_chips = Int(900 * JourneyScale * HUT_CPU) + 20
	If hut_chips > HUT_CHIPMAX + 1 Then hut_chips = HUT_CHIPMAX + 1
	For i = 0 To hut_chips - 1
		b = CreatePhysicsBody(2, 3, 0.025, 0, 0)
		PhysicsMass b, 0.01
		v = CopyEntity(chip, b) : ShowEntity v
		EntityColor v, BenchRnd(90, 150), BenchRnd(70, 110), BenchRnd(50, 80)
		HutChip(i) = b
		HutChipDrop b
	Next
	hut_bodies = hut_bodies + hut_chips : hut_nextchip = 0 : hut_respawns = 0
End Function

Function HutChipDrop(b)
	PositionEntity b, BenchRnd(-4.6, 4.6), BenchRnd(2.4, 3.1), BenchRnd(-3.6, 3.6)
	PhysicsLinearVelocity b, BenchRnd(-0.3, 0.3), BenchRnd(-0.5, 0), BenchRnd(-0.3, 0.3), True
End Function

; Every frame the oldest ninetieth of the chips falls again.
Function HutDust()
	For k = 1 To hut_chips / 90 + 1
		HutChipDrop HutChip(hut_nextchip)
		hut_nextchip = (hut_nextchip + 1) Mod hut_chips
		hut_respawns = hut_respawns + 1
	Next
End Function

Function HutFallen()
	n = 0
	For i = 0 To hut_books - 1
		If EntityY(HutBook(i), True) < 0.45 Then n = n + 1
	Next
	Return n
End Function

Function HutFree()
	Delete Each HutPlank
End Function
