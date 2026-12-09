; The geometry of the tornado benchmark (tornado.bb): helpers that write boxes, quads and cylinders into the surfaces of a mesh, and the
; templates that the town is copied from (CopyEntity, so every wall panel, roof panel, fence and car of a kind shares one mesh and is
; drawn instanced). Every template is built once at the start and hidden; a copy of a hidden entity is visible.
;
; Templates are made in their own space, centred on the origin, at the size of their physics body, so that the copy is simply the
; child of the body. Colours are vertex colours (brush FX 2): the trim of a wall is white while its siding is painted, in one mesh.
; BENCH_DETAIL (JourneyDetail) sets how many boards, shingles, pickets and balusters are modelled; it costs the GPU only.

; ---------------------------------------------------------------------------------------------------------------------------------
; Writing geometry.

Const GB_WOOD = 0, GB_ROOF = 1, GB_BRICK = 2, GB_GLASS = 3, GB_PLAIN = 4, GB_LIGHT = 5, GB_METAL = 6, GB_COUNT = 7
Dim GBrush(GB_COUNT - 1), GSurf(GB_COUNT - 1)
Global GMesh, GS, GCR = 255, GCG = 255, GCB = 255, GCA# = 1.0, GUV# = 1.0

; Starts a mesh: the surfaces are made as they are first used (GUse), one per brush.
Function GBegin(parent)
	GMesh = CreateMesh(parent)
	For i = 0 To GB_COUNT - 1
		GSurf(i) = 0
	Next
	GCR = 255 : GCG = 255 : GCB = 255 : GCA = 1 : GUV = 1
	Return GMesh
End Function

; Ends a template: hidden, so that only its copies are drawn.
Function GEnd()
	HideEntity GMesh
	Return GMesh
End Function

Function GUse(kind)
	If GSurf(kind) = 0 Then GSurf(kind) = CreateSurface(GMesh, GBrush(kind))
	GS = GSurf(kind)
End Function

Function GCol(r, g, b)
	GCR = r : GCG = g : GCB = b
End Function

; The colour, a little lighter or darker by the random numbers (boards and shingles are never all of one tone).
Function GColVary(r, g, b, vary)
	k = Int(BenchRnd(-vary, vary))
	GCR = JourneyClamp(r + k) : GCG = JourneyClamp(g + k) : GCB = JourneyClamp(b + k)
End Function

