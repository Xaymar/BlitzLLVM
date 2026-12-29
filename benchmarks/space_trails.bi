; Trails (local layer): space dust that streaks past the ship in flight, the vapour trails off the wing tips in the air, and the
; trails of the two engines. All of them are meshes whose vertices are written again every frame (positions, facing the camera, and
; fading colours), so they cost CPU: dust and ribbons times the scale.

Const TR_CPU# = 4.0                  ; dust motes (times the scale)
Const TR_DUSTMAX = 8000
Const TR_LEN = 48                    ; points per ribbon
Const TR_RIBBONS = 4                 ; 0, 1: engines; 2, 3: wing tips
Const TR_BOX# = 90.0                 ; the dust lives in a box this far around the camera

Global tr_dust, tr_dusts, tr_dustn, tr_ribbon, tr_rs, tr_head, tr_lx#, tr_ly#, tr_lz#, tr_reset, tr_verts
Global TrWarp#                       ; extra speed of the dust, forward, while the drives run (set by the script; m per frame)
Global TrVapour#                     ; how thick the vapour off the wing tips is (0 to 1, set by the script)
Dim TrDX#(TR_DUSTMAX - 1), TrDY#(TR_DUSTMAX - 1), TrDZ#(TR_DUSTMAX - 1)
Dim TrX#(TR_RIBBONS - 1, TR_LEN - 1), TrY#(TR_RIBBONS - 1, TR_LEN - 1), TrZ#(TR_RIBBONS - 1, TR_LEN - 1)
Dim TrPX#(TR_RIBBONS - 1), TrPY#(TR_RIBBONS - 1), TrPZ#(TR_RIBBONS - 1)

Function TrailsCreate()
	glow = JourneyTexture(TEX_PARTICLE, 32)
	tr_dustn = Int(900 * JourneyScale * TR_CPU) + 100
	If tr_dustn > TR_DUSTMAX Then tr_dustn = TR_DUSTMAX
	tr_dust = CreateMesh(JourneyFree)
	tr_dusts = CreateSurface(tr_dust)
	For k = 0 To tr_dustn - 1
		TrDX(k) = BenchRnd(-TR_BOX, TR_BOX) : TrDY(k) = BenchRnd(-TR_BOX, TR_BOX) : TrDZ(k) = BenchRnd(-TR_BOX, TR_BOX)
		v = AddVertex(tr_dusts, 0, 0, 0, 0, 0.5) : AddVertex tr_dusts, 0, 0, 0, 1, 0.5
		AddVertex tr_dusts, 0, 0, 0, 1, 0.5 : AddVertex tr_dusts, 0, 0, 0, 0, 0.5
		AddTriangle tr_dusts, v, v + 1, v + 2 : AddTriangle tr_dusts, v, v + 2, v + 3
	Next
	EntityTexture tr_dust, glow
	EntityBlend tr_dust, 3
	EntityFX tr_dust, 1 + 2 + 16 + 32
	HideEntity tr_dust
	; The ribbons: two vertices per point, the newest point first.
	tr_ribbon = CreateMesh(JourneyFree)
	tr_rs = CreateSurface(tr_ribbon)
	For r = 0 To TR_RIBBONS - 1
		For i = 0 To TR_LEN - 1
			v = AddVertex(tr_rs, 0, 0, 0, 0.5, 0) : AddVertex tr_rs, 0, 0, 0, 0.5, 1
			If i > 0 Then AddTriangle tr_rs, v - 2, v, v + 1 : AddTriangle tr_rs, v - 2, v + 1, v - 1
		Next
	Next
	EntityTexture tr_ribbon, glow
	EntityBlend tr_ribbon, 3
	EntityFX tr_ribbon, 1 + 2 + 16 + 32
	tr_reset = True : tr_verts = 0 : TrWarp = 0 : TrVapour = 0
End Function

