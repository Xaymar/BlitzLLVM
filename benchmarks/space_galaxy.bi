; The galaxy of the space journey: a spiral galaxy simulated on the CPU, drawn as one mesh of quads (single-surface particles).
;
; Its stars move in the pull of the galaxy (a flat rotation curve: the same speed at every radius, so the inner ones go round faster and
; the arms wind up) and of a dwarf galaxy that passes through the disc, and swing up and down through the disc. Star clusters (the
; heavy bodies) pull on each other as well, every pair of them every frame (an N-body simulation). Glowing clouds of gas sit along the
; arms. Units of the galaxy layer: it is 6000 across.
;
; Segment 1 (galaxy) is the galaxy map: the camera circles the whole galaxy and dives into the star of the journey, while every star is
; simulated and every quad turned to the camera every frame. After that the galaxy is the sky: the camera sits at that star, and a
; slice of the stars is simulated and turned to it per frame, as games update a sky now and then.

Const GA_CPU# = 3.0                  ; stars, clusters: CPU per frame (times the scale)
Const GA_GPU# = 4.0                  ; clouds of gas: overdraw (times the detail)
Const GA_SLICES = 16                  ; as the sky, 1 of this many stars is updated per frame
Const GA_QUADS = 16000               ; quads per surface
Const GA_V# = 6.0                    ; the speed of the rotation curve (units per frame)
Const GA_CORE# = 350.0
Const GA_SUNR# = 1900.0              ; the star of the journey: its distance from the middle
Const GA_SYSTEMS = 24

Dim GaX#(0), GaY#(0), GaZ#(0), GaVX#(0), GaVY#(0), GaVZ#(0), GaSize#(0), GaSurf(0)
Dim GaBX#(0), GaBY#(0), GaBZ#(0), GaBVX#(0), GaBVY#(0), GaBVZ#(0), GaBM#(0)
Dim GaNebR#(0), GaNebA#(0), GaNebY#(0), GaNebS#(0)
Dim GaSys(GA_SYSTEMS - 1), GaSysName$(GA_SYSTEMS - 1)
Global ga_stars, ga_bodies, ga_nebs, ga_mesh, ga_nebmesh, ga_nebsurf, ga_slice, ga_steps, ga_pairs, ga_written
Global ga_dim#
Global ga_satx#, ga_saty#, ga_satz#, ga_satvx#, ga_satvy#, ga_satvz#
Global GaSunX#, GaSunY#, GaSunZ#
Global GaCamX#, GaCamY#, GaCamZ#

; A random number with a bell curve (the sum of three).
Function GaGauss#()
	Return (BenchRnd(-1, 1) + BenchRnd(-1, 1) + BenchRnd(-1, 1)) / 1.7
End Function

; The speed of a circular orbit at radius r.
Function GaCircular#(r#)
	Return GA_V * r / Sqr(r * r + GA_CORE * GA_CORE)
End Function

