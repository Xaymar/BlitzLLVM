; RPG segment 4, the sewer: a maze of vaulted tunnels with a channel of water down the middle of each, meeting in square chambers
; with a pool, from which side tunnels lead to dead ends. Light falls in through gratings in the ceiling: a second camera films the
; sky above them (clouds moving behind the bars) into a texture every frame, which is put on the gratings and on the shafts of light
; under them. The water of the route is one 2D wave simulation on the CPU (its legs one after the other), written into its mesh every
; frame; walkers wade through it and make waves, drips fall into it and splash. The walls are grey bricks, mossier towards the water,
; carved up close like the dungeon's (DgPanelAt). The player walks along the ledges to the dungeon door at the end.

Const SE_LEGS = 6                       ; straight tunnels of the route, joined by chambers
Const SE_LENGTH# = 228.0                ; the route's tunnels, end to end: the length of the water simulation
Const SE_NX = 64                       ; water cells across the channel (6 units)
Const SE_SKYSIZE = 256                      ; size of the sky texture
Const SE_HALF# = 5.5                    ; half the width of a tunnel and of a chamber
Const SE_WALLTOP# = 3.5, SE_TOP# = 6.0  ; where the walls end and the vault begins, and the top of the vault
Const SE_BRANCHLEN# = 20.0              ; side tunnels
Const SE_STONETILE# = 1.6               ; units of one tile of the stone texture (4 x 8 bricks of 0.4 x 0.2)
Global se_camera, se_skycam, se_sky, se_rt, se_water, se_wsurf, se_watertex, se_door
Global se_mist.JourneyPs, se_nz, se_dz#, se_splash.JourneyPs, se_drip, se_step, se_echo
Global se_walkers, se_waves, se_drips, se_passes, se_cells, se_branches, se_camz#
Dim SeH#(SE_NX, 0), SeOld#(SE_NX, 0), SeDrip(7), SeRowDX#(0), SeRowDZ#(0), SeRowLeg(0)
Const SE_MAXSTRIPS = 64
; Scale and detail are multiplied by these, tuned on Areldir (7 Dec 2026, third run: CPU 8.2 ms, GPU 1.9 ms) toward 8 ms each.
; SE_GPU sizes the rubble and the mist over the water (both GPU work: triangles and overdraw).
Const SE_CPU# = 2.6, SE_GPU# = 4.0
; Quads per unit of the ledges' tops and rings per unit of the vault: detail times this (GPU only, triangles).
Const SE_FLOORQ# = 2.0
Dim SeStripSurf(SE_MAXSTRIPS - 1), SeStripRow0(SE_MAXSTRIPS - 1), SeStripRow1(SE_MAXSTRIPS - 1)
Global se_strips, se_rubble, se_ground
; The legs of the route: length, direction (one of the four), start of their centre line, start in the simulation, their pivot.
Dim SeLegL#(SE_LEGS - 1), SeLegDX(SE_LEGS - 1), SeLegDZ(SE_LEGS - 1), SeLegX#(SE_LEGS - 1), SeLegZ#(SE_LEGS - 1), SeLegS#(SE_LEGS - 1)
Dim SeLegPiv(SE_LEGS - 1)
; The brick panels: 4 variants, carved and plain, of the wall (3 high) and of the channel's side (2 high).
Dim SePanelMesh(3, 1, 1)
Global se_wx#, se_wz#, se_wdx, se_wdz

Type SewerWalker
	Field ent, z#, speed#, x#, stepped, z0#, z1#, wx#, wz#
End Type

; The route: lengths and directions of its legs. Every leg starts SE_HALF past the middle of the chamber before it.
Function SewerLegs()
	Restore SewerRoute
	x# = 0 : z# = 0 : sim# = 0
	For k = 0 To SE_LEGS - 1
		Read l#, dx, dz
		SeLegL(k) = l : SeLegDX(k) = dx : SeLegDZ(k) = dz
		If k > 0 Then
			; The chamber: SE_HALF on along the last leg, then SE_HALF along this one.
			x = x + SeLegDX(k - 1) * SE_HALF + dx * SE_HALF : z = z + SeLegDZ(k - 1) * SE_HALF + dz * SE_HALF
		EndIf
		SeLegX(k) = x : SeLegZ(k) = z : SeLegS(k) = sim
		x = x + dx * l : z = z + dz * l : sim = sim + l
	Next
End Function

.SewerRoute
Data 44.0, 0, 1,  36.0, 1, 0,  40.0, 0, 1,  28.0, -1, 0,  44.0, 0, 1,  36.0, 1, 0