; Where ribbon r starts on the ship, in TrPX, TrPY, TrPZ (world).
Function TrSource(r)
	Select r
		Case 0 : TFormPoint -1.4, -0.2, -5.4, sp_ship, 0
		Case 1 : TFormPoint 1.4, -0.2, -5.4, sp_ship, 0
		Case 2 : TFormPoint -5.4, -0.2, -1.9, sp_ship, 0
		Default : TFormPoint 5.4, -0.2, -1.9, sp_ship, 0
	End Select
	TrPX(r) = TFormedX() : TrPY(r) = TFormedY() : TrPZ(r) = TFormedZ()
End Function

; The scene moved to another sector (JourneyOrigin): the trails, kept in coordinates of the world, move with it.
Function TrailsShift(dx#, dy#, dz#)
	For r = 0 To TR_RIBBONS - 1
		For i = 0 To TR_LEN - 1
			TrX(r, i) = TrX(r, i) + dx : TrY(r, i) = TrY(r, i) + dy : TrZ(r, i) = TrZ(r, i) + dz
		Next
	Next
	tr_lx = tr_lx + dx : tr_ly = tr_ly + dy : tr_lz = tr_lz + dz
End Function

; Every frame after the ship and the camera moved: dust (space only), the engines' trails (thrust 0 to 1), the vapour.
Function TrailsUpdate(space, thrust#)
	If SpHidden("trails") Then HideEntity tr_dust : HideEntity tr_ribbon : Return
	cx# = EntityX(sp_cam, True) : cy# = EntityY(sp_cam, True) : cz# = EntityZ(sp_cam, True)
	sx# = EntityX(sp_ship, True) : sy# = EntityY(sp_ship, True) : sz# = EntityZ(sp_ship, True)
	vx# = sx - tr_lx : vy# = sy - tr_ly : vz# = sz - tr_lz
	tr_lx = sx : tr_ly = sy : tr_lz = sz
	; A jump of the ship (a new segment, the switch to another frame) starts the trails again.
	If vx * vx + vy * vy + vz * vz > 400 * 400 Then tr_reset = True : vx = 0 : vy = 0 : vz = 0
	TFormVector 0, 0, 1, sp_ship, 0
	fx# = TFormedX() : fy# = TFormedY() : fz# = TFormedZ()
	; What streams past: the ship's own motion and the drive's.
	wx# = vx + fx * TrWarp : wy# = vy + fy * TrWarp : wz# = vz + fz * TrWarp

	If space And sp_hullshown Then
		ShowEntity tr_dust
		; Three frames of motion long, at most 30 m.
		ln# = 3.0
		sl# = Sqr(wx * wx + wy * wy + wz * wz) * ln
		If sl > 30 Then ln = ln * 30 / sl
		b2# = TR_BOX * 2
		For k = 0 To tr_dustn - 1
			; Fixed in space, wrapped into the box around the camera; the drive's motion moves the motes too.
			x# = TrDX(k) - fx * TrWarp - cx : y# = TrDY(k) - fy * TrWarp - cy : z# = TrDZ(k) - fz * TrWarp - cz
			x = x - Floor((x + TR_BOX) / b2) * b2 : y = y - Floor((y + TR_BOX) / b2) * b2 : z = z - Floor((z + TR_BOX) / b2) * b2
			TrDX(k) = x + cx : TrDY(k) = y + cy : TrDZ(k) = z + cz
			; The streak: from the mote back along the motion, its width across it as seen from the camera.
			ex# = x - wx * ln : ey# = y - wy * ln : ez# = z - wz * ln
			dx# = ex - x : dy# = ey - y : dz# = ez - z
			ox# = dy * z - dz * y : oy# = dz * x - dx * z : oz# = dx * y - dy * x
			ol# = Sqr(ox * ox + oy * oy + oz * oz)
			If ol < 0.0001 Then ox = 0 : oy = 0.06 : oz = 0 Else ox = ox / ol * 0.06 : oy = oy / ol * 0.06 : oz = oz / ol * 0.06
			v = k * 4
			VertexCoords tr_dusts, v, x + cx - ox, y + cy - oy, z + cz - oz
			VertexCoords tr_dusts, v + 1, x + cx + ox, y + cy + oy, z + cz + oz
			VertexCoords tr_dusts, v + 2, ex + cx + ox, ey + cy + oy, ez + cz + oz
			VertexCoords tr_dusts, v + 3, ex + cx - ox, ey + cy - oy, ez + cz - oz
			; Brighter close by, gone at the edge of the box.
			a# = 1 - Sqr(x * x + y * y + z * z) / TR_BOX
			If a < 0 Then a = 0
			VertexColor tr_dusts, v, 200, 215, 255, a : VertexColor tr_dusts, v + 1, 200, 215, 255, a
			VertexColor tr_dusts, v + 2, 200, 215, 255, 0 : VertexColor tr_dusts, v + 3, 200, 215, 255, 0
		Next
		tr_verts = tr_verts + tr_dustn * 4
	Else
		HideEntity tr_dust
	EndIf

	If sp_hullshown = False Then HideEntity tr_ribbon : tr_reset = True : Return
	ShowEntity tr_ribbon
	tr_head = (tr_head + TR_LEN - 1) Mod TR_LEN
	For r = 0 To TR_RIBBONS - 1
		TrSource r
		If tr_reset Then
			For i = 0 To TR_LEN - 1
				TrX(r, i) = TrPX(r) : TrY(r, i) = TrPY(r) : TrZ(r, i) = TrPZ(r)
			Next
		EndIf
		; The drive's motion leaves the trail behind as if the ship flew on.
		If TrWarp > 0 Then
			For i = 0 To TR_LEN - 1
				TrX(r, i) = TrX(r, i) - fx * TrWarp : TrY(r, i) = TrY(r, i) - fy * TrWarp : TrZ(r, i) = TrZ(r, i) - fz * TrWarp
			Next
		EndIf
		TrX(r, tr_head) = TrPX(r) : TrY(r, tr_head) = TrPY(r) : TrZ(r, tr_head) = TrPZ(r)
		If r < 2 Then
			; Fading out as the ship slows down (no blob of trail around a ship that hovers).
			strength# = thrust * SpClamp01((SpSpeed + TrWarp) / 4.0) : w# = 0.55 : cr = 120 : cg = 175 : cb = 255
		Else
			strength# = TrVapour : w# = 0.25 : cr = 235 : cg = 240 : cb = 255
		EndIf
		For i = 0 To TR_LEN - 1
			; Along the trail: towards the next older point (the last one: from the one before it).
			p = (tr_head + i) Mod TR_LEN
			x# = TrX(r, p) : y# = TrY(r, p) : z# = TrZ(r, p)
			If i < TR_LEN - 1 Then
				q = (p + 1) Mod TR_LEN
				dx# = x - TrX(r, q) : dy# = y - TrY(r, q) : dz# = z - TrZ(r, q)
			Else
				q = (p + TR_LEN - 1) Mod TR_LEN
				dx# = TrX(r, q) - x : dy# = TrY(r, q) - y : dz# = TrZ(r, q) - z
			EndIf
			tx# = x - cx : ty# = y - cy : tz# = z - cz
			ox# = dy * tz - dz * ty : oy# = dz * tx - dx * tz : oz# = dx * ty - dy * tx
			ol# = Sqr(ox * ox + oy * oy + oz * oz)
			t# = Float(i) / (TR_LEN - 1)
			ww# = w * (1 + t * 3)
			If ol < 0.0001 Then ox = 0 : oy = 0 : oz = 0 Else ox = ox / ol * ww : oy = oy / ol * ww : oz = oz / ol * ww
			v = (r * TR_LEN + i) * 2
			VertexCoords tr_rs, v, x - ox, y - oy, z - oz
			VertexCoords tr_rs, v + 1, x + ox, y + oy, z + oz
			a# = strength * (1 - t) * (1 - t)
			VertexColor tr_rs, v, cr, cg, cb, a : VertexColor tr_rs, v + 1, cr, cg, cb, a
		Next
	Next
	tr_verts = tr_verts + TR_RIBBONS * TR_LEN * 2
	tr_reset = False
End Function

Function TrailsResult$()
	Return " dust=" + tr_dustn + " trail_verts=" + tr_verts
End Function
