; The star system of the space journey (the system layer, 1 unit = 100 km): a sun, six planets and their moons on Kepler orbits
; (elliptic, inclined; Kepler's equation solved by Newton's method for every body every frame), rings around the gas giant, and an
; asteroid belt of thousands of rocks on orbits of their own, drawn as one mesh of quads. The planets have four levels of detail
; (spheres of 8 to 64 sides), chosen every frame by how big they are on the screen; Arden, the planet of the journey, has a fifth,
; clouds and an atmosphere.
;
; The positions follow the time of the journey, not the frames: wherever a segment starts, the planets are where the script expects.

Const SY_CPU# = 3.0                  ; rocks of the belt: CPU per frame (times the scale)
Const SY_GPU# = 2.0                  ; the size of the planets' textures, the finest level (times the detail)
Const SY_MAXBODIES = 20
Const SY_ARDEN = 2, SY_TAUROS = 3, SY_IONE = 4
Const SY_BELTIN# = 11000.0, SY_BELTOUT# = 13000.0

Dim SyA#(SY_MAXBODIES), SyE#(SY_MAXBODIES), SyI#(SY_MAXBODIES), SyNode#(SY_MAXBODIES), SyArg#(SY_MAXBODIES), SyM0#(SY_MAXBODIES), SyN#(SY_MAXBODIES)
Dim SyParent(SY_MAXBODIES), SyR#(SY_MAXBODIES), SyPiv(SY_MAXBODIES), SyLod(SY_MAXBODIES, 4), SyShown(SY_MAXBODIES), SyName$(SY_MAXBODIES)
Dim SyX#(SY_MAXBODIES), SyY#(SY_MAXBODIES), SyZ#(SY_MAXBODIES)
Dim SyBA#(0), SyBE#(0), SyBI#(0), SyBNode#(0), SyBM0#(0), SyBN#(0), SyBS#(0), SyBSurf(0)
Global sy_bodies, sy_belt, sy_beltmesh, sy_sun, sy_clouds, sy_atmo, sy_rings, sy_swaps, sy_solved, sy_time#
Global SyKX#, SyKY#, SyKZ#           ; the result of SyKepler