; A vertex with its normal; the texture coordinates are a projection on the plane that the normal faces most, GUV units per repeat.
Function GVert(x#, y#, z#, nx#, ny#, nz#)
	ax# = Abs(nx) : ay# = Abs(ny) : az# = Abs(nz)
	If ay >= ax And ay >= az Then
		u# = x : v# = z
	ElseIf ax >= az Then
		u# = z : v# = -y
	Else
		u# = x : v# = -y
	EndIf
	i = AddVertex(GS, x, y, z, u / GUV, v / GUV)
	VertexNormal GS, i, nx, ny, nz
	VertexColor GS, i, GCR, GCG, GCB, GCA
	Return i
End Function

; A quad of four corners, clockwise as seen from the side it faces (the front of a Blitz triangle).
Function GQuad(ax#, ay#, az#, bx#, by#, bz#, cx#, cy#, cz#, dx#, dy#, dz#)
	ux# = bx - ax : uy# = by - ay : uz# = bz - az
	vx# = cx - ax : vy# = cy - ay : vz# = cz - az
	nx# = uy * vz - uz * vy : ny# = uz * vx - ux * vz : nz# = ux * vy - uy * vx
	l# = Sqr(nx * nx + ny * ny + nz * nz)
	If l < 0.0000001 Then Return
	nx = nx / l : ny = ny / l : nz = nz / l
	v0 = GVert(ax, ay, az, nx, ny, nz)
	GVert bx, by, bz, nx, ny, nz
	GVert cx, cy, cz, nx, ny, nz
	GVert dx, dy, dz, nx, ny, nz
	AddTriangle GS, v0, v0 + 1, v0 + 2
	AddTriangle GS, v0, v0 + 2, v0 + 3
End Function

; A triangle, clockwise as seen from the side it faces.
Function GTri(ax#, ay#, az#, bx#, by#, bz#, cx#, cy#, cz#)
	ux# = bx - ax : uy# = by - ay : uz# = bz - az
	vx# = cx - ax : vy# = cy - ay : vz# = cz - az
	nx# = uy * vz - uz * vy : ny# = uz * vx - ux * vz : nz# = ux * vy - uy * vx
	l# = Sqr(nx * nx + ny * ny + nz * nz)
	If l < 0.0000001 Then Return
	nx = nx / l : ny = ny / l : nz = nz / l
	v0 = GVert(ax, ay, az, nx, ny, nz)
	GVert bx, by, bz, nx, ny, nz
	GVert cx, cy, cz, nx, ny, nz
	AddTriangle GS, v0, v0 + 1, v0 + 2
End Function

; An axis-aligned box from x0, y0, z0 to x1, y1, z1 (x0 < x1 and so on).
Function GBox(x0#, y0#, z0#, x1#, y1#, z1#)
	GQuad x0, y0, z0, x0, y1, z0, x1, y1, z0, x1, y0, z0
	GQuad x1, y0, z1, x1, y1, z1, x0, y1, z1, x0, y0, z1
	GQuad x0, y0, z1, x0, y1, z1, x0, y1, z0, x0, y0, z0
	GQuad x1, y0, z0, x1, y1, z0, x1, y1, z1, x1, y0, z1
	GQuad x0, y1, z0, x0, y1, z1, x1, y1, z1, x1, y1, z0
	GQuad x0, y0, z1, x0, y0, z0, x1, y0, z0, x1, y0, z1
End Function

; A box by its centre and half sizes.
Function GBoxC(cx#, cy#, cz#, hx#, hy#, hz#)
	GBox cx - hx, cy - hy, cz - hz, cx + hx, cy + hy, cz + hz
End Function

; An upright cylinder around x, z from y0 to y1, with smooth sides and flat caps (caps: 1 top, 2 bottom, 3 both).
Function GCyl(x#, y0#, y1#, z#, r#, sides, caps)
	base = CountVertices(GS)
	For k = 0 To sides
		a# = k * 360.0 / sides
		c# = Cos(a) : s# = Sin(a)
		i = AddVertex(GS, x + c * r, y0, z + s * r, Float(k) / sides, 1)
		VertexNormal GS, i, c, 0, s
		VertexColor GS, i, GCR, GCG, GCB, GCA
		i = AddVertex(GS, x + c * r, y1, z + s * r, Float(k) / sides, 0)
		VertexNormal GS, i, c, 0, s
		VertexColor GS, i, GCR, GCG, GCB, GCA
	Next
	For k = 0 To sides - 1
		v = base + k * 2
		AddTriangle GS, v, v + 1, v + 3
		AddTriangle GS, v, v + 3, v + 2
	Next
	For cap = 1 To 2
		If caps And cap Then
			If cap = 1 Then y# = y1 : ny# = 1 Else y# = y0 : ny# = -1
			mid = AddVertex(GS, x, y, z, 0.5, 0.5)
			VertexNormal GS, mid, 0, ny, 0
			VertexColor GS, mid, GCR, GCG, GCB, GCA
			For k = 0 To sides
				a# = k * 360.0 / sides
				i = AddVertex(GS, x + Cos(a) * r, y, z + Sin(a) * r, 0.5 + Cos(a) * 0.5, 0.5 + Sin(a) * 0.5)
				VertexNormal GS, i, 0, ny, 0
				VertexColor GS, i, GCR, GCG, GCB, GCA
			Next
			For k = 0 To sides - 1
				If cap = 1 Then AddTriangle GS, mid, mid + 2 + k, mid + 1 + k Else AddTriangle GS, mid, mid + 1 + k, mid + 2 + k
			Next
		EndIf
	Next
End Function

; A clapboard row on a face that looks along +z: boards from x0 to x1, from y0 to y1, standing out from zin (at the top) to zout (at
; the bottom, where the lip shows), as lap siding does.
Function GClap(x0#, x1#, y0#, y1#, zin#, zout#)
	If x1 - x0 < 0.01 Then Return
	GQuad x1, y0, zout, x1, y1, zin, x0, y1, zin, x0, y0, zout
	GQuad x0, y0, zout, x0, y0, zin, x1, y0, zin, x1, y0, zout
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Textures (greys and grains: the colour comes from the vertices).

Function TnGrainTexture(size)
	tex = CreateTexture(size, size, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	k# = 8.0 / size
	For y = 0 To size - 1
		For x = 0 To size - 1
			n# = JourneyFractal(x * k * 0.25, y * k * 6, 3)
			c = 200 + n * 55
			WritePixelFast x, y, JourneyRGB(c, c, c), buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

Function TnGritTexture(size)
	tex = CreateTexture(size, size, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	k# = 8.0 / size
	For y = 0 To size - 1
		For x = 0 To size - 1
			n# = JourneyFractal(x * k * 4, y * k * 4, 2)
			c = 165 + n * 70 + BenchRnd(-25, 25)
			WritePixelFast x, y, JourneyRGB(c, c, c), buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

; The funnel: streaks that run up and around it, in the alpha.
Function TnFunnelTexture(size)
	tex = CreateTexture(size, size, 1 + 2 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	k# = 8.0 / size
	For y = 0 To size - 1
		For x = 0 To size - 1
			n# = JourneyFractal(x * k * 2 + y * k * 0.5, y * k * 0.15, 4)
			a = JourneyClamp(60 + n * 230)
			c = 150 + n * 80
			WritePixelFast x, y, (a Shl 24) Or (c Shl 16) Or (c Shl 8) Or c, buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

; The storm clouds: soft dark billows.
Function TnCloudTexture(size)
	tex = CreateTexture(size, size, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	k# = 8.0 / size
	For y = 0 To size - 1
		For x = 0 To size - 1
			n# = JourneyFractal(x * k, y * k, 4)
			c = 140 + n * 115
			WritePixelFast x, y, JourneyRGB(c, c, c), buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

Function TnMakeBrushes()
	grain = TnGrainTexture(128)
	grit = TnGritTexture(128)
	GBrush(GB_WOOD) = CreateBrush() : BrushTexture GBrush(GB_WOOD), grain : BrushFX GBrush(GB_WOOD), 2
	GBrush(GB_ROOF) = CreateBrush() : BrushTexture GBrush(GB_ROOF), grit : BrushFX GBrush(GB_ROOF), 2
	brick = JourneyTexture(TEX_BRICK, 128)
	GBrush(GB_BRICK) = CreateBrush() : BrushTexture GBrush(GB_BRICK), brick : BrushFX GBrush(GB_BRICK), 2
	GBrush(GB_GLASS) = CreateBrush() : BrushFX GBrush(GB_GLASS), 2 + 16 : BrushAlpha GBrush(GB_GLASS), 0.55 : BrushShininess GBrush(GB_GLASS), 0.8
	GBrush(GB_PLAIN) = CreateBrush() : BrushFX GBrush(GB_PLAIN), 2
	GBrush(GB_LIGHT) = CreateBrush() : BrushFX GBrush(GB_LIGHT), 1 + 2
	GBrush(GB_METAL) = CreateBrush() : BrushFX GBrush(GB_METAL), 2 : BrushShininess GBrush(GB_METAL), 0.6
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Templates of the houses. A wall panel is PANEL_W wide, STORY_H high and WALL_T thick; its outside looks along +z.

Const PANEL_W# = 1.25, STORY_H# = 2.8, WALL_T# = 0.15
Const TPL_PLAIN = 0, TPL_WINDOW = 1, TPL_DOOR = 2, TPL_KINDS = 3
Const SIDING_COLOURS = 7, ROOF_COLOURS = 4
Dim SidingR(SIDING_COLOURS - 1), SidingG(SIDING_COLOURS - 1), SidingB(SIDING_COLOURS - 1)
Dim DoorR(SIDING_COLOURS - 1), DoorG(SIDING_COLOURS - 1), DoorB(SIDING_COLOURS - 1)
Dim RoofR(ROOF_COLOURS - 1), RoofG(ROOF_COLOURS - 1), RoofB(ROOF_COLOURS - 1)
Dim TplWall(TPL_KINDS - 1, SIDING_COLOURS - 1)
Dim TplRoof(ROOF_COLOURS - 1), TplRidge(ROOF_COLOURS - 1)
Global TplFascia, TplCorner, TplFloor, TplChimney, TplChimneyCap, TplDeck, TplPost, TplRail

Function TnPalette()
	Restore TnSidingData
	For i = 0 To SIDING_COLOURS - 1
		Read SidingR(i), SidingG(i), SidingB(i), DoorR(i), DoorG(i), DoorB(i)
	Next
	For i = 0 To ROOF_COLOURS - 1
		Read RoofR(i), RoofG(i), RoofB(i)
	Next
End Function

.TnSidingData
; Siding, then the door: white, pale yellow, sky blue, sage, grey, butter, barn red (the barn and sheds).
Data 236, 234, 226, 150, 30, 30
Data 238, 222, 160, 40, 70, 50
Data 160, 192, 214, 245, 245, 240
Data 170, 186, 150, 120, 50, 40
Data 150, 152, 156, 30, 40, 70
Data 226, 200, 140, 70, 50, 40
Data 150, 40, 32, 236, 234, 226
; Roofs: charcoal, brown, slate, weathered green.
Data 62, 62, 66
Data 96, 74, 58
Data 84, 92, 104
Data 74, 92, 78

; The opening of a wall panel kind: OpX0, OpX1, OpY0, OpY1 (panel space), none for a plain panel.
Global OpX0#, OpX1#, OpY0#, OpY1#
Function TnOpening(kind)
	Select kind
		Case TPL_WINDOW : OpX0 = -0.38 : OpX1 = 0.38 : OpY0 = -0.3 : OpY1 = 0.85
		Case TPL_DOOR : OpX0 = -0.45 : OpX1 = 0.45 : OpY0 = -STORY_H / 2 : OpY1 = 0.75
		Default : OpX0 = 0 : OpX1 = 0 : OpY0 = 100 : OpY1 = 100
	End Select
End Function

Function TnWallTemplate(kind, colour)
	GBegin 0
	TnOpening kind
	hw# = PANEL_W / 2 : hh# = STORY_H / 2 : ht# = WALL_T / 2
	sr = SidingR(colour) : sg = SidingG(colour) : sb = SidingB(colour)
	; The siding: lapped boards, split around the opening.
	GUse GB_WOOD
	GUV = 1.25
	rows = Int(14 * JourneyDetail)
	If rows < 5 Then rows = 5
	bh# = STORY_H / rows
	For j = 0 To rows - 1
		y0# = -hh + j * bh : y1# = y0 + bh
		GColVary sr, sg, sb, 6
		If y1 > OpY0 And y0 < OpY1 Then
			GClap -hw, OpX0, y0, y1, ht - 0.025, ht
			GClap OpX1, hw, y0, y1, ht - 0.025, ht
		Else
			GClap -hw, hw, y0, y1, ht - 0.025, ht
		EndIf
	Next
	; The inside (drywall), with the hole of the opening.
	GCol 226, 221, 206
	If kind = TPL_PLAIN Then
		GQuad hw, -hh, -ht, hw, hh, -ht, -hw, hh, -ht, -hw, -hh, -ht
	Else
		GQuad hw, -hh, -ht, hw, hh, -ht, OpX1, hh, -ht, OpX1, -hh, -ht
		GQuad OpX0, -hh, -ht, OpX0, hh, -ht, -hw, hh, -ht, -hw, -hh, -ht
		GQuad OpX1, OpY1, -ht, OpX1, hh, -ht, OpX0, hh, -ht, OpX0, OpY1, -ht
		If OpY0 > -hh Then GQuad OpX1, -hh, -ht, OpX1, OpY0, -ht, OpX0, OpY0, -ht, OpX0, -hh, -ht
	EndIf
	; The edges: studs and plates of the frame.
	GCol 196, 168, 124
	GQuad -hw, hh, -ht, -hw, hh, ht, hw, hh, ht, hw, hh, -ht
	GQuad -hw, -hh, ht, -hw, -hh, -ht, hw, -hh, -ht, hw, -hh, ht
	GQuad -hw, -hh, ht, -hw, hh, ht, -hw, hh, -ht, -hw, -hh, -ht
	GQuad hw, -hh, -ht, hw, hh, -ht, hw, hh, ht, hw, -hh, ht
	If kind <> TPL_PLAIN Then
		; The reveals of the opening.
		GQuad OpX0, OpY0, -ht, OpX0, OpY1, -ht, OpX0, OpY1, ht, OpX0, OpY0, ht
		GQuad OpX1, OpY0, ht, OpX1, OpY1, ht, OpX1, OpY1, -ht, OpX1, OpY0, -ht
		GQuad OpX0, OpY1, -ht, OpX0, OpY1, ht, OpX1, OpY1, ht, OpX1, OpY1, -ht
		If OpY0 > -hh Then GQuad OpX0, OpY0, ht, OpX0, OpY0, -ht, OpX1, OpY0, -ht, OpX1, OpY0, ht
		; The casing: white trim around the opening, and a drip cap over it.
		GCol 244, 242, 236
		GBox OpX0 - 0.08, OpY0, ht - 0.01, OpX0, OpY1, ht + 0.025
		GBox OpX1, OpY0, ht - 0.01, OpX1 + 0.08, OpY1, ht + 0.025
		GBox OpX0 - 0.1, OpY1, ht - 0.01, OpX1 + 0.1, OpY1 + 0.1, ht + 0.03
		GBox OpX0 - 0.12, OpY1 + 0.1, ht - 0.01, OpX1 + 0.12, OpY1 + 0.13, ht + 0.06
	EndIf
	If kind = TPL_WINDOW Then
		; Sill, sashes and muntins, and the shutters.
		GCol 244, 242, 236
		GBox OpX0 - 0.1, OpY0 - 0.05, ht - 0.01, OpX1 + 0.1, OpY0, ht + 0.07
		GBox OpX0, OpY0, -0.01, OpX1, OpY0 + 0.05, 0.03
		GBox OpX0, OpY1 - 0.05, -0.01, OpX1, OpY1, 0.03
		my# = (OpY0 + OpY1) / 2
		GBox OpX0, my - 0.025, -0.01, OpX1, my + 0.025, 0.035
		If JourneyDetail >= 0.5 Then
			GBox -0.015, OpY0, -0.005, 0.015, OpY1, 0.025
			GBox OpX0, (OpY0 + my) / 2 - 0.012, -0.005, OpX1, (OpY0 + my) / 2 + 0.012, 0.025
			GBox OpX0, (OpY1 + my) / 2 - 0.012, -0.005, OpX1, (OpY1 + my) / 2 + 0.012, 0.025
		EndIf
		GCol DoorR(colour) * 0.8, DoorG(colour) * 0.8, DoorB(colour) * 0.8
		For side = -1 To 1 Step 2
			sx0# = OpX0 - 0.08 - 0.15 : sx1# = OpX0 - 0.08
			If side = 1 Then sx0 = OpX1 + 0.08 : sx1 = OpX1 + 0.23
			If sx0 < -hw Then sx0 = -hw
			If sx1 > hw Then sx1 = hw
			GBox sx0, OpY0, ht, sx1, OpY1, ht + 0.03
			slats = Int(10 * JourneyDetail)
			For s = 1 To slats
				y# = OpY0 + (OpY1 - OpY0) * s / (slats + 1)
				GBox sx0 + 0.02, y - 0.01, ht + 0.03, sx1 - 0.02, y + 0.01, ht + 0.045
			Next
		Next
		GUse GB_GLASS
		GCol 120, 150, 170
		GCA = 0.5
		GQuad OpX1, OpY0, 0.005, OpX1, OpY1, 0.005, OpX0, OpY1, 0.005, OpX0, OpY0, 0.005
		GCA = 1
	ElseIf kind = TPL_DOOR Then
		; The door: a slab with raised panels and a knob.
		GCol DoorR(colour), DoorG(colour), DoorB(colour)
		GBox OpX0, OpY0, -0.03, OpX1, OpY1, 0.02
		dr = JourneyClamp(DoorR(colour) + 18) : dg = JourneyClamp(DoorG(colour) + 18) : db = JourneyClamp(DoorB(colour) + 18)
		GCol dr, dg, db
		For py = 0 To 1
			For px = 0 To 1
				x0# = OpX0 + 0.08 + px * 0.39 : y0# = OpY0 + 0.15 + py * 1.05
				GBox x0, y0, 0.02, x0 + 0.3, y0 + 0.9, 0.04
			Next
		Next
		GCol 200, 170, 60
		GBoxC OpX1 - 0.1, OpY0 + 1.0, 0.05, 0.03, 0.03, 0.03
	EndIf
	Return GEnd()
End Function

; A roof panel: PANEL_W wide (x), ROOF_L long along the slope (z, the eave at -z), shingles facing +y over the deck and two rafters.
Const ROOF_L# = 2.0
Function TnRoofTemplate(colour)
	GBegin 0
	hw# = PANEL_W / 2 : hl# = ROOF_L / 2
	rr = RoofR(colour) : rg = RoofG(colour) : rb = RoofB(colour)
	GUse GB_WOOD
	GUV = 1
	GCol 170, 140, 100
	GBox -hw, -0.06, -hl, hw, -0.02, hl
	GCol 186, 156, 112
	GBox -0.45, -0.2, -hl, -0.38, -0.06, hl
	GBox 0.38, -0.2, -hl, 0.45, -0.06, hl
	GUse GB_ROOF
	GUV = 0.6
	rows = Int(10 * JourneyDetail)
	If rows < 3 Then rows = 3
	rl# = ROOF_L / rows
	tabs = 4
	If JourneyDetail < 0.5 Then tabs = 1
	tw# = PANEL_W / tabs
	For j = 0 To rows - 1
		z0# = -hl + j * rl : z1# = z0 + rl * 1.5
		If z1 > hl Then z1 = hl
		For t = 0 To tabs - 1
			GColVary rr, rg, rb, 10
			x0# = -hw + t * tw + 0.004 : x1# = x0 + tw - 0.008
			If (j And 1) = 1 And tabs > 1 Then x0 = x0 - tw / 2 : x1 = x1 - tw / 2
			If x0 < -hw Then x0 = -hw
			If x1 > hw Then x1 = hw
			lift# = BenchRnd(0, 0.006)
			GQuad x0, 0.03 + lift, z0, x0, -0.005, z1, x1, -0.005, z1, x1, 0.03 + lift, z0
			GQuad x1, -0.02, z0, x1, 0.03 + lift, z0, x0, 0.03 + lift, z0, x0, -0.02, z0
		Next
		; The half tab at the end of an offset row.
		If (j And 1) = 1 And tabs > 1 Then
			GColVary rr, rg, rb, 10
			x0 = hw - tw / 2 + 0.004 : x1 = hw
			GQuad x0, 0.03, z0, x0, -0.005, z1, x1, -0.005, z1, x1, 0.03, z0
			GQuad x1, -0.02, z0, x1, 0.03, z0, x0, 0.03, z0, x0, -0.02, z0
		EndIf
	Next
	Return GEnd()
End Function

; A ridge cap: a bent shingle over the ridge, 0.33 long (x), its legs down to z = -0.18 and +0.18.
Function TnRidgeTemplate(colour)
	GBegin 0
	GUse GB_ROOF
	GUV = 0.6
	GCol RoofR(colour) * 0.85, RoofG(colour) * 0.85, RoofB(colour) * 0.85
	hx# = 0.165
	GQuad -hx, 0, -0.18, -hx, 0.06, 0, hx, 0.06, 0, hx, 0, -0.18
	GQuad hx, 0, 0.18, hx, 0.06, 0, -hx, 0.06, 0, -hx, 0, 0.18
	GQuad hx, 0, -0.18, hx, 0.06, 0, hx, 0, 0.18, hx, -0.03, 0
	GQuad -hx, -0.03, 0, -hx, 0, 0.18, -hx, 0.06, 0, -hx, 0, -0.18
	GQuad -hx, -0.03, 0, -hx, 0, -0.18, hx, 0, -0.18, hx, -0.03, 0
	GQuad hx, -0.03, 0, hx, 0, 0.18, -hx, 0, 0.18, -hx, -0.03, 0
	Return GEnd()
End Function

Function TnTrimTemplates()
	; The fascia board along an eave, 2.5 long.
	GBegin 0 : GUse GB_WOOD : GCol 244, 242, 236
	GBox -1.25, -0.1, -0.015, 1.25, 0.1, 0.015
	TplFascia = GEnd()
	; The corner board of a story.
	GBegin 0 : GUse GB_WOOD : GCol 244, 242, 236
	GBox -0.07, -STORY_H / 2, -0.07, 0.07, STORY_H / 2, 0.07
	TplCorner = GEnd()
	; A floor tile: 1 x 0.15 x 1 (scaled to its size), planks on top and joists under it.
	GBegin 0 : GUse GB_WOOD : GUV = 1
	planks = Int(8 * JourneyDetail)
	If planks < 3 Then planks = 3
	For p = 0 To planks - 1
		z0# = -0.5 + Float(p) / planks : z1# = z0 + 1.0 / planks - 0.004
		GColVary 176, 132, 84, 18
		GQuad -0.5, 0.075, z0, -0.5, 0.075, z1, 0.5, 0.075, z1, 0.5, 0.075, z0
	Next
	GCol 150, 120, 80
	GBox -0.5, -0.075, -0.5, 0.5, 0.074, 0.5
	TplFloor = GEnd()
	; A chimney block 0.9 x 1 x 0.9 of brick, and its cap with two flues.
	GBegin 0 : GUse GB_BRICK : GUV = 1 : GCol 200, 120, 100
	GBox -0.45, -0.5, -0.45, 0.45, 0.5, 0.45
	TplChimney = GEnd()
	GBegin 0 : GUse GB_PLAIN : GCol 150, 150, 146
	GBox -0.52, -0.08, -0.52, 0.52, 0.08, 0.52
	GCol 70, 70, 72
	GBox -0.3, 0.08, -0.15, -0.05, 0.4, 0.15
	GBox 0.05, 0.08, -0.15, 0.3, 0.35, 0.15
	TplChimneyCap = GEnd()
	; A porch deck section: PANEL_W x 0.12 x 2, boards along z with gaps, and two joists.
	GBegin 0 : GUse GB_WOOD : GUV = 1
	boards = Int(9 * JourneyDetail)
	If boards < 3 Then boards = 3
	For b = 0 To boards - 1
		x0# = -PANEL_W / 2 + PANEL_W * b / boards : x1# = x0 + PANEL_W / boards - 0.01
		GColVary 150, 112, 76, 14
		GBox x0, 0.02, -1, x1, 0.06, 1
	Next
	GCol 120, 90, 60
	GBox -0.5, -0.06, -1, -0.42, 0.02, 1
	GBox 0.42, -0.06, -1, 0.5, 0.02, 1
	TplDeck = GEnd()
	; A porch post 2.6 high with a base and a capital.
	GBegin 0 : GUse GB_WOOD : GCol 244, 242, 236
	GBox -0.06, -1.3, -0.06, 0.06, 1.3, 0.06
	GBox -0.09, -1.3, -0.09, 0.09, -1.1, 0.09
	GBox -0.09, 1.15, -0.09, 0.09, 1.3, 0.09
	TplPost = GEnd()
	; A railing PANEL_W long, 0.9 high: rails and balusters.
	GBegin 0 : GUse GB_WOOD : GCol 244, 242, 236
	GBox -PANEL_W / 2, 0.37, -0.04, PANEL_W / 2, 0.45, 0.04
	GBox -PANEL_W / 2, -0.4, -0.03, PANEL_W / 2, -0.34, 0.03
	n = Int(9 * JourneyDetail)
	If n < 3 Then n = 3
	For b = 1 To n
		x# = -PANEL_W / 2 + PANEL_W * b / (n + 1)
		GBox x - 0.02, -0.34, -0.02, x + 0.02, 0.37, 0.02
	Next
	TplRail = GEnd()
End Function

; A half gable for a house: the triangle over the end wall, built like a wall panel (outside +z), from x = 0 to x = half (the ridge at
; x = 0, rising to rise) when half > 0, or mirrored. Made per house, since the size of each roof differs.
Function TnGableMesh(half#, rise#, colour)
	GBegin 0
	ht# = WALL_T / 2
	sr = SidingR(colour) : sg = SidingG(colour) : sb = SidingB(colour)
	GUse GB_WOOD
	GUV = 1.25
	rows = Int(10 * JourneyDetail * rise / 2.0)
	If rows < 3 Then rows = 3
	bh# = rise / rows
	w# = Abs(half)
	For j = 0 To rows - 1
		y0# = j * bh : y1# = y0 + bh
		; The row ends where the slope is at its top (the rake trim covers the steps).
		x# = w * (1 - y1 / rise)
		GColVary sr, sg, sb, 6
		If half > 0 Then GClap 0, x, y0, y1, ht - 0.025, ht Else GClap -x, 0, y0, y1, ht - 0.025, ht
	Next
	; The inside and the bottom plate.
	GCol 196, 168, 124
	If half > 0 Then
		GTri w, 0, -ht, 0, 0, -ht, 0, rise, -ht
		GTri 0, rise, ht - 0.03, 0, 0, ht - 0.03, w, 0, ht - 0.03
		GQuad 0, 0, ht, 0, 0, -ht, w, 0, -ht, w, 0, ht
	Else
		GTri 0, rise, -ht, 0, 0, -ht, -w, 0, -ht
		GTri -w, 0, ht - 0.03, 0, 0, ht - 0.03, 0, rise, ht - 0.03
		GQuad -w, 0, ht, -w, 0, -ht, 0, 0, -ht, 0, 0, ht
	EndIf
	; The rake trim along the slope: a white board.
	GCol 244, 242, 236
	s# = 1.0
	If half < 0 Then s = -1
	l# = Sqr(w * w + rise * rise)
	nx# = rise / l * s : ny# = w / l
	tx# = 0.16 * nx : ty# = 0.16 * ny
	ax# = 0 : ay# = rise : bx# = half : by# = 0
	If half > 0 Then
		GQuad ax - tx, ay - ty, ht + 0.03, ax, ay, ht + 0.03, bx, by, ht + 0.03, bx - tx, by - ty, ht + 0.03
		GQuad ax, ay, -ht, bx, by, -ht, bx, by, ht + 0.03, ax, ay, ht + 0.03
	Else
		GQuad bx - tx, by - ty, ht + 0.03, bx, by, ht + 0.03, ax, ay, ht + 0.03, ax - tx, ay - ty, ht + 0.03
		GQuad bx, by, -ht, ax, ay, -ht, ax, ay, ht + 0.03, bx, by, ht + 0.03
	EndIf
	; A louvred vent near the top.
	If JourneyDetail >= 0.5 And w > 1.2 Then
		GBox 0.3 * s - 0.2, rise * 0.45, ht - 0.01, 0.3 * s + 0.2, rise * 0.45 + 0.5, ht + 0.02
	EndIf
	Return GMesh
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Templates of the yards and streets.

Const CAR_COLOURS = 6, FURN_KINDS = 7, TREE_KINDS = 3
Dim TplCar(CAR_COLOURS - 1)
Dim TplFurn(FURN_KINDS - 1), FurnHX#(FURN_KINDS - 1), FurnHY#(FURN_KINDS - 1), FurnHZ#(FURN_KINDS - 1), FurnMass#(FURN_KINDS - 1)
Dim TplTree(TREE_KINDS - 1)
Global TplWheel, TplLamp, TplMailbox, TplCan, TplPicket, TplPrivacy, TplLog, TplBale, TplStone, TplPebble

Function TnCarTemplate(r, g, b)
	GBegin 0
	; The car is 1.8 wide, 4.4 long, its body box from y = -0.6 to 0.6 around its centre (0.85 over the ground).
	GUse GB_METAL
	GCol r, g, b
	GBox -0.88, -0.45, -2.2, 0.88, 0.15, 2.2
	; Hood and trunk sloping down to the bumpers, the cabin narrower at the top.
	GQuad -0.88, 0.15, -2.2, -0.88, 0.22, -1.0, 0.88, 0.22, -1.0, 0.88, 0.15, -2.2
	GQuad -0.88, 0.15, 1.4, -0.88, 0.2, 2.2, 0.88, 0.2, 2.2, 0.88, 0.15, 1.4
	GQuad -0.88, 0.15, 1.4, 0.88, 0.15, 1.4, 0.88, 0.2, 2.2, -0.88, 0.2, 2.2
	GQuad 0.88, 0.15, -2.2, 0.88, 0.15, -1.0, 0.88, 0.22, -1.0, 0.88, 0.15, -2.2
	GCol r * 0.9, g * 0.9, b * 0.9
	GQuad -0.7, 0.62, -0.35, -0.7, 0.62, 0.95, 0.7, 0.62, 0.95, 0.7, 0.62, -0.35
	GUse GB_GLASS
	GCol 40, 50, 60
	GCA = 0.85
	; Windscreen, rear window, side windows.
	GQuad -0.86, 0.15, -1.0, -0.7, 0.62, -0.35, 0.7, 0.62, -0.35, 0.86, 0.15, -1.0
	GQuad 0.86, 0.15, 1.4, 0.7, 0.62, 0.95, -0.7, 0.62, 0.95, -0.86, 0.15, 1.4
	GQuad -0.86, 0.15, 1.4, -0.7, 0.62, 0.95, -0.7, 0.62, -0.35, -0.86, 0.15, -1.0
	GQuad 0.86, 0.15, -1.0, 0.7, 0.62, -0.35, 0.7, 0.62, 0.95, 0.86, 0.15, 1.4
	GCA = 1
	GUse GB_PLAIN
	GCol 40, 40, 42
	GBox -0.9, -0.5, -2.3, 0.9, -0.25, -2.15
	GBox -0.9, -0.5, 2.15, 0.9, -0.25, 2.3
	; The wheel arches, dark.
	For z = -1 To 1 Step 2
		GBox -0.885, -0.5, z * 1.35 - 0.42, 0.885, -0.12, z * 1.35 + 0.42
	Next
	GUse GB_LIGHT
	GCol 255, 250, 220
	GBox -0.8, -0.05, -2.21, -0.5, 0.08, -2.19
	GBox 0.5, -0.05, -2.21, 0.8, 0.08, -2.19
	GCol 220, 30, 20
	GBox -0.8, -0.05, 2.19, -0.55, 0.08, 2.21
	GBox 0.55, -0.05, 2.19, 0.8, 0.08, 2.21
	Return GEnd()
End Function

Function TnYardTemplates()
	sides = Int(16 * JourneyDetail)
	If sides < 6 Then sides = 6
	; A wheel: tyre and hub, its axle along y (the body is turned).
	GBegin 0 : GUse GB_PLAIN
	GCol 30, 30, 32 : GCyl 0, -0.11, 0.11, 0, 0.33, sides, 3
	GUse GB_METAL : GCol 170, 172, 176 : GCyl 0, 0.11, 0.125, 0, 0.2, sides, 1 : GCyl 0, -0.125, -0.11, 0, 0.2, sides, 2
	TplWheel = GEnd()
	; A street lamp: a pole 6 high (the body is its pole, centred at 3), an arm and a glowing head.
	GBegin 0 : GUse GB_METAL
	GCol 60, 64, 62 : GCyl 0, -3, 3, 0, 0.08, sides / 2 + 3, 1
	GBox -0.15, -3, -0.15, 0.15, -2.6, 0.15
	GBox -0.04, 2.8, -0.04, 0.04, 2.88, 1.3
	GBox -0.18, 2.62, 1.05, 0.18, 2.8, 1.5
	GUse GB_LIGHT : GCol 255, 236, 180
	GBox -0.14, 2.6, 1.09, 0.14, 2.62, 1.46
	TplLamp = GEnd()
	; A mailbox on its post (1.1 high, centred).
	GBegin 0 : GUse GB_WOOD
	GCol 120, 96, 70 : GBox -0.05, -0.55, -0.05, 0.05, 0.3, 0.05
	GUse GB_METAL
	GCol 50, 56, 60 : GBox -0.11, 0.3, -0.24, 0.11, 0.45, 0.24
	GQuad -0.11, 0.45, -0.24, -0.06, 0.53, -0.24, 0.06, 0.53, -0.24, 0.11, 0.45, -0.24
	GQuad -0.06, 0.53, -0.24, -0.06, 0.53, 0.24, 0.06, 0.53, 0.24, 0.06, 0.53, -0.24
	GQuad -0.11, 0.45, 0.24, -0.06, 0.53, 0.24, -0.06, 0.53, -0.24, -0.11, 0.45, -0.24
	GQuad 0.11, 0.45, -0.24, 0.06, 0.53, -0.24, 0.06, 0.53, 0.24, 0.11, 0.45, 0.24
	GCol 200, 30, 30 : GBox 0.11, 0.38, 0.05, 0.13, 0.62, 0.1
	TplMailbox = GEnd()
	; A trash can 1 high (radius 0.3) with its lid and handle.
	GBegin 0 : GUse GB_METAL
	GCol 60, 90, 60 : GCyl 0, -0.5, 0.42, 0, 0.29, sides, 2
	GCol 50, 76, 50 : GCyl 0, 0.42, 0.5, 0, 0.31, sides, 1
	GBox -0.08, 0.5, -0.02, 0.08, 0.54, 0.02
	TplCan = GEnd()
	; A picket fence section 2.5 long, 1 high: a post, two rails and pointed pickets.
	GBegin 0 : GUse GB_WOOD : GUV = 1
	GCol 244, 242, 236
	GBox -1.25, -0.5, -0.05, -1.15, 0.55, 0.05
	GBox -1.15, -0.25, 0, 1.25, -0.17, 0.04
	GBox -1.15, 0.2, 0, 1.25, 0.28, 0.04
	n = Int(18 * JourneyDetail)
	If n < 6 Then n = 6
	For p = 0 To n - 1
		x# = -1.1 + 2.33 * (p + 0.5) / n
		GColVary 244, 242, 236, 4
		GBox x - 0.035, -0.45, -0.035, x + 0.035, 0.35, -0.005
		GTri x - 0.035, 0.35, -0.035, x, 0.45, -0.035, x + 0.035, 0.35, -0.035
		GTri x + 0.035, 0.35, -0.005, x, 0.45, -0.005, x - 0.035, 0.35, -0.005
		GQuad x - 0.035, 0.35, -0.005, x, 0.45, -0.005, x, 0.45, -0.035, x - 0.035, 0.35, -0.035
		GQuad x + 0.035, 0.35, -0.035, x, 0.45, -0.035, x, 0.45, -0.005, x + 0.035, 0.35, -0.005
	Next
	TplPicket = GEnd()
	; A privacy fence section 2.5 long, 1.8 high: boards on rails.
	GBegin 0 : GUse GB_WOOD : GUV = 1
	GCol 140, 104, 70
	GBox -1.25, -0.9, -0.06, -1.13, 0.9, 0.06
	GBox -1.13, -0.6, 0.02, 1.25, -0.52, 0.08
	GBox -1.13, 0.5, 0.02, 1.25, 0.58, 0.08
	n = Int(16 * JourneyDetail)
	If n < 6 Then n = 6
	For p = 0 To n - 1
		x0# = -1.12 + 2.37 * p / n : x1# = x0 + 2.37 / n - 0.006
		GColVary 150, 112, 76, 16
		GBox x0, -0.86, -0.02, x1, 0.86, 0.02
	Next
	TplPrivacy = GEnd()
	; A log of firewood, 0.5 long along y (the body is turned), radius 0.1.
	GBegin 0 : GUse GB_WOOD
	GCol 120, 90, 64 : GCyl 0, -0.25, 0.25, 0, 0.1, sides / 2 + 3, 0
	GCol 210, 180, 130 : GCyl 0, -0.25, 0.25, 0, 0.098, sides / 2 + 3, 3
	TplLog = GEnd()
	; A round hay bale, radius 0.75, 1.2 wide along y (the body is turned).
	GBegin 0 : GUse GB_ROOF : GUV = 0.4
	GCol 214, 186, 110 : GCyl 0, -0.6, 0.6, 0, 0.75, sides + 4, 3
	TplBale = GEnd()
	leaves = JourneyTexture(TEX_LEAVES, 256)
	; Stones: the rocks of journey_flora.bi, of radius about 1 (scaled to their size), with fewer faces: there are thousands.
	n = Int(5 * JourneyDetail)
	If n < 2 Then n = 2
	TplStone = TnRock(n, 4242)
	TplPebble = TnRock(2, 777)
	; Trees: oak, birch and pine (the body is the trunk; the crown flies with it).
	; The full trees of journey_flora.bi are meant for a few near trees: the town has a hundred, so the coarse ones unless the detail is
	; high.
	lod = 1
	If JourneyDetail >= 2 Then lod = 0
	TplTree(0) = FloraBuild(FLORA_OAK, lod, 101, leaves)
	TplTree(1) = FloraBuild(FLORA_BIRCH, lod, 202, leaves)
	TplTree(2) = FloraBuild(FLORA_PINE, lod, 303, leaves)
	; Furniture: the box each is in is its body.
	TnFurniture()
End Function

; A rock of journey_flora.bi (FloraRock) with n x n quads per side of its cube.
Function TnRock(n, seed)
	FloraSeed seed
	FloraMesh = CreateMesh(JourneyScene)
	FloraBarkSurf = 0 : FloraLeafSurf = 0
	JourneyMaterial TEX_ROCK, 128
	FloraBarkBrush = CreateBrush()
	For layer = 0 To 2
		BrushTexture FloraBarkBrush, JourneyMatTex(TEX_ROCK, layer), 0, layer
	Next
	BrushFX FloraBarkBrush, 2
	FloraRock n
	FreeBrush FloraBarkBrush
	UpdateNormals FloraMesh
	HideEntity FloraMesh
	Return FloraMesh
End Function

Function TnFurnDefine(i, hx#, hy#, hz#, mass#)
	TplFurn(i) = GEnd()
	FurnHX(i) = hx : FurnHY(i) = hy : FurnHZ(i) = hz : FurnMass(i) = mass
End Function

Function TnFurniture()
	; 0 sofa
	GBegin 0 : GUse GB_PLAIN
	GCol 120, 60, 50 : GBox -1, -0.4, -0.45, 1, -0.05, 0.45
	GCol 110, 54, 46 : GBox -1, -0.05, 0.2, 1, 0.4, 0.45 : GBox -1, -0.05, -0.45, -0.8, 0.15, 0.2 : GBox 0.8, -0.05, -0.45, 1, 0.15, 0.2
	GCol 140, 72, 60 : GBox -0.78, -0.05, -0.4, -0.02, 0.07, 0.18 : GBox 0.02, -0.05, -0.4, 0.78, 0.07, 0.18
	TnFurnDefine 0, 1, 0.4, 0.45, 60
	; 1 table
	GBegin 0 : GUse GB_WOOD
	GCol 150, 100, 60 : GBox -0.8, 0.33, -0.5, 0.8, 0.38, 0.5
	For lx = -1 To 1 Step 2
		For lz = -1 To 1 Step 2
			GBox lx * 0.72 - 0.04, -0.38, lz * 0.42 - 0.04, lx * 0.72 + 0.04, 0.33, lz * 0.42 + 0.04
		Next
	Next
	TnFurnDefine 1, 0.8, 0.38, 0.5, 35
	; 2 bed
	GBegin 0 : GUse GB_WOOD
	GCol 120, 84, 52 : GBox -0.8, -0.3, -1.05, 0.8, -0.05, 1.05 : GBox -0.8, -0.3, 0.95, 0.8, 0.3, 1.05
	GUse GB_PLAIN
	GCol 230, 230, 236 : GBox -0.76, -0.05, -1.0, 0.76, 0.12, 0.95
	GCol 90, 110, 160 : GBox -0.78, 0.0, -1.02, 0.78, 0.15, 0.2
	GCol 245, 245, 245 : GBox -0.6, 0.12, 0.55, 0.6, 0.22, 0.9
	TnFurnDefine 2, 0.8, 0.3, 1.05, 70
	; 3 fridge
	GBegin 0 : GUse GB_METAL
	GCol 230, 232, 234 : GBox -0.4, -0.9, -0.35, 0.4, 0.9, 0.35
	GCol 150, 150, 154 : GBox 0.25, -0.3, -0.38, 0.3, 0.6, -0.35 : GBox -0.4, 0.28, -0.36, 0.4, 0.3, -0.35
	TnFurnDefine 3, 0.4, 0.9, 0.35, 90
	; 4 chair
	GBegin 0 : GUse GB_WOOD
	GCol 140, 96, 58 : GBox -0.22, -0.02, -0.22, 0.22, 0.03, 0.22 : GBox -0.22, 0.03, 0.17, 0.22, 0.5, 0.22
	For lx = -1 To 1 Step 2
		For lz = -1 To 1 Step 2
			GBox lx * 0.19 - 0.025, -0.5, lz * 0.19 - 0.025, lx * 0.19 + 0.025, -0.02, lz * 0.19 + 0.025
		Next
	Next
	TnFurnDefine 4, 0.22, 0.5, 0.22, 6
	; 5 bookshelf with books
	GBegin 0 : GUse GB_WOOD
	GCol 110, 76, 48
	GBox -0.5, -1, -0.17, -0.46, 1, 0.17 : GBox 0.46, -1, -0.17, 0.5, 1, 0.17 : GBox -0.46, -1, 0.13, 0.46, 1, 0.17
	For s = 0 To 4
		GBox -0.46, -1 + s * 0.48, -0.17, 0.46, -0.97 + s * 0.48, 0.13
	Next
	GUse GB_PLAIN
	books = Int(14 * JourneyDetail)
	For s = 0 To 3
		x# = -0.44
		For k = 1 To books
			w# = BenchRnd(0.03, 0.06)
			If x + w > 0.44 Then Exit
			h# = BenchRnd(0.25, 0.4)
			GCol BenchRnd(40, 200), BenchRnd(40, 160), BenchRnd(40, 160)
			GBox x, -0.97 + s * 0.48, -0.14, x + w, -0.97 + s * 0.48 + h, 0.11
			x = x + w + 0.004
		Next
	Next
	TnFurnDefine 5, 0.5, 1, 0.17, 45
	; 6 TV on a stand
	GBegin 0 : GUse GB_WOOD
	GCol 70, 52, 40 : GBox -0.7, -0.4, -0.25, 0.7, 0.05, 0.25
	GUse GB_PLAIN
	GCol 20, 20, 22 : GBox -0.6, 0.05, -0.04, 0.6, 0.75, 0.04 : GBox -0.1, 0.05, -0.12, 0.1, 0.1, 0.12
	TnFurnDefine 6, 0.7, 0.4, 0.25, 40
End Function

; All templates, once per run.
Function TnMakeTemplates()
	TnMakeBrushes()
	TnPalette()
	For c = 0 To SIDING_COLOURS - 1
		For k = 0 To TPL_KINDS - 1
			TplWall(k, c) = TnWallTemplate(k, c)
		Next
	Next
	For c = 0 To ROOF_COLOURS - 1
		TplRoof(c) = TnRoofTemplate(c)
		TplRidge(c) = TnRidgeTemplate(c)
	Next
	TnTrimTemplates()
	Restore TnCarData
	For c = 0 To CAR_COLOURS - 1
		Read r, g, b
		TplCar(c) = TnCarTemplate(r, g, b)
	Next
	TnYardTemplates()
End Function

.TnCarData
Data 180, 30, 30
Data 30, 60, 140
Data 220, 220, 216
Data 30, 30, 32
Data 140, 144, 150
Data 40, 100, 70