Function GalaxyCreate()
	ga_stars = Int(30000 * JourneyScale * GA_CPU) + 2000
	ga_bodies = Int(160 * JourneyScale * GA_CPU) + 16
	ga_nebs = Int(800 * JourneyDetail * GA_GPU) + 40
	Dim GaX#(ga_stars - 1), GaY#(ga_stars - 1), GaZ#(ga_stars - 1), GaVX#(ga_stars - 1), GaVY#(ga_stars - 1), GaVZ#(ga_stars - 1)
	Dim GaSize#(ga_stars - 1), GaSurf(ga_stars / GA_QUADS)
	Dim GaBX#(ga_bodies - 1), GaBY#(ga_bodies - 1), GaBZ#(ga_bodies - 1), GaBVX#(ga_bodies - 1), GaBVY#(ga_bodies - 1), GaBVZ#(ga_bodies - 1), GaBM#(ga_bodies - 1)
	Dim GaNebR#(ga_nebs - 1), GaNebA#(ga_nebs - 1), GaNebY#(ga_nebs - 1), GaNebS#(ga_nebs - 1)
	ga_mesh = CreateMesh(sp_gal)
	pitch# = Tan(14)
	For i = 0 To ga_stars - 1
		If (i Mod GA_QUADS) = 0 Then GaSurf(i / GA_QUADS) = CreateSurface(ga_mesh)
		surf = GaSurf(i / GA_QUADS)
		kind = JourneyRndInt(0, 99)
		If kind < 10 Then
			; The bulge: a flattened ball of old, yellow stars, dimmer each so that the middle does not burn out to white.
			x# = GaGauss() * 380 : y# = GaGauss() * 300 : z# = GaGauss() * 380
			r = 150 : g = 120 : b = 85
		Else
			; The disc: two arms (logarithmic spirals) and stars between them, fewer farther out.
			rad# = 250 + (-Log(BenchRnd(0.002, 1))) * 700
			If rad > 3000 Then rad = BenchRnd(300, 3000)
			arm = kind And 1
			a# = Log(rad / 200) / pitch * 57.3 + arm * 180
			If kind < 70 Then a = a + GaGauss() * 18 Else a = BenchRnd(0, 360)
			; A thick disc (thinner towards the edge).
			x# = Cos(a) * rad : z# = Sin(a) * rad : y# = GaGauss() * 170 * (1.3 - rad / 3500)
			If kind < 70 Then
				r = 170 + JourneyRndInt(0, 60) : g = 190 + JourneyRndInt(0, 50) : b = 255
			Else
				r = 255 : g = 230 + JourneyRndInt(0, 25) : b = 200 + JourneyRndInt(0, 40)
			EndIf
		EndIf
		GaX(i) = x : GaY(i) = y : GaZ(i) = z
		; On a circular orbit (anticlockwise seen from above), with a little scatter.
		rad = Sqr(x * x + z * z) + 1
		v# = GaCircular(rad)
		GaVX(i) = -z / rad * v + GaGauss() * 0.3 : GaVZ(i) = x / rad * v + GaGauss() * 0.3 : GaVY(i) = GaGauss() * 0.1
		GaSize(i) = BenchRnd(0.6, 1.4)
		If JourneyRndInt(0, 40) = 0 Then GaSize(i) = GaSize(i) * 2.5
		v = AddVertex(surf, x, y, z, 0, 0) : AddVertex surf, x, y, z, 1, 0 : AddVertex surf, x, y, z, 1, 1 : AddVertex surf, x, y, z, 0, 1
		For k = 0 To 3
			VertexColor surf, v + k, r, g, b, SpClamp01(32000.0 / ga_stars)
		Next
		AddTriangle surf, v, v + 1, v + 2 : AddTriangle surf, v, v + 2, v + 3
	Next
	EntityTexture ga_mesh, JourneyTexture(TEX_PARTICLE, 32)
	EntityFX ga_mesh, 1 + 2 + 8 + 16 + 32
	EntityBlend ga_mesh, 3
	MeshCullBox ga_mesh, -100000, -100000, -100000, 200000, 200000, 200000

	; Star clusters: on circular orbits around the middle, above and below the disc.
	For i = 0 To ga_bodies - 1
		rad# = BenchRnd(400, 3200) : a# = BenchRnd(0, 360)
		GaBX(i) = Cos(a) * rad : GaBZ(i) = Sin(a) * rad : GaBY(i) = GaGauss() * 500
		v# = GaCircular(rad)
		GaBVX(i) = -Sin(a) * v : GaBVZ(i) = Cos(a) * v : GaBVY(i) = 0
		GaBM(i) = BenchRnd(5, 40)
	Next
	; The dwarf galaxy, falling in from above.
	ga_satx = 2600 : ga_saty = 2200 : ga_satz = -800 : ga_satvx = -2.0 : ga_satvy = -3.2 : ga_satvz = 1.5

	; Clouds of gas along the arms.
	ga_nebmesh = CreateMesh(sp_gal)
	ga_nebsurf = CreateSurface(ga_nebmesh)
	; Three in five are the faint glow of the unresolved stars (in the bulge and along the disc: seen from inside, the band of the galaxy
	; across the sky), the others coloured clouds along the arms.
	For i = 0 To ga_nebs - 1
		v = AddVertex(ga_nebsurf, 0, 0, 0, 0, 0) : AddVertex ga_nebsurf, 0, 0, 0, 1, 0 : AddVertex ga_nebsurf, 0, 0, 0, 1, 1 : AddVertex ga_nebsurf, 0, 0, 0, 0, 1
		alpha# = 0.12
		If (i Mod 5) < 3 Then
			If (i Mod 4) = 0 Then
				rad# = Abs(GaGauss()) * 420 + 20 : a# = BenchRnd(0, 360) : GaNebY(i) = GaGauss() * 260
				r = 255 : g = 200 : b = 140
			Else
				rad# = 300 + (-Log(BenchRnd(0.01, 1))) * 900
				If rad > 3200 Then rad = BenchRnd(400, 3200)
				a# = BenchRnd(0, 360) : GaNebY(i) = GaGauss() * 120 * (1.3 - rad / 3500)
				r = 200 : g = 205 : b = 230
			EndIf
			GaNebS(i) = BenchRnd(250, 700) : alpha = 0.016
		Else
			rad# = BenchRnd(500, 2800)
			a# = Log(rad / 200) / pitch * 57.3 + (i And 1) * 180 + GaGauss() * 10
			GaNebY(i) = GaGauss() * 50 : GaNebS(i) = BenchRnd(80, 260)
			Select i Mod 3
				Case 0 : r = 255 : g = 90 : b = 140
				Case 1 : r = 120 : g = 140 : b = 255
				Default : r = 200 : g = 110 : b = 255
			End Select
		EndIf
		GaNebR(i) = rad : GaNebA(i) = a
		; Vertex alpha (with vertex colours EntityAlpha does not apply): as bright in all as 840 clouds are, however many there are.
		For k = 0 To 3
			VertexColor ga_nebsurf, v + k, r, g, b, alpha * GaNebNorm()
		Next
		AddTriangle ga_nebsurf, v, v + 1, v + 2 : AddTriangle ga_nebsurf, v, v + 2, v + 3
	Next
	EntityTexture ga_nebmesh, JourneyTexture(TEX_PARTICLE, 64)
	EntityFX ga_nebmesh, 1 + 2 + 8 + 16 + 32
	EntityBlend ga_nebmesh, 3
	MeshCullBox ga_nebmesh, -100000, -100000, -100000, 200000, 200000, 200000
	HideEntity ga_nebmesh ; TEST: what the clouds cost

	; The star of the journey: on the edge of an arm, and the stars on the map (names made of syllables).
	GaSunX = Cos(200) * GA_SUNR : GaSunZ = Sin(200) * GA_SUNR : GaSunY = 0
	For i = 0 To GA_SYSTEMS - 1
		GaSys(i) = JourneyRndInt(0, ga_stars - 1)
		GaSysName(i) = GaName$()
	Next
	GaSysName(GA_SYSTEMS - 1) = "Kepler's Rest"
	GaSkyCreate()
	ga_steps = 0 : ga_pairs = 0 : ga_written = 0 : ga_slice = 0 : ga_dim = 1