; The leg at z of the simulation.
Function SewerLegAt(z#)
	For k = SE_LEGS - 1 To 1 Step -1
		If z >= SeLegS(k) Then Return k
	Next
	Return 0
End Function

; From the simulation (x across the channel, to the right of the way; z along the route) into the world: se_wx, se_wz, and the
; direction of the leg in se_wdx, se_wdz.
Function SewerWorld(x#, z#)
	k = SewerLegAt(z)
	dx = SeLegDX(k) : dz = SeLegDZ(k) : t# = z - SeLegS(k)
	se_wx = SeLegX(k) + dx * t + dz * x
	se_wz = SeLegZ(k) + dz * t - dx * x
	se_wdx = dx : se_wdz = dz
End Function

; Back from the world into the simulation's z: the nearest leg's centre line.
Function SewerSimZ#(x#, z#)
	best# = 1000000 : bz# = 0
	For k = 0 To SE_LEGS - 1
		t# = (x - SeLegX(k)) * SeLegDX(k) + (z - SeLegZ(k)) * SeLegDZ(k)
		If t < 0 Then t = 0
		If t > SeLegL(k) Then t = SeLegL(k)
		ex# = SeLegX(k) + SeLegDX(k) * t - x : ez# = SeLegZ(k) + SeLegDZ(k) * t - z
		d# = ex * ex + ez * ez
		If d < best Then best = d : bz = SeLegS(k) + t
	Next
	Return bz
End Function

; A pivot at x, z turned so that its +z runs along dx, dz (its +x is then to the right).
Function SewerPivot(x#, z#, dx, dz)
	p = CreatePivot(JourneyScene)
	PositionEntity p, x, 0, z
	RotateEntity p, 0, -ATan2(dx, dz), 0
	Return p
End Function

; A grey brick panel, 4 wide and h high from its foot, the bricks towards +z: mossier towards the bottom (moss0 at the foot, moss1
; at the top). As the dungeon's, the colour is in the vertices and the stone grain in the AO texture.
Function SewerPanelTemplate(carved, h#, moss0#, moss1#)
	m = CreateMesh(JourneyScene)
	surf = CreateSurface(m)
	half# = DG_CELL / 2
	rows = Int(h / DG_BRICKH + 0.5)
	For row = 0 To rows - 1
		y0# = row * DG_BRICKH + DG_MORTAR / 2 : y1# = (row + 1) * DG_BRICKH - DG_MORTAR / 2
		off# = (row Mod 2) * DG_BRICKW / 2
		moss# = moss0 + (moss1 - moss0) * row / rows
		For k = 0 To Int(DG_CELL / DG_BRICKW) + 1
			xa# = -half - off + k * DG_BRICKW + DG_MORTAR / 2 : xb# = xa + DG_BRICKW - DG_MORTAR
			If xa < -half + DG_MORTAR / 2 Then xa = -half + DG_MORTAR / 2
			If xb > half - DG_MORTAR / 2 Then xb = half - DG_MORTAR / 2
			If xb - xa > 0.05 Then
				If CountVertices(surf) > 60000 Then surf = CreateSurface(m)
				tone = JourneyRndInt(-22, 22)
				r = 100 + tone : g = 100 + tone : b = 98 + tone
				mb# = moss * BenchRnd(0.5, 1.2)
				If mb > 1 Then mb = 1
				r = r + (62 - r) * mb : g = g + (92 - g) * mb : b = b + (44 - b) * mb
				DgBrick surf, xa, y0, xb, y1, 0.03 + BenchRnd(-0.008, 0.008), carved, r, g, b
			EndIf
		Next
	Next
	UpdateNormals m
	JourneyMaterial TEX_ROCK, 128
	EntityTexture m, JourneyMatTex(TEX_ROCK, 2), 0, 0
	EntityFX m, 2
	HideEntity m
	Return m
End Function

; A panel (kind 0 the wall, 1 the channel's side) on the wall of pivot p from local a to b, its front along local nx, nz.
Function SewerPanel(p, kind, ax#, az#, bx#, bz#, nx#, nz#, y#)
	v = JourneyRndInt(0, 3)
	TFormPoint ax, 0, az, p, 0 : wax# = TFormedX() : waz# = TFormedZ()
	TFormPoint bx, 0, bz, p, 0 : wbx# = TFormedX() : wbz# = TFormedZ()
	TFormVector nx, 0, nz, p, 0
	DgPanelAt SePanelMesh(v, 0, kind), SePanelMesh(v, 1, kind), wax, waz, wbx, wbz, TFormedX(), TFormedZ(), y
End Function

; A quad from (x0, z0) to (x1, z1) and y0 to y1 under pivot p, facing along local nx, nz, with the stone texture in world units.
Function SewerWallQuad(surf, x0#, z0#, x1#, z1#, y0#, y1#, nx#, nz#)
	l# = Sqr((x1 - x0) * (x1 - x0) + (z1 - z0) * (z1 - z0))
	v = AddVertex(surf, x0, y0, z0, 0, -y0 / SE_STONETILE)
	AddVertex surf, x1, y0, z1, l / SE_STONETILE, -y0 / SE_STONETILE
	AddVertex surf, x1, y1, z1, l / SE_STONETILE, -y1 / SE_STONETILE
	AddVertex surf, x0, y1, z0, 0, -y1 / SE_STONETILE
	For k = 0 To 3
		VertexNormal surf, v + k, nx, 0, nz
	Next
	DgQuad surf, v, v + 1, v + 2, v + 3, nx, 0, nz
End Function

; The profile of a tunnel at s from 0 to 1: up the right wall, over the vault, down the left wall (se_wx, se_wz as x, y).
Function SewerProfile(s#)
	wall# = (SE_WALLTOP - 0.5)
	arc# = Pi * SE_HALF * 0.85
	total# = 2 * wall + arc
	d# = s * total
	If d < wall Then
		se_wx = SE_HALF : se_wz = 0.5 + d
	ElseIf d > wall + arc Then
		se_wx = -SE_HALF : se_wz = SE_WALLTOP - (d - wall - arc)
	Else
		a# = (d - wall) / arc * 180
		se_wx = Cos(a) * SE_HALF : se_wz = SE_WALLTOP + Sin(a) * (SE_TOP - SE_WALLTOP)
	EndIf
End Function

; The walls and vault of a tunnel of length l under pivot p, q rings per unit and 12 * q segments around. The vault's masonry bulges
; and sags a little (not at the walls, nor around a grating at local z = grate).
Function SewerVault(p, l#, q#, grate#)
	mesh = CreateMesh(p)
	rings = Int(l * q) : If rings < 2 Then rings = 2
	segs = Int(24 * q) : If segs < 16 Then segs = 16
	; The rings in runs that fit into one surface each (JourneySurfaceMax); a run starts on the last ring of the run before it.
	run = JourneySurfaceMax() / (segs + 1) - 1
	If (JourneySurfaceMax() / (2 * segs)) < run Then run = JourneySurfaceMax() / (2 * segs)
	If run > rings Then run = rings
	r0 = 0
	While r0 < rings
		r1 = r0 + run : If r1 > rings Then r1 = rings
		surf = CreateSurface(mesh)
		For r = r0 To r1
			z# = r * l / rings
			near# = (Abs(z - grate) - 1.2) / 1.5
			If near < 0 Then near = 0
			If near > 1 Then near = 1
			dist# = 0
			For s = 0 To segs
				px# = se_wx : py# = se_wz
				SewerProfile Float(s) / segs
				x# = se_wx : y# = se_wz
				If s > 0 Then dist = dist + Sqr((x - px) * (x - px) + (y - py) * (y - py))
				If y > SE_WALLTOP + 0.05 Then
					amount# = (y - SE_WALLTOP) / (SE_TOP - SE_WALLTOP)
					If Abs(x) < 1.6 Then amount = amount * near
					; None at the ends either, where the arch meets a chamber's or an end wall.
					ends# = z : If l - z < ends Then ends = l - z
					If ends < 1.5 Then amount = amount * ends / 1.5
					sag# = amount * (0.04 * JourneyFractal(x * 0.9 + p, z * 1.1, 3) + 0.25 * JourneyFractal(x * 0.2 + 7, z * 0.08 + 3, 2))
					y = y - sag
				EndIf
				AddVertex surf, x, y, z, z / SE_STONETILE, -dist / SE_STONETILE
			Next
		Next
		For r = 0 To r1 - r0 - 1
			For s = 0 To segs - 1
				v = r * (segs + 1) + s
				AddTriangle surf, v, v + segs + 1, v + 1
				AddTriangle surf, v + 1, v + segs + 1, v + segs + 2
			Next
		Next
		r0 = r1
	Wend
	se_ground = se_ground + rings * segs * 2
	UpdateNormals mesh
	JourneyMaterialApply mesh, TEX_STONE, 128, 1, 1
	Return mesh
End Function

; The height of a ledge's top at distance x from the middle of the tunnel (3 at the channel, 5.5 at the wall): lumpy stone, and a
; bank of muck piled up against the wall. Returns the bank (0 to 1) in se_bank.
Global se_bank#
Function SewerLedgeY#(x#, z#)
	edge# = (x - 3.0) / 0.15
	If edge > 1 Then edge = 1
	d# = SE_HALF - x
	se_bank = 0
	If d < 1.0 Then se_bank = (1 - d) * (1 - d)
	Return 0.5 + edge * (0.03 * JourneyFractal(x * 1.4 + 5, z * 1.4, 3) + se_bank * 0.22 * (0.5 + JourneyNoise(x * 1.9, z * 1.9)))
End Function

; The top of the ledge on side (-1 or 1) of a tunnel of length l under pivot p, q quads per unit, with a layer of muck (vertex
; colours and alpha) over its bank. seed moves the noise, so that tunnels differ.
Function SewerLedge(p, side, l#, q#, seed#)
	top = CreateMesh(p) : ts = CreateSurface(top)
	muck = CreateMesh(p) : ms = CreateSurface(muck)
	nx = Int(2.5 * q) : If nx < 2 Then nx = 2
	nz = Int(l * q) : If nz < 2 Then nz = 2
	e# = 0.5 / q
	For j = 0 To nz
		z# = j * l / nz
		For i = 0 To nx
			x# = 3.0 + i * 2.5 / nx
			y# = SewerLedgeY(x, z + seed) : bank# = se_bank
			hx# = (SewerLedgeY(x + e, z + seed) - SewerLedgeY(x - e, z + seed)) / (2 * e)
			hz# = (SewerLedgeY(x, z + seed + e) - SewerLedgeY(x, z + seed - e)) / (2 * e)
			ln# = Sqr(hx * hx + 1 + hz * hz)
			k = AddVertex(ts, x * side, y, z, x / 2.5, z / 2.5)
			VertexNormal ts, k, -hx * side / ln, 1 / ln, -hz / ln
			k = AddVertex(ms, x * side, y + 0.01, z, x / 2.5, z / 2.5)
			VertexNormal ms, k, -hx * side / ln, 1 / ln, -hz / ln
			VertexColor ms, k, 30 + bank * 10, 38 + bank * 14, 20, bank * 0.9
		Next
	Next
	For j = 0 To nz - 1
		For i = 0 To nx - 1
			a = j * (nx + 1) + i : b = a + 1 : c = b + nx + 1 : d = a + nx + 1
			; Seen from above, a to b runs along x * side: the left ledge (side -1) is mirrored, so its triangles turn the other way.
			If side > 0 Then
				AddTriangle ts, a, d, c : AddTriangle ts, a, c, b
			Else
				AddTriangle ts, a, c, d : AddTriangle ts, a, b, c
			EndIf
			se_ground = se_ground + 2
			If VertexAlpha(ms, a) + VertexAlpha(ms, b) + VertexAlpha(ms, c) + VertexAlpha(ms, d) > 0 Then
				If side > 0 Then
					AddTriangle ms, a, d, c : AddTriangle ms, a, c, b
				Else
					AddTriangle ms, a, c, d : AddTriangle ms, a, b, c
				EndIf
				se_ground = se_ground + 2
			EndIf
		Next
	Next
	JourneyMaterialApply top, TEX_ROCK, 128, 1, 1
	EntityTexture muck, JourneyMatTex(TEX_ROCK, 2)
	EntityFX muck, 2 + 32
End Function

; A tunnel of length l under pivot p: walls and vault, two ledges, the channel's bed and sides, brick panels on the walls and the
; channel's sides, and (with still) a still water surface (the route's water is the simulation).
Function SewerTunnel(p, l#, q#, grate#, still)
	SewerVault p, l, q, grate
	For side = -1 To 1 Step 2
		ledge = JourneyBox(p, side * 4.25, -1.5, l / 2, 2.5, 1.99, l, 120, 120, 110)
		JourneyMaterialApply ledge, TEX_ROCK, 128, 1, 1
		SewerLedge p, side, l, q, SeLegS(0) + EntityX(p) * 3.1 + EntityZ(p) * 1.7
		For i = 0 To Int(l / DG_CELL) - 1
			z0# = i * DG_CELL : z1# = z0 + DG_CELL
			SewerPanel p, 0, side * SE_HALF, z0, side * SE_HALF, z1, -side, 0, 0.5
			SewerPanel p, 1, side * 3.0, z0, side * 3.0, z1, -side, 0, -1.5
		Next
	Next
	bed = JourneyBox(p, 0, -1.6, l / 2, 6, 0.1, l, 40, 50, 35) : JourneyMaterialApply bed, TEX_ROCK, 128, 1, 1
	If still Then
		w = CreateMesh(p) : ws = CreateSurface(w)
		v = AddVertex(ws, -3, 0, 0, 0, 0) : AddVertex ws, -3, 0, l, 0, l / 4 : AddVertex ws, 3, 0, l, 1.5, l / 4 : AddVertex ws, 3, 0, 0, 1.5, 0
		AddTriangle ws, v, v + 1, v + 2 : AddTriangle ws, v, v + 2, v + 3
		EntityTexture w, se_watertex
		EntityAlpha w, 0.8
		EntityShininess w, 1
	EndIf
End Function

; An end wall across a tunnel under pivot p at local z, facing -z (or +z with back).
Function SewerEnd(p, z#, back)
	m = CreateMesh(p) : s = CreateSurface(m)
	n# = -1 : If back Then n = 1
	SewerWallQuad s, -SE_HALF, z, SE_HALF, z, -1.6, SE_TOP + 0.5, 0, n
	UpdateNormals m
	JourneyMaterialApply m, TEX_STONE, 128, 1, 1
End Function

; A chamber around x, z where the tunnels of the sides in open (1 +z, 2 +x, 4 -z, 8 -x) come in: a pool, ledges in the corners
; and along the closed sides, a bridge over the channel of every side in bridge, walls on the closed sides, and a domed ceiling with
; the arches of the tunnels cut into its sides.
Function SewerChamber(x#, z#, open, bridge, q#)
	p = SewerPivot(x, z, 0, 1)
	pool = CreateMesh(p) : ps = CreateSurface(pool)
	v = AddVertex(ps, -SE_HALF, 0, -SE_HALF, 0, 0) : AddVertex ps, -SE_HALF, 0, SE_HALF, 0, 2.75 : AddVertex ps, SE_HALF, 0, SE_HALF, 2.75, 2.75 : AddVertex ps, SE_HALF, 0, -SE_HALF, 2.75, 0
	AddTriangle ps, v, v + 1, v + 2 : AddTriangle ps, v, v + 2, v + 3
	EntityTexture pool, se_watertex
	EntityAlpha pool, 0.8
	EntityShininess pool, 1
	bed = JourneyBox(p, 0, -1.6, 0, 11, 0.1, 11, 40, 50, 35) : JourneyMaterialApply bed, TEX_ROCK, 128, 1, 1
	For cz = -1 To 1 Step 2
		For cx = -1 To 1 Step 2
			c = JourneyBox(p, cx * 4.25, -1.5, cz * 4.25, 2.5, 1.99, 2.5, 120, 120, 110) : JourneyMaterialApply c, TEX_ROCK, 128, 1, 1
		Next
	Next
	walls = CreateMesh(p) : ws = CreateSurface(walls)
	For side = 0 To 3
		Select side
			Case 0 : dx = 0 : dz = 1
			Case 1 : dx = 1 : dz = 0
			Case 2 : dx = 0 : dz = -1
			Default : dx = -1 : dz = 0
		End Select
		bit = 1 Shl side
		; Along the side: rx, rz (to the right, seen from the middle).
		rx = dz : rz = -dx
		If (open And bit) = 0 Then
			strip = JourneyBox(p, dx * 4.25, -1.5, dz * 4.25, 6 * Abs(rx) + 2.5 * Abs(dx), 1.99, 6 * Abs(rz) + 2.5 * Abs(dz), 120, 120, 110)
			JourneyMaterialApply strip, TEX_ROCK, 128, 1, 1
			SewerWallQuad ws, dx * SE_HALF - rx * SE_HALF, dz * SE_HALF - rz * SE_HALF, dx * SE_HALF + rx * SE_HALF, dz * SE_HALF + rz * SE_HALF, 0.5, SE_TOP + 1.3, -dx, -dz
		Else
			If bridge And bit Then
				b = JourneyBox(p, dx * 4.25, 0.25, dz * 4.25, 6 * Abs(rx) + 2.5 * Abs(dx), 0.25, 6 * Abs(rz) + 2.5 * Abs(dz), 110, 105, 95)
				JourneyMaterialApply b, TEX_ROCK, 128, 1, 1
			EndIf
			; The arch of the tunnel cut out of the side: from every point of its vault up to the top of the side.
			segs = 24
			For s = 0 To segs - 1
				SewerProfile Float(s) / segs
				ax# = se_wx : ay# = se_wz
				SewerProfile Float(s + 1) / segs
				bx# = se_wx : by# = se_wz
				If ay >= SE_WALLTOP - 0.01 And by >= SE_WALLTOP - 0.01 Then
					w0 = AddVertex(ws, dx * SE_HALF + rx * ax, ay, dz * SE_HALF + rz * ax, ax / SE_STONETILE, -ay / SE_STONETILE)
					AddVertex ws, dx * SE_HALF + rx * bx, by, dz * SE_HALF + rz * bx, bx / SE_STONETILE, -by / SE_STONETILE
					AddVertex ws, dx * SE_HALF + rx * bx, SE_TOP + 1.3, dz * SE_HALF + rz * bx, bx / SE_STONETILE, -(SE_TOP + 1.3) / SE_STONETILE
					AddVertex ws, dx * SE_HALF + rx * ax, SE_TOP + 1.3, dz * SE_HALF + rz * ax, ax / SE_STONETILE, -(SE_TOP + 1.3) / SE_STONETILE
					For k = 0 To 3
						VertexNormal ws, w0 + k, -dx, 0, -dz
					Next
					DgQuad ws, w0, w0 + 1, w0 + 2, w0 + 3, -dx, 0, -dz
				EndIf
			Next
		EndIf
	Next
	; The dome: from SE_TOP at the sides up to 1.2 more in the middle.
	n = Int(4 * q) : If n < 8 Then n = 8
	c0 = CountVertices(ws)
	For j = 0 To n
		For i = 0 To n
			u# = Float(i) / n * 2 - 1 : w# = Float(j) / n * 2 - 1
			y# = SE_TOP + 1.2 * (1 - u * u) * (1 - w * w) + 0.1 * JourneyFractal(x + u * 3, z + w * 3, 3)
			k = AddVertex(ws, u * SE_HALF, y, w * SE_HALF, u * SE_HALF / SE_STONETILE, w * SE_HALF / SE_STONETILE)
		Next
	Next
	For j = 0 To n - 1
		For i = 0 To n - 1
			a = c0 + j * (n + 1) + i : b = a + 1 : c = b + n + 1 : d = a + n + 1
			; Facing down.
			AddTriangle ws, a, c, d : AddTriangle ws, a, b, c
			se_ground = se_ground + 2
		Next
	Next
	UpdateNormals walls
	JourneyMaterialApply walls, TEX_STONE, 128, 1, 1
End Function

; A side tunnel from the chamber at x, z towards dx, dz, to a wall with bars across its channel.
Function SewerBranch(x#, z#, dx, dz, q#, metal)
	p = SewerPivot(x + dx * SE_HALF, z + dz * SE_HALF, dx, dz)
	SewerTunnel p, SE_BRANCHLEN, q, -100, True
	SewerEnd p, SE_BRANCHLEN, False
	For i = 0 To 10
		b = JourneyBox(p, -2.75 + i * 0.55, -1.6, SE_BRANCHLEN - 1.5, 0.08, 2.4, 0.08, 60, 60, 65) : EntityTexture b, metal
	Next
	se_branches = se_branches + 1
End Function

Function SewerCreate()
	se_camera = JourneyCamera(10, 14, 10, 120)
	JourneyFog se_camera, 10, 14, 10, 20, 110
	AmbientLight 68, 70, 68
	JourneyListener se_camera
	UiAttach se_camera
	JourneyKeepFx JourneyReverb(0.8, 0.35)
	se_echo = JourneyKeepFx(JourneyEcho(0.4, 0.45, 0.3))
	se_drip = JourneyLoadSound(JOURNEY_DRIP$, False)
	For i = 0 To 7
		SeDrip(i) = CreatePivot(JourneyScene)
	Next
	se_step = JourneyLoadSound(JOURNEY_STEP$, False)
	stone = JourneyTexture(TEX_ROCK, 64)
	metal = JourneyTexture(TEX_METAL, 32)
	se_watertex = JourneyTexture(TEX_WATER, 128)

	; The brick panels (DgPanelAt, with the dungeon's level of detail).
	dg_panels = 0 : dg_fades = 0 : dg_near = 0
	For v = 0 To 3
		For l = 0 To 1
			SePanelMesh(v, l, 0) = SewerPanelTemplate(l = 0, SE_WALLTOP - 0.5, 0.45, 0.0)
			SePanelMesh(v, l, 1) = SewerPanelTemplate(l = 0, 2.0, 0.9, 0.45)
		Next
	Next

	; The maze: the legs of the route with a chamber between every two, side tunnels from the chambers, end walls, the dungeon door.
	SewerLegs()
	se_ground = 0 : se_branches = 0
	q# = JourneyDetail * SE_FLOORQ * SE_GPU
	For k = 0 To SE_LEGS - 1
		SeLegPiv(k) = SewerPivot(SeLegX(k), SeLegZ(k), SeLegDX(k), SeLegDZ(k))
		SewerTunnel SeLegPiv(k), SeLegL(k), q, SeLegL(k) / 2, False
	Next
	SewerEnd SeLegPiv(0), -0.1, True
	SewerEnd SeLegPiv(SE_LEGS - 1), SeLegL(SE_LEGS - 1) + 0.1, False
	For k = 0 To SE_LEGS - 2
		; The middle of the chamber, the sides the route comes in and goes out through, and the side tunnels.
		cx# = SeLegX(k) + SeLegDX(k) * (SeLegL(k) + SE_HALF) : cz# = SeLegZ(k) + SeLegDZ(k) * (SeLegL(k) + SE_HALF)
		open = SewerSide(-SeLegDX(k), -SeLegDZ(k)) Or SewerSide(SeLegDX(k + 1), SeLegDZ(k + 1))
		Restore SewerSideTunnels
		For b = 0 To k
			Read sides
		Next
		For side = 0 To 3
			If sides And (1 Shl side) Then
				Select side
					Case 0 : SewerBranch cx, cz, 0, 1, q, metal
					Case 1 : SewerBranch cx, cz, 1, 0, q, metal
					Case 2 : SewerBranch cx, cz, 0, -1, q, metal
					Default : SewerBranch cx, cz, -1, 0, q, metal
				End Select
			EndIf
		Next
		SewerChamber cx, cz, open Or sides, sides, q
	Next
	; Rubble (scans): stones and branches on the far ledge and on the bed of the channel, under the water.
	rock = JourneyScan("ph_stone.glb", 0.5) : twigs = JourneyScan("ph_branches.glb", 1.1) : moss = JourneyScan("ph_mossrocks2.glb", 1.4)
	se_rubble = Int(160 * JourneyDetail * SE_GPU) + 2
	For i = 1 To se_rubble
		Select JourneyRndInt(0, 2)
			Case 0 : e = CopyEntity(rock, JourneyScene)
			Case 1 : e = CopyEntity(twigs, JourneyScene)
			Default : e = CopyEntity(moss, JourneyScene)
		End Select
		If JourneyRndInt(0, 1) Then
			SewerWorld BenchRnd(-5.2, -3.3), BenchRnd(1, SE_LENGTH - 1) : PositionEntity e, se_wx, 0.5, se_wz
		Else
			SewerWorld BenchRnd(-2.8, 2.8), BenchRnd(1, SE_LENGTH - 1) : PositionEntity e, se_wx, -1.5, se_wz
		EndIf
		TurnEntity e, 0, BenchRnd(0, 360), 0
		size# = BenchRnd(0.7, 1.4)
		ScaleEntity e, size, size, size
		ShowEntity e
	Next
	se_door = CreatePivot(SeLegPiv(SE_LEGS - 1)) : PositionEntity se_door, 2.8, 0.5, SeLegL(SE_LEGS - 1) - 0.05
	door = JourneyBox(se_door, 1.0, 0, 0, 2, 2.6, 0.15, 70, 70, 80) : EntityTexture door, metal

	; The sky above the gratings, far away from the tunnel: a dome with clouds and the bars of a grating, filmed by its own camera.
	se_sky = CreateSphere(16) ; outside the scene pivot, for the sky camera that draws with the scene hidden
	ScaleEntity se_sky, 100, 100, 100
	FlipMesh se_sky
	PositionEntity se_sky, 0, 5000, 0
	clouds = JourneyTexture(TEX_WATER, 128)
	ScaleTexture clouds, 0.5, 0.5
	EntityTexture se_sky, clouds
	EntityColor se_sky, 255, 255, 255
	EntityFX se_sky, 1
	For i = -3 To 3
		bar = JourneyBox(0, i * 1.2, 5008, 0, 0.2, 0.2, 10, 20, 20, 20)
		EntityFX bar, 1
	Next
	se_skycam = CreateCamera()
	PositionEntity se_skycam, 0, 5000, 0
	TurnEntity se_skycam, -90, 0, 0
	CameraRange se_skycam, 0.5, 200
	CameraProjMode se_skycam, 0
	se_rt = CreateTexture(SE_SKYSIZE, SE_SKYSIZE, JourneyTargetFlags())

	; A grating in the middle of every leg with a shaft of light under it, both showing the sky texture, and a light.
	For k = 0 To SE_LEGS - 1
		p = SeLegPiv(k) : z# = SeLegL(k) / 2
		grate = CreateMesh(p)
		gs = CreateSurface(grate)
		v = AddVertex(gs, -1, SE_TOP - 0.05, z - 1, 0, 0) : AddVertex gs, 1, SE_TOP - 0.05, z - 1, 1, 0 : AddVertex gs, 1, SE_TOP - 0.05, z + 1, 1, 1 : AddVertex gs, -1, SE_TOP - 0.05, z + 1, 0, 1
		AddTriangle gs, v, v + 2, v + 1 : AddTriangle gs, v, v + 3, v + 2
		EntityTexture grate, se_rt
		EntityFX grate, 1 + 16
		shaft = CreateCone(16, False, p)
		ScaleEntity shaft, 2.5, 3.3, 2.5
		PositionEntity shaft, 0, 2.7, z
		EntityTexture shaft, se_rt
		EntityFX shaft, 1 + 16
		EntityBlend shaft, 3
		EntityAlpha shaft, 0.25
		light = CreateLight(2, p)
		PositionEntity light, 0, 3, z
		LightColor light, 160, 160, 130
		LightRange light, 14
		stream = CreatePivot(p) : PositionEntity stream, 0, 0, z
		JourneyEmit JourneyLoadSound(JOURNEY_STREAM$, True), stream
	Next
	JourneyLoading "Flooding the sewer...", 0.5

	; The water of the route: SE_NX x se_nz cells, one vertex each, in strips of rows that each fit into a surface (65536 vertices, and
	; as many triangles as JourneySurfaceMax allows: the original draws nothing of a surface that has more);
	; neighbouring strips share their edge row. The vertices are in the world (each row in its leg); rows of two legs are not joined.
	se_nz = Int(2400 * JourneyScale * SE_CPU)
	If se_nz < 64 Then se_nz = 64
	rows = 65000 / (SE_NX + 1) - 1
	If (JourneySurfaceMax() / (2 * SE_NX)) < rows Then rows = JourneySurfaceMax() / (2 * SE_NX)
	If se_nz > rows * SE_MAXSTRIPS Then se_nz = rows * SE_MAXSTRIPS
	se_dz = SE_LENGTH / se_nz
	Dim SeH#(SE_NX, se_nz), SeOld#(SE_NX, se_nz), SeRowDX#(se_nz), SeRowDZ#(se_nz), SeRowLeg(se_nz)
	For j = 0 To se_nz
		SeRowLeg(j) = SewerLegAt(j * se_dz)
		SeRowDX(j) = SeLegDX(SeRowLeg(j)) : SeRowDZ(j) = SeLegDZ(SeRowLeg(j))
	Next
	se_water = CreateMesh(JourneyScene)
	se_strips = 0
	row0 = 0
	While row0 < se_nz
		row1 = row0 + rows
		If row1 > se_nz Then row1 = se_nz
		surf = CreateSurface(se_water)
		SeStripSurf(se_strips) = surf : SeStripRow0(se_strips) = row0 : SeStripRow1(se_strips) = row1
		For j = row0 To row1
			For i = 0 To SE_NX
				SewerWorld -3 + i * 6.0 / SE_NX, j * se_dz
				AddVertex surf, se_wx, 0, se_wz, i / 16.0, j * se_dz / 4.0
			Next
		Next
		For j = 0 To row1 - row0 - 1
			If SeRowLeg(row0 + j) = SeRowLeg(row0 + j + 1) Then
				For i = 0 To SE_NX - 1
					v = j * (SE_NX + 1) + i
					; The rows' vertices run to the right of the way: seen from above the same turn as the old straight channel.
					AddTriangle surf, v, v + SE_NX + 1, v + 1
					AddTriangle surf, v + 1, v + SE_NX + 1, v + SE_NX + 2
				Next
			EndIf
		Next
		se_strips = se_strips + 1
		row0 = row1
	Wend
	se_cells = (SE_NX + 1) * (se_nz + 1)
	EntityTexture se_water, se_watertex
	EntityAlpha se_water, 0.8
	EntityShininess se_water, 1
	MeshCullBox se_water, -1000, -2, -1000, 2000, 4, 2000

	; Walkers in the water, going both ways, each in its own leg.
	walker = JourneyWalker()
	se_walkers = Int(160 * JourneyScale * SE_CPU) + 4
	For i = 1 To se_walkers
		w.SewerWalker = New SewerWalker
		w\ent = CopyEntity(walker, JourneyScene)
		ShowEntity w\ent
		JourneyTint w\ent, JourneyRndInt(70, 140), JourneyRndInt(70, 120), JourneyRndInt(60, 100)
		k = JourneyRndInt(0, SE_LEGS - 1)
		w\z0 = SeLegS(k) + 3 : w\z1 = SeLegS(k) + SeLegL(k) - 3
		w\z = BenchRnd(w\z0, w\z1)
		w\x = BenchRnd(-2, 2)
		w\speed = BenchRnd(0.03, 0.06) * (JourneyRndInt(0, 1) * 2 - 1)
		; Out of step with the others: each starts its walk after a while of its own, at most one cycle (4 units). SetAnimTime after Animate
		; would stop the walk in the original.
		Animate w\ent, 1, JourneyWalkSpeed(Abs(w\speed)), 0, BenchRnd(0, 4 / Abs(w\speed))
		SewerWorld w\x, w\z
		JourneyFace w\ent, se_wdx * Sgn(w\speed), se_wdz * Sgn(w\speed), 0
	Next
	; Mist over the water near the player: large, faint sprites, so their cost is overdraw. Already there when the segment starts; they
	; live 150 frames, so that the mist keeps up with the player (made from -10 to +30 along the route around them).
	se_camz = 0
	se_mist = JourneyPsCreate(Int(900 * JourneyDetail * SE_GPU) + 20, JourneyTexture(TEX_PARTICLE, 64), 1, 150, 2.2, 0.002, 0, 150, 156, 150)
	se_mist\alpha = 0.05 : se_mist\fadein = True
	For f = 1 To 150
		SewerMist()
	Next
	se_splash = JourneyPsCreate(Int(16000 * JourneyScale * SE_CPU) + 200, JourneyTexture(TEX_PARTICLE, 16), 1, 30, 0.04, 0.002, 0.006, 190, 210, 200)

	; The way: along the right ledge (4.2 to the right of the middle), around the inside of right turns and the outside of left ones
	; (over the bridges), at an even pace; looking along the leg, turning at the corners.
	PathClear()
	PathLinear = True
	total# = 0
	For k = 0 To SE_LEGS - 1
		total = total + SeLegL(k) + 8.4
	Next
	walked# = 0
	For k = 0 To SE_LEGS - 1
		dx = SeLegDX(k) : dz = SeLegDZ(k)
		yaw# = -ATan2(dx, dz)
		If k = 0 Then
			PathKey 0, SeLegX(k) + dz * 4.2 + dx * 2, 2.1, SeLegZ(k) - dx * 4.2 + dz * 2, yaw, 5
		EndIf
		If k < SE_LEGS - 1 Then
			; Into the chamber, turning: right turns cut the inner corner, left turns go around the outer one.
			ndx = SeLegDX(k + 1) : ndz = SeLegDZ(k + 1)
			right = (ndx = dz And ndz = -dx)
			cx# = SeLegX(k) + dx * (SeLegL(k) + SE_HALF) : cz# = SeLegZ(k) + dz * (SeLegL(k) + SE_HALF)
			along# = 4.2 : If right Then along = -4.2
			walked = walked + SeLegL(k) - 4
			PathKey 0.85 * walked / total, cx + dz * 4.2 - dx * (SE_HALF + 4), 2.1, cz - dx * 4.2 - dz * (SE_HALF + 4), yaw, 5
			walked = walked + 8.4
			PathKey 0.85 * walked / total, cx + dz * 4.2 + dx * along, 2.1, cz - dx * 4.2 + dz * along, -ATan2(dx + ndx, dz + ndz), 0
			walked = walked + 4
		Else
			fl# = SeLegL(k)
			PathKey 0.85, SeLegX(k) + dz * 4.2 + dx * (fl - 8), 2.1, SeLegZ(k) - dx * 4.2 + dz * (fl - 8), yaw, 5
			TFormPoint 3.8, 2.1, fl - 4, SeLegPiv(k), 0 : fx# = TFormedX() : fz# = TFormedZ()
			TFormPoint 3.8, 1.6, fl, SeLegPiv(k), 0
			PathLook 1.00, fx, 2.1, fz, TFormedX(), TFormedY(), TFormedZ()
		EndIf
	Next
	se_waves = 0 : se_drips = 0 : se_passes = 0
	GameQuestAdd "Under the Town", "Find the way into the dungeon"
End Function

; The sides of a chamber (bit 1 +z, 2 +x, 4 -z, 8 -x) with side tunnels, chamber by chamber (not into the route, nor into each other).
.SewerSideTunnels
Data 9, 6, 3, 8, 9

; The bit of the side of a chamber towards dx, dz.
Function SewerSide(dx, dz)
	If dz > 0 Then Return 1
	If dx > 0 Then Return 2
	If dz < 0 Then Return 4
	Return 8
End Function

; Mist over the water around the player, from a little behind to far ahead on the route.
Function SewerMist()
	For k = 1 To se_mist\cap / 150 + 1
		z# = se_camz + BenchRnd(-10, 30)
		x# = BenchRnd(-3, 3) : y# = BenchRnd(-0.2, 1.2)
		; None beyond the ends of the route (as many draws of the random numbers either way).
		If z >= 0 And z <= SE_LENGTH Then
			SewerWorld x, z
			JourneyPsEmit se_mist, 1, se_wx, y, se_wz, 0.002, 0.0005
		EndIf
	Next
	JourneyPsUpdate se_mist, se_camera
End Function

; Pushes the water down at x, z of the simulation (a step, a drip).
Function SewerPush(x#, z#, amount#)
	i = Int((x + 3) / 6 * SE_NX + 0.5) : j = Int(z / se_dz + 0.5)
	If i < 1 Or j < 1 Then Return
	If i >= SE_NX Or j >= se_nz Then Return
	SeH(i, j) = SeH(i, j) - amount
	se_waves = se_waves + 1
End Function

Function SewerUpdate(frame, u#)
	EventStep u
	PathApply se_camera, u
	If PathSpeed > 0.01 Then JourneyStep se_step, se_camera, True
	se_camz = SewerSimZ(EntityX(se_camera), EntityZ(se_camera))
	DgPanelLods EntityX(se_camera), EntityZ(se_camera)

	; Walkers wade, each step a push into the water and a little splash.
	For w.SewerWalker = Each SewerWalker
		w\z = w\z + w\speed
		SewerWorld w\x, w\z
		If w\z < w\z0 Or w\z > w\z1 Then
			w\speed = -w\speed
			JourneyFace w\ent, se_wdx * Sgn(w\speed), se_wdz * Sgn(w\speed), 0
		EndIf
		w\wx = se_wx : w\wz = se_wz
		PositionEntity w\ent, se_wx, -1.2, se_wz
		phase = Int(AnimTime(w\ent) * 2 / JourneyWalkFrames)
		If phase <> w\stepped Then
			w\stepped = phase
			side# = (phase * 2 - 1) * 0.15
			SewerPush w\x + side, w\z, 0.25
			SewerWorld w\x + side, w\z
			JourneyPsEmit se_splash, 4, se_wx, 0, se_wz, 0.02, 0.04
		EndIf
	Next
	UpdateWorld

	; Drips from the vault.
	If (frame Mod 5) = 0 Then
		x# = BenchRnd(-2.8, 2.8) : z# = BenchRnd(2, SE_LENGTH - 2)
		SewerPush x, z, 0.4
		SewerWorld x, z
		JourneyPsEmit se_splash, 6, se_wx, 0, se_wz, 0.015, 0.05
		dz# = z - se_camz
		If Abs(dz) < 30 Then
			; The drips sound from a ring of eight pivots, so that a pivot is not moved while its sound still plays.
			p = SeDrip((se_drips / 4) Mod 8)
			PositionEntity p, se_wx, 0, se_wz
			JourneyEmit se_drip, p
		EndIf
		se_drips = se_drips + 1
	EndIf

	; The waves: every cell from its four neighbours and its last height, then damped; written into the mesh with a normal from the
	; slope.
	For j = 1 To se_nz - 1
		For i = 1 To SE_NX - 1
			h# = (SeH(i - 1, j) + SeH(i + 1, j) + SeH(i, j - 1) + SeH(i, j + 1)) * 0.5 - SeOld(i, j)
			SeOld(i, j) = h * 0.985
		Next
	Next
	For j = 0 To se_nz
		For i = 0 To SE_NX
			t# = SeH(i, j) : SeH(i, j) = SeOld(i, j) : SeOld(i, j) = t
		Next
	Next
	For k = 0 To se_strips - 1
		surf = SeStripSurf(k) : row0 = SeStripRow0(k)
		j0 = row0 : j1 = SeStripRow1(k)
		If j0 < 1 Then j0 = 1
		If j1 > se_nz - 1 Then j1 = se_nz - 1
		For j = j0 To j1
			row = (j - row0) * (SE_NX + 1)
			For i = 1 To SE_NX - 1
				v = row + i
				VertexCoords surf, v, VertexX(surf, v), SeH(i, j), VertexZ(surf, v)
				; The slope across (to the right) and along the leg, turned into the world.
				nx# = SeH(i - 1, j) - SeH(i + 1, j) : nz# = SeH(i, j - 1) - SeH(i, j + 1)
				VertexNormal surf, v, SeRowDZ(j) * nx + SeRowDX(j) * nz, 0.5, SeRowDZ(j) * nz - SeRowDX(j) * nx
			Next
		Next
	Next
	PositionTexture se_watertex, 0, -frame * 0.003

	; The clouds over the gratings move.
	TurnEntity se_sky, 0, 0.05, 0.02
	JourneyPsUpdate se_splash, se_camera
	SewerMist()

	If Event(0.9) Then GameQuestUpdate "Under the Town", "Open the iron door", False
	If Between(0.92, 1.01) Then RotateEntity se_door, 0, -Blend(0.92, 0.98) * 90, 0
	If Event(0.95) Then GameUse ITEM_KEY : GameXp 60
	GameMapBegin EntityX(se_camera), EntityZ(se_camera), EntityYaw(se_camera), 40
	For w.SewerWalker = Each SewerWalker
		GameMapDot w\wx, w\wz, $A0A0A0
	Next
	JourneyAudioUpdate se_camera
	GameHud se_camera, frame
End Function

; With post-processing on, the sky camera draws into se_rt together with the post cameras. Call after JourneyPostCreate.
Function SewerPostSide()
	If jp_on = False Then Return
	SetCameraBuffer se_skycam, TextureBuffer(se_rt)
	EntityOrder se_skycam, 4
	JourneyPostSide = se_skycam
End Function

; The sky into its texture (the scene hidden), then the tunnel. With post-processing the sky camera draws with the post cameras
; (into se_rt, used by the next frame); without, on its own first.
Function SewerRender()
	If jp_on = False Then
		CameraProjMode se_camera, 0
		HideEntity JourneyScene
		CameraProjMode se_skycam, 1
		JourneyRenderToTexture se_skycam, se_rt, SE_SKYSIZE
		CameraProjMode se_skycam, 0
		ShowEntity JourneyScene
		CameraProjMode se_camera, 1
	EndIf
	se_passes = se_passes + 1
	JourneyPostRender()
End Function

Function SewerResult$()
	Return " cells=" + se_cells + " walkers=" + se_walkers + " branches=" + se_branches + " panels=" + dg_panels + " fades=" + dg_fades + " rubble=" + se_rubble + " ground=" + se_ground + " waves=" + se_waves + " drips=" + se_drips + " splashes=" + se_splash\alive + " passes=" + se_passes + " sounds=" + JourneySoundsPlayed + GameResult$()
End Function

Function SewerFree()
	Delete Each SewerWalker
	Delete Each DungeonPanel
End Function