; Solves Kepler's equation for mean anomaly m (degrees) and eccentricity e and gives the place on the orbit in SyKX, SyKY, SyKZ.
Function SyKepler(a#, e#, incl#, node#, arg#, m#)
	ea# = m + e * 57.2958 * Sin(m)
	For k = 1 To 4
		ea = ea - (ea - e * 57.2958 * Sin(ea) - m) / (1 - e * Cos(ea))
	Next
	; In the plane of the orbit, turned by the argument of the periapsis, tilted by the inclination about the line of the node.
	px# = a * (Cos(ea) - e) : pz# = a * Sqr(1 - e * e) * Sin(ea)
	ca# = Cos(arg) : sa# = Sin(arg)
	x# = px * ca - pz * sa : z# = px * sa + pz * ca
	ci# = Cos(incl) : si# = Sin(incl)
	y# = z * si : z = z * ci
	cn# = Cos(node) : sn# = Sin(node)
	SyKX = x * cn - z * sn : SyKY = y : SyKZ = x * sn + z * cn
	sy_solved = sy_solved + 1
End Function

; The texture of a planet (an equirectangular map, w x h): kind 0 rock, 1 cloudy, 2 earth-like, 3 gas giant, 4 ice giant, 5 moon.
Function SyPlanetTexture(kind, w, h, seed)
	tex = CreateTexture(w, h, 1 + 8)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	ox# = seed * 17.3 : oz# = seed * 7.1
	For y = 0 To h - 1
		lat# = 90 - y * 180.0 / h
		For x = 0 To w - 1
			lon# = x * 360.0 / w
			; Noise on the sphere, so that it wraps around.
			nx# = Cos(lat) * Cos(lon) * 3 + ox : nz# = Cos(lat) * Sin(lon) * 3 + oz
			n# = JourneyFractal(nx + Sin(lat) * 2, nz - Sin(lat) * 2, 5)
			Select kind
				Case 0
					c = JourneyRGB(120 + n * 90, 60 + n * 50, 40 + n * 30)
				Case 1
					s# = Sin(lat * 3 + n * 200)
					c = JourneyRGB(210 + s * 30, 180 + s * 30, 110 + n * 40)
				Case 2
					If n > 0.52 Then
						hgt# = (n - 0.52) * 4
						c = JourneyRGB(70 + hgt * 160, 110 + hgt * 60, 50 + hgt * 40)
					Else
						c = JourneyRGB(20 + n * 30, 50 + n * 70, 110 + n * 120)
					EndIf
					If Abs(lat) > 70 + n * 12 Then c = JourneyRGB(235, 240, 245)
				Case 3
					s# = Sin(lat * 6 + n * 120) * 0.5 + 0.5
					c = JourneyRGB(190 + s * 50, 140 + s * 50, 90 + s * 40)
				Case 4
					s# = Sin(lat * 4 + n * 60) * 0.5 + 0.5
					c = JourneyRGB(120 + s * 40, 190 + s * 30, 210 + s * 30)
				Default
					m# = JourneyNoise(nx * 6, nz * 6)
					g = 110 + n * 100
					If m > 0.75 Then g = g * 0.7
					c = JourneyRGB(g, g, g)
			End Select
			WritePixelFast x, y, c, buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

; A body on its orbit around parent (-1 the sun): semi-major axis a, eccentricity e, inclination, node, argument, mean anomaly at
; time 0, and its period in units of the time of the journey (1000 per segment).
Function SyBody(name$, parent, a#, e#, incl#, node#, arg#, m0#, period#, radius#, tex)
	i = sy_bodies
	sy_bodies = sy_bodies + 1
	SyName(i) = name$ : SyParent(i) = parent
	SyA(i) = a : SyE(i) = e : SyI(i) = incl : SyNode(i) = node : SyArg(i) = arg : SyM0(i) = m0 : SyN(i) = 360.0 / period
	SyR(i) = radius
	SyPiv(i) = CreatePivot(sp_sys)
	For lod = 0 To 3
		Select lod
			Case 0 : segs = Int(64 * Sqr(JourneyDetail * SY_GPU))
			Case 1 : segs = 32
			Case 2 : segs = 16
			Default : segs = 8
		End Select
		If segs < 33 Then segs = 33
		If lod > 0 Then segs = 64 / (1 Shl lod)
		If segs < 8 Then segs = 8
		m = CreateSphere(segs, SyPiv(i))
		ScaleEntity m, radius, radius, radius
		EntityTexture m, tex
		HideEntity m
		SyLod(i, lod) = m
	Next
	SyShown(i) = -1
	Return i
End Function

; The distance from ent to body i, in units of the world. The original Blitz3D needs a Dim before any use of the array in the source,
; so the layers (space_world.bi, before this file) ask through this.
Function SyDistance#(ent, i)
	Return EntityDistance(ent, SyPiv(i))
End Function

Function SystemCreate()
	sy_bodies = 0 : sy_swaps = 0 : sy_solved = 0
	size = 256 * Sqr(JourneyDetail * SY_GPU)
	If size < 64 Then size = 64
	; The sun, with two glows around it.
	sy_sun = CreateSphere(32, sp_sys)
	ScaleEntity sy_sun, 200, 200, 200
	EntityColor sy_sun, 255, 240, 200
	EntityFX sy_sun, 1
	glow = JourneyTexture(TEX_PARTICLE, 64)
	For k = 0 To 1
		; A sprite turned to the camera takes the camera's turn and scale in place of its parents' (in the original Blitz3D too): its
		; size is in the world's units, so it is scaled with the layer (SP_SYSS) here.
		g = CreateSprite(sp_sys)
		ScaleSprite g, (700 + k * 900) * SP_SYSS, (700 + k * 900) * SP_SYSS
		EntityTexture g, glow
		EntityBlend g, 3
		If k = 0 Then EntityColor g, 255, 220, 160 Else EntityColor g, 160, 100, 60
		EntityFX g, 1
		; Drawn first and without the depth buffer, so that the sun and the planets go over it: the glow is centred in the sun, and at
		; this distance the depth buffer cannot tell the sphere's front from the sprite (they flickered in the original Blitz3D).
		EntityOrder g, 2 - k
	Next
	SyBody "Ember", -1, 2500, 0.12, 4, 30, 10, 40, 30000, 20, SyPlanetTexture(0, size, size / 2, 1)
	SyBody "Vela", -1, 5200, 0.03, 2, 80, 40, 200, 60000, 40, SyPlanetTexture(1, size, size / 2, 2)
	tauros = SyPlanetTexture(3, size * 2, size, 4)
	moon = SyPlanetTexture(5, size, size / 2, 6)
	; Arden: tilted a little against its orbit, so that the sun stands low over the north pole (dusk) while the ship comes down there.
	; Its levels of detail are the orbit layer's sphere, coarser (the same colours), and it does not turn: the pole frame stays put.
	SyBody "Arden", -1, 9000, 0.05, 8, 0, 270, 0, 400000, 64, moon
	For lod = 0 To 3
		FreeEntity SyLod(SY_ARDEN, lod)
		SyLod(SY_ARDEN, lod) = ArdenMesh(SyPiv(SY_ARDEN), 24 Shr lod, 1, 64, False)
		HideEntity SyLod(SY_ARDEN, lod)
	Next
	SyBody "Tauros", -1, 15500, 0.04, 6, 120, 0, 140, 900000, 280, tauros
	SyBody "Ione", -1, 24000, 0.08, 9, 200, 0, 300, 2000000, 120, SyPlanetTexture(4, size, size / 2, 5)
	SyBody "Mira", SY_ARDEN, 420, 0.02, 8, 0, 0, 60, 9000, 16, moon
	SyBody "Tessa", SY_ARDEN, 700, 0.04, 20, 40, 0, 200, 16000, 9, moon
	For k = 0 To 5
		SyBody "Tauros " + (k + 1), SY_TAUROS, 600 + k * 260, 0.01 * k, 2 + k, k * 50, 0, k * 70, 2000 + k * 1700, 12 + (k Mod 3) * 10, moon
	Next
	For k = 0 To 2
		SyBody "Ione " + (k + 1), SY_IONE, 380 + k * 200, 0.03, 4 + k * 5, k * 90, 0, k * 120, 3000 + k * 2500, 10 + k * 4, moon
	Next
	; Clouds and air of Arden, rings of Tauros.
	sy_clouds = ArdenMesh(SyPiv(SY_ARDEN), 16, 1, 64.09, True)
	sy_atmo = CreateSphere(48, SyPiv(SY_ARDEN))
	ScaleEntity sy_atmo, 67, 67, 67
	EntityColor sy_atmo, 90, 140, 255
	EntityAlpha sy_atmo, 0.25
	EntityBlend sy_atmo, 3
	EntityFX sy_atmo, 1
	; Hidden like the levels of detail of the bodies: SystemUpdate shows them when Arden shows.
	HideEntity sy_clouds : HideEntity sy_atmo
	sy_rings = CreateMesh(SyPiv(SY_TAUROS))
	rs = CreateSurface(sy_rings)
	For k = 0 To 96
		a# = k * 360.0 / 96
		AddVertex rs, Cos(a) * 380, 0, Sin(a) * 380, 0, 0
		AddVertex rs, Cos(a) * 720, 0, Sin(a) * 720, 1, 0
		If k > 0 Then
			v = k * 2
			AddTriangle rs, v - 2, v - 1, v + 1 : AddTriangle rs, v - 2, v + 1, v
		EndIf
	Next
	rt = CreateTexture(256, 4, 1 + 2)
	buffer = TextureBuffer(rt)
	LockBuffer buffer
	For x = 0 To 255
		n# = JourneyNoise(x * 0.11, 3)
		a = JourneyClamp((0.2 + n * 0.8) * 230 * (1 - Abs(x - 128) / 140.0))
		For y = 0 To 3
			WritePixelFast x, y, (a Shl 24) Or (JourneyRGB(200 + n * 40, 170 + n * 40, 130 + n * 30) And $FFFFFF), buffer
		Next
	Next
	UnlockBuffer buffer
	EntityTexture sy_rings, rt
	EntityFX sy_rings, 16
	TurnEntity sy_rings, 12, 0, 8

	; The asteroid belt.
	sy_belt = Int(8000 * JourneyScale * SY_CPU) + 500
	Dim SyBA#(sy_belt - 1), SyBE#(sy_belt - 1), SyBI#(sy_belt - 1), SyBNode#(sy_belt - 1), SyBM0#(sy_belt - 1), SyBN#(sy_belt - 1), SyBS#(sy_belt - 1)
	Dim SyBSurf(sy_belt / GA_QUADS)
	sy_beltmesh = CreateMesh(sp_sys)
	For i = 0 To sy_belt - 1
		If (i Mod GA_QUADS) = 0 Then SyBSurf(i / GA_QUADS) = CreateSurface(sy_beltmesh)
		surf = SyBSurf(i / GA_QUADS)
		SyBA(i) = BenchRnd(SY_BELTIN, SY_BELTOUT) : SyBE(i) = BenchRnd(0, 0.08) : SyBI(i) = BenchRnd(-3, 3)
		SyBNode(i) = BenchRnd(0, 360) : SyBM0(i) = BenchRnd(0, 360)
		SyBN(i) = 360.0 / (600000 * (SyBA(i) / 12000) ^ 1.5)
		SyBS(i) = BenchRnd(1, 4)
		v = AddVertex(surf, 0, 0, 0, 0, 0) : AddVertex surf, 0, 0, 0, 1, 0 : AddVertex surf, 0, 0, 0, 1, 1 : AddVertex surf, 0, 0, 0, 0, 1
		g = JourneyRndInt(110, 190)
		For k = 0 To 3
			VertexColor surf, v + k, g, g * 0.95, g * 0.9
		Next
		AddTriangle surf, v, v + 1, v + 2 : AddTriangle surf, v, v + 2, v + 3
	Next
	EntityTexture sy_beltmesh, JourneyTexture(TEX_PARTICLE, 16)
	EntityFX sy_beltmesh, 1 + 2 + 16 + 32
	MeshCullBox sy_beltmesh, -100000, -100000, -100000, 200000, 200000, 200000
End Function

; The place of body i at the time of the journey (parents first: the bodies are made in that order).
Function SyPlace(i)
	SyKepler SyA(i), SyE(i), SyI(i), SyNode(i), SyArg(i), SyM0(i) + SyN(i) * sy_time
	If SyParent(i) >= 0 Then
		SyX(i) = SyX(SyParent(i)) + SyKX : SyY(i) = SyY(SyParent(i)) + SyKY : SyZ(i) = SyZ(SyParent(i)) + SyKZ
	Else
		SyX(i) = SyKX : SyY(i) = SyKY : SyZ(i) = SyKZ
	EndIf
End Function

; Where body i is at journey time t (for the script), in SyKX, SyKY, SyKZ.
Function SyWhere(i, t#)
	saved# = sy_time
	sy_time = t * 1000
	SyPlace i
	If SyParent(i) >= 0 Then SyPlace SyParent(i) : SyPlace i
	SyKX = SyX(i) : SyKY = SyY(i) : SyKZ = SyZ(i)
	sy_time = saved
	SyPlace i
	If SyParent(i) >= 0 Then SyPlace SyParent(i) : SyPlace i
End Function

; One frame of the system: every body and every rock of the belt on its orbit, the levels of detail of the planets by their size on
; the screen, the belt's quads turned to the system camera. Nothing when the sky of the planet hides it.
Function SystemUpdate()
	sy_time = SpT * 1000
	For i = 0 To sy_bodies - 1
		SyPlace i
		PositionEntity SyPiv(i), SyX(i), SyY(i), SyZ(i)
	Next
	If sp_sky = False Then Return
	w# = GraphicsWidth() / 2
	For i = 0 To sy_bodies - 1
		dx# = SyX(i) - SpSX : dy# = SyY(i) - SpSY : dz# = SyZ(i) - SpSZ
		px# = SyR(i) / (Sqr(dx * dx + dy * dy + dz * dz) + 0.001) * w
		If px > 300 Then
			lod = 0
		ElseIf px > 80 Then
			lod = 1
		ElseIf px > 15 Then
			lod = 2
		Else
			lod = 3
		EndIf
		; Arden close up is the orbit layer's.
		If i = SY_ARDEN And sp_orbok Then lod = -1
		If lod <> SyShown(i) Then
			If SyShown(i) >= 0 Then HideEntity SyLod(i, SyShown(i))
			If lod >= 0 Then ShowEntity SyLod(i, lod)
			If i = SY_ARDEN Then
				If lod >= 0 Then ShowEntity sy_clouds : ShowEntity sy_atmo Else HideEntity sy_clouds : HideEntity sy_atmo
			EndIf
			SyShown(i) = lod
			sy_swaps = sy_swaps + 1
		EndIf
	Next
	; The belt: the rocks near the ship are bigger on the screen than far ones, as they would be.
	TFormVector 1, 0, 0, sp_scam, sp_sys
	rx# = TFormedX() * SP_SYSS : ry# = TFormedY() * SP_SYSS : rz# = TFormedZ() * SP_SYSS
	TFormVector 0, 1, 0, sp_scam, sp_sys
	ux# = TFormedX() * SP_SYSS : uy# = TFormedY() * SP_SYSS : uz# = TFormedZ() * SP_SYSS
	For i = 0 To sy_belt - 1
		SyKepler SyBA(i), SyBE(i), SyBI(i), SyBNode(i), 0, SyBM0(i) + SyBN(i) * sy_time
		x# = SyKX : y# = SyKY : z# = SyKZ
		s# = SyBS(i)
		surf = SyBSurf(i / GA_QUADS)
		q = (i Mod GA_QUADS) * 4
		VertexCoords surf, q, x - (rx - ux) * s, y - (ry - uy) * s, z - (rz - uz) * s
		VertexCoords surf, q + 1, x + (rx + ux) * s, y + (ry + uy) * s, z + (rz + uz) * s
		VertexCoords surf, q + 2, x + (rx - ux) * s, y + (ry - uy) * s, z + (rz - uz) * s
		VertexCoords surf, q + 3, x - (rx + ux) * s, y - (ry + uy) * s, z - (rz + uz) * s
	Next
End Function

Function SystemResult$()
	Return " bodies=" + sy_bodies + " belt=" + sy_belt + " solved=" + sy_solved + " planet_swaps=" + sy_swaps
End Function