End Function

; The sky beyond the galaxy: a shell around the galaxy camera (it moves with it) of faint background stars, distant galaxies (spirals
; seen at every angle) and large clouds of glowing gas in a few complexes. Built once; how many clouds is the GPU work (overdraw).
Const GA_SKYR# = 20000.0
Global ga_sky, ga_skystars, ga_skygals, ga_skyclouds

Function GaQuad(surf, x#, y#, z#, rx#, ry#, rz#, ux#, uy#, uz#, s#, r, g, b, a#)
	v = AddVertex(surf, x - (rx - ux) * s, y - (ry - uy) * s, z - (rz - uz) * s, 0, 0)
	AddVertex surf, x + (rx + ux) * s, y + (ry + uy) * s, z + (rz + uz) * s, 1, 0
	AddVertex surf, x + (rx - ux) * s, y + (ry - uy) * s, z + (rz - uz) * s, 1, 1
	AddVertex surf, x - (rx + ux) * s, y - (ry + uy) * s, z - (rz + uz) * s, 0, 1
	For k = 0 To 3
		VertexColor surf, v + k, r, g, b, a
	Next
	AddTriangle surf, v, v + 1, v + 2 : AddTriangle surf, v, v + 2, v + 3
End Function

; A quad around the point at distance d in direction dx, dy, dz (a unit vector), facing nx, ny, nz (a unit vector).
Global GaQX#, GaQY#, GaQZ#, GaRX#, GaRY#, GaRZ#, GaUX#, GaUY#, GaUZ#
Function GaBasis(dx#, dy#, dz#, d#, nx#, ny#, nz#)
	GaQX = dx * d : GaQY = dy * d : GaQZ = dz * d
	; Right: across the normal and the world's up (or x when the normal is nearly up).
	If Abs(ny) > 0.95 Then
		GaRX = 0 : GaRY = -nz : GaRZ = ny
	Else
		GaRX = -nz : GaRY = 0 : GaRZ = nx
	EndIf
	l# = Sqr(GaRX * GaRX + GaRY * GaRY + GaRZ * GaRZ)
	GaRX = GaRX / l : GaRY = GaRY / l : GaRZ = GaRZ / l
	GaUX = ny * GaRZ - nz * GaRY : GaUY = nz * GaRX - nx * GaRZ : GaUZ = nx * GaRY - ny * GaRX
End Function

; A random direction (uniform on the sphere) in GaQX, GaQY, GaQZ.
Function GaRandomDir()
	Repeat
		x# = BenchRnd(-1, 1) : y# = BenchRnd(-1, 1) : z# = BenchRnd(-1, 1)
		l# = x * x + y * y + z * z
	Until l > 0.01 And l <= 1
	l = Sqr(l)
	GaQX = x / l : GaQY = y / l : GaQZ = z / l
End Function

; A spiral galaxy seen face on: a bright core and two winding arms, white light in the alpha.
Function GaSpiralTexture(size)
	tex = CreateTexture(size, size, 1 + 2)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To size - 1
		For x = 0 To size - 1
			dx# = (x - size / 2) / (size / 2.0) : dy# = (y - size / 2) / (size / 2.0)
			r# = Sqr(dx * dx + dy * dy) + 0.0001
			a# = ATan2(dy, dx)
			arm# = Cos(2 * a - Log(r) * 260) * 0.5 + 0.5
			n# = JourneyFractal(x * 8.0 / size + 3, y * 8.0 / size + 7, 3)
			i# = Exp(-r * 9) * 1.4 + arm * arm * Exp(-r * 3.2) * (0.5 + n * 0.6)
			If r > 1 Then i = 0
			WritePixelFast x, y, (JourneyClamp(i * 255) Shl 24) Or $FFFFFF, buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

; A cloud of gas: fractal noise that fades towards the edge.
Function GaCloudTexture(size)
	tex = CreateTexture(size, size, 1 + 2)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To size - 1
		For x = 0 To size - 1
			dx# = (x - size / 2) / (size / 2.0) : dy# = (y - size / 2) / (size / 2.0)
			f# = 1 - Sqr(dx * dx + dy * dy)
			If f < 0 Then f = 0
			n# = JourneyFractal(x * 6.0 / size + 11, y * 6.0 / size + 5, 5)
			i# = (n - 0.25) * 1.6 * f * f
			WritePixelFast x, y, (JourneyClamp(i * 255) Shl 24) Or $FFFFFF, buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

Function GaSkyCreate()
	ga_sky = CreatePivot(sp_gal)
	; Background stars.
	stars = CreateMesh(ga_sky)
	ga_skystars = Int(9000 * JourneyDetail * GA_GPU) + 1000
	For i = 0 To ga_skystars - 1
		If (i Mod GA_QUADS) = 0 Then surf = CreateSurface(stars)
		GaRandomDir()
		dx# = GaQX : dy# = GaQY : dz# = GaQZ
		GaBasis dx, dy, dz, GA_SKYR, -dx, -dy, -dz
		c = JourneyRndInt(0, 9)
		If c < 2 Then
			r = 170 : g = 190 : b = 255
		ElseIf c < 4 Then
			r = 255 : g = 210 : b = 160
		Else
			r = 235 : g = 235 : b = 240
		EndIf
		k# = BenchRnd(0.25, 1) ^ 2
		GaQuad surf, GaQX, GaQY, GaQZ, GaRX, GaRY, GaRZ, GaUX, GaUY, GaUZ, BenchRnd(5, 12), r * k, g * k, b * k, 1
	Next
	EntityTexture stars, JourneyTexture(TEX_PARTICLE, 16)
	EntityFX stars, 1 + 2 + 8 + 16 + 32
	EntityBlend stars, 3
	; Distant galaxies, at every angle.
	gals = CreateMesh(ga_sky)
	surf = CreateSurface(gals)
	ga_skygals = 70
	For i = 0 To ga_skygals - 1
		GaRandomDir()
		dx# = GaQX : dy# = GaQY : dz# = GaQZ
		GaRandomDir()
		nx# = -dx * 0.7 + GaQX * 0.7 : ny# = -dy * 0.7 + GaQY * 0.7 : nz# = -dz * 0.7 + GaQZ * 0.7
		l# = Sqr(nx * nx + ny * ny + nz * nz) : nx = nx / l : ny = ny / l : nz = nz / l
		GaBasis dx, dy, dz, GA_SKYR * 0.98, nx, ny, nz
		Select i Mod 4
			Case 0 : r = 255 : g = 220 : b = 180
			Case 1 : r = 180 : g = 200 : b = 255
			Default : r = 230 : g = 225 : b = 235
		End Select
		s# = BenchRnd(90, 260)
		If (i Mod 9) = 0 Then s = BenchRnd(400, 900)
		GaQuad surf, GaQX, GaQY, GaQZ, GaRX, GaRY, GaRZ, GaUX, GaUY, GaUZ, s, r, g, b, BenchRnd(0.5, 1)
	Next
	EntityTexture gals, GaSpiralTexture(128)
	EntityFX gals, 1 + 2 + 8 + 16 + 32
	EntityBlend gals, 3
	; Clouds of gas, gathered in complexes.
	clouds = CreateMesh(ga_sky)
	surf = CreateSurface(clouds)
	ga_skyclouds = Int(90 * JourneyDetail * GA_GPU) + 12
	For i = 0 To ga_skyclouds - 1
		If (i Mod 15) = 0 Then GaRandomDir() : cx# = GaQX : cy# = GaQY : cz# = GaQZ : hue = JourneyRndInt(0, 3)
		dx# = cx + BenchRnd(-0.25, 0.25) : dy# = cy + BenchRnd(-0.25, 0.25) : dz# = cz + BenchRnd(-0.25, 0.25)
		l# = Sqr(dx * dx + dy * dy + dz * dz) : dx = dx / l : dy = dy / l : dz = dz / l
		GaBasis dx, dy, dz, GA_SKYR * 0.95, -dx, -dy, -dz
		Select (hue + i) Mod 5
			Case 0 : r = 255 : g = 80 : b = 120
			Case 1 : r = 90 : g = 130 : b = 255
			Case 2 : r = 180 : g = 90 : b = 255
			Case 3 : r = 80 : g = 220 : b = 200
			Default : r = 255 : g = 150 : b = 90
		End Select
		GaQuad surf, GaQX, GaQY, GaQZ, GaRX, GaRY, GaRZ, GaUX, GaUY, GaUZ, BenchRnd(1500, 4500), r, g, b, BenchRnd(0.25, 0.55)
	Next
	EntityTexture clouds, GaCloudTexture(128)
	EntityFX clouds, 1 + 2 + 8 + 16 + 32
	EntityBlend clouds, 3
	For m = 0 To 2
		Select m
			Case 0 : e = stars
			Case 1 : e = gals
			Default : e = clouds
		End Select
		MeshCullBox e, -100000, -100000, -100000, 200000, 200000, 200000
	Next
End Function

Const GA_SYLLABLES$ = "ka  lor ven tha ri  os  mar zu  el  dra quinsa  "
Function GaName$()
	n$ = ""
	For k = 1 To JourneyRndInt(2, 3)
		n$ = n$ + Trim$(Mid$(GA_SYLLABLES$, JourneyRndInt(0, 11) * 4 + 1, 4))
	Next
	Return Upper$(Left$(n$, 1)) + Mid$(n$, 2)
End Function

; The heavy bodies: every pair pulls on the other, all of them are pulled by the galaxy and the dwarf galaxy.
Function GaBodies(dt#)
	For i = 0 To ga_bodies - 1
		x# = GaBX(i) : y# = GaBY(i) : z# = GaBZ(i)
		r2# = x * x + z * z + 1
		v# = GaCircular(Sqr(r2))
		ax# = -x * v * v / r2 : az# = -z * v * v / r2 : ay# = -y * 0.0004
		For j = 0 To ga_bodies - 1
			If j <> i Then
				dx# = GaBX(j) - x : dy# = GaBY(j) - y : dz# = GaBZ(j) - z
				d2# = dx * dx + dy * dy + dz * dz + 400
				f# = GaBM(j) * 0.05 / (d2 * Sqr(d2))
				ax = ax + dx * f : ay = ay + dy * f : az = az + dz * f
			EndIf
		Next
		GaBVX(i) = GaBVX(i) + ax * dt : GaBVY(i) = GaBVY(i) + ay * dt : GaBVZ(i) = GaBVZ(i) + az * dt
	Next
	ga_pairs = ga_pairs + ga_bodies * (ga_bodies - 1)
	For i = 0 To ga_bodies - 1
		GaBX(i) = GaBX(i) + GaBVX(i) * dt : GaBY(i) = GaBY(i) + GaBVY(i) * dt : GaBZ(i) = GaBZ(i) + GaBVZ(i) * dt
	Next
	; The dwarf galaxy falls through.
	r2# = ga_satx * ga_satx + ga_saty * ga_saty + ga_satz * ga_satz + 1
	f# = GA_V * GA_V / r2
	ga_satvx = ga_satvx - ga_satx * f * dt : ga_satvy = ga_satvy - ga_saty * f * dt : ga_satvz = ga_satvz - ga_satz * f * dt
	ga_satx = ga_satx + ga_satvx * dt : ga_saty = ga_saty + ga_satvy * dt : ga_satz = ga_satz + ga_satvz * dt
End Function

; Moves stars i0 to i1 by dt frames and writes their quads, turned to the camera at cx, cy, cz: facing its plane (map, right
; and up of the camera) or each turned to it (sky).
Function GaStars(i0, i1, dt#, cx#, cy#, cz#, size#, sky)
	If sky = False Then
		; Right and up of the camera in the galaxy's units (the layer is scaled by SP_GALS: back to length 1).
		TFormVector 1, 0, 0, sp_gcam, sp_gal
		rx# = TFormedX() * SP_GALS : ry# = TFormedY() * SP_GALS : rz# = TFormedZ() * SP_GALS
		TFormVector 0, 1, 0, sp_gcam, sp_gal
		ux# = TFormedX() * SP_GALS : uy# = TFormedY() * SP_GALS : uz# = TFormedZ() * SP_GALS
	EndIf
	satk# = 4000 * dt
	For i = i0 To i1
		x# = GaX(i) : y# = GaY(i) : z# = GaZ(i)
		r2# = x * x + z * z + 1
		v# = GaCircular(Sqr(r2))
		k# = v * v / r2 * dt
		dx# = ga_satx - x : dy# = ga_saty - y : dz# = ga_satz - z
		d2# = dx * dx + dy * dy + dz * dz + 40000
		f# = satk / (d2 * Sqr(d2))
		GaVX(i) = GaVX(i) - x * k + dx * f : GaVY(i) = GaVY(i) - y * 0.0004 * dt + dy * f : GaVZ(i) = GaVZ(i) - z * k + dz * f
		x = x + GaVX(i) * dt : y = y + GaVY(i) * dt : z = z + GaVZ(i) * dt
		GaX(i) = x : GaY(i) = y : GaZ(i) = z
		s# = size * GaSize(i)
		If sky Then
			; Turned to the camera: right is across the direction to it and the galaxy's up, up across both.
			ex# = x - cx : ey# = y - cy : ez# = z - cz
			d# = Sqr(ex * ex + ey * ey + ez * ez) + 0.001
			s = s * d
			rx# = -ez : ry# = 0 : rz# = ex
			l# = Sqr(rx * rx + rz * rz) + 0.001
			rx = rx / l : rz = rz / l
			ux# = (ey * rz - ez * ry) / d : uy# = (ez * rx - ex * rz) / d : uz# = (ex * ry - ey * rx) / d
		EndIf
		surf = GaSurf(i / GA_QUADS)
		q = (i Mod GA_QUADS) * 4
		VertexCoords surf, q, x - (rx - ux) * s, y - (ry - uy) * s, z - (rz - uz) * s
		VertexCoords surf, q + 1, x + (rx + ux) * s, y + (ry + uy) * s, z + (rz + uz) * s
		VertexCoords surf, q + 2, x + (rx - ux) * s, y + (ry - uy) * s, z + (rz - uz) * s
		VertexCoords surf, q + 3, x - (rx + ux) * s, y - (ry + uy) * s, z - (rz + uz) * s
	Next
	ga_written = ga_written + i1 - i0 + 1
End Function

; The clouds of gas turn with the arms. On the map they face the camera's plane; as the sky each faces the camera (which turns between
; the updates), and the ones close to it shrink so that none covers the whole sky.
Function GaNebulae(size#, sky, dt#)
	TFormVector 1, 0, 0, sp_gcam, sp_gal
	rx# = TFormedX() * SP_GALS : ry# = TFormedY() * SP_GALS : rz# = TFormedZ() * SP_GALS
	TFormVector 0, 1, 0, sp_gcam, sp_gal
	ux# = TFormedX() * SP_GALS : uy# = TFormedY() * SP_GALS : uz# = TFormedZ() * SP_GALS
	For i = 0 To ga_nebs - 1
		GaNebA(i) = GaNebA(i) + GaCircular(GaNebR(i)) / GaNebR(i) * 57.3 * 0.6 * dt
		x# = Cos(GaNebA(i)) * GaNebR(i) : z# = Sin(GaNebA(i)) * GaNebR(i) : y# = GaNebY(i)
		s# = GaNebS(i) * size
		If sky Then
			ex# = x - GaCamX : ey# = y - GaCamY : ez# = z - GaCamZ
			d# = Sqr(ex * ex + ey * ey + ez * ez) + 0.001
			If s > d * 0.4 Then s = d * 0.4
			rx = -ez : ry = 0 : rz = ex
			l# = Sqr(rx * rx + rz * rz) + 0.001
			rx = rx / l : rz = rz / l
			ux = (ey * rz - ez * ry) / d : uy = (ez * rx - ex * rz) / d : uz = (ex * ry - ey * rx) / d
		EndIf
		q = i * 4
		VertexCoords ga_nebsurf, q, x - (rx - ux) * s, y - (ry - uy) * s, z - (rz - uz) * s
		VertexCoords ga_nebsurf, q + 1, x + (rx + ux) * s, y + (ry + uy) * s, z + (rz + uz) * s
		VertexCoords ga_nebsurf, q + 2, x + (rx - ux) * s, y + (ry - uy) * s, z + (rz - uz) * s
		VertexCoords ga_nebsurf, q + 3, x - (rx + ux) * s, y - (ry + uy) * s, z - (rz + uz) * s
	Next
End Function

Function GaNebNorm#()
	Return SpClamp01(840.0 / ga_nebs)
End Function

; The clouds' brightness times k (the vertex alpha is written again only when k changes).
Function GaNebDim(k#)
	If k = ga_dim Then Return
	ga_dim = k
	For i = 0 To ga_nebs - 1
		If (i Mod 5) < 3 Then alpha# = 0.016 Else alpha# = 0.12
		For q = 0 To 3
			VertexColor ga_nebsurf, i * 4 + q, VertexRed(ga_nebsurf, i * 4 + q), VertexGreen(ga_nebsurf, i * 4 + q), VertexBlue(ga_nebsurf, i * 4 + q), alpha * GaNebNorm() * k
		Next
	Next
End Function

; The meshes of the galaxy freed, when it is not seen any more.
Function GalaxyDrop()
	If ga_mesh = 0 Then Return
	FreeEntity ga_mesh : FreeEntity ga_nebmesh : FreeEntity ga_sky
	ga_mesh = 0 : ga_nebmesh = 0 : ga_sky = 0
End Function

; One frame of the galaxy. map: the whole simulation, every quad (segment 1); otherwise the sky (a slice), nothing when the sky of
; the planet hides it.
Function GalaxyUpdate(map)
	If ga_mesh = 0 Then Return
	PositionEntity ga_sky, GaCamX, GaCamY, GaCamZ
	If map Then
		; Time runs fast while the whole galaxy is in view and slows down to nearly nothing as the camera closes in on a star (the
		; work per frame stays the same).
		dx# = GaCamX : dy# = GaCamY : dz# = GaCamZ
		d# = Sqr(dx * dx + dy * dy + dz * dz)
		ex# = GaCamX - GaSunX : ey# = GaCamY - GaSunY : ez# = GaCamZ - GaSunZ
		dt# = Sqr(ex * ex + ey * ey + ez * ez) / 9000.0
		If dt > 1 Then dt = 1
		dt = dt * dt * 0.35 + 0.0005
		GaBodies dt
		size# = d * 0.0012
		If size < 1.5 Then size = 1.5
		GaNebDim 1
		GaStars 0, ga_stars - 1, dt, GaCamX, GaCamY, GaCamZ, size, False
		GaNebulae 1, False, dt
		ga_steps = ga_steps + 1
	ElseIf sp_sky Then
		; From inside, the glow of the middle overlaps itself across the sky: fainter, so the band of the galaxy does not burn out.
		GaNebDim 0.2
		If ga_slice = 0 Then GaBodies 0.0005 * GA_SLICES : GaNebulae 2, True, 0.0005 * GA_SLICES
		i0 = ga_slice * ga_stars / GA_SLICES
		i1 = (ga_slice + 1) * ga_stars / GA_SLICES - 1
		GaStars i0, i1, 0.0005 * GA_SLICES, GaCamX, GaCamY, GaCamZ, 0.0035, True
		ga_slice = (ga_slice + 1) Mod GA_SLICES
		ga_steps = ga_steps + 1
	EndIf
End Function

; The names of the stars on the map and the route to the star of the journey, k# the size of the UI, a# how visible.
Function GaMapUi(k#, a#)
	If a <= 0 Then Return
	px# = -1 : py# = -1
	For i = 0 To GA_SYSTEMS - 1
		If i = GA_SYSTEMS - 1 Then
			x# = GaSunX : y# = GaSunY : z# = GaSunZ
		Else
			s = GaSys(i) : x# = GaX(s) : y# = GaY(s) : z# = GaZ(s)
		EndIf
		TFormPoint x, y, z, sp_gal, 0
		CameraProject sp_gcam, TFormedX(), TFormedY(), TFormedZ()
		If ProjectedZ() > 0 Then
			sx# = ProjectedX() : sy# = ProjectedY()
			If i = GA_SYSTEMS - 1 Then c = 255 Else c = 170
			UiFrame sx - 6 * k, sy - 6 * k, 12 * k, 12 * k, c, c, 100, a
			UiText sx + 10 * k, sy - 8 * k, GaSysName(i), c, c, c, a, k * 0.8, False
			; The route: the i1 six stars, one after another, as a dotted line.
			If i >= GA_SYSTEMS - 6 Then
				If px >= 0 Then
					For t = 1 To 15
						f# = t / 16.0
						UiRect px + (sx - px) * f - 2, py + (sy - py) * f - 2, 4, 4, 120, 220, 255, a
					Next
				EndIf
				px = sx : py = sy
			EndIf
		Else
			px = -1
		EndIf
	Next
End Function

Function GalaxyResult$()
	Return " stars=" + ga_stars + " bodies=" + ga_bodies + " clouds=" + ga_nebs + " steps=" + ga_steps + " pairs=" + ga_pairs + " written=" + ga_written + " sky_stars=" + ga_skystars + " sky_galaxies=" + ga_skygals + " sky_clouds=" + ga_skyclouds
End Function
