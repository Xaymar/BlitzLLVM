; Arden up close (the orbit layer, 1 unit = 1 km): the planet as a sphere built from a cube (six faces of quads, the top face, over
; the north pole where the ship comes down, finer than the others), coloured by its vertices from the same noise as the ground of the
; local layer near the pole (TeHeight), a shell of clouds and the glow of the air around the edge. The system layer's Arden is the same
; sphere, coarser (ArdenMesh), so nothing changes when one takes over from the other.
;
; The orbit layer is drawn while the ship is near Arden; down in the air it fogs over with the local layer's fog, so that the edge of
; the ground of the local layer fades into the planet.

Const OR_GPU# = 4.0                  ; the quads of the faces of the sphere (times the detail)
Const OR_POLE# = 400.0               ; within this many km of the pole the colours are those of the local ground

Global or_planet, or_clouds, or_haze, or_hazes, or_glow, or_glows, or_quads
Const OR_RING = 96                     ; segments of the rings of the air
Const OR_AIR# = 160.0                  ; how high the air reaches (km), as the rings show it
Global ArR, ArG, ArB, ArA
Global sp_air#                         ; how thick the air of the local layer is (0 in space, 1 down in it)

; The colour of Arden at the point ux, uy, uz of the unit sphere, in ArR, ArG, ArB (ArA the clouds there, 0 to 255).
Function ArdenColour(ux#, uy#, uz#)
	n# = (JourneyFractal(ux * 2.5 + 5, uz * 2.5 + uy * 1.7 + 3, 5) + JourneyFractal(uy * 2.5 + 9, ux * 2.5 - uz * 1.7 + 1, 5)) * 0.5
	If n > 0.47 Then
		h# = (n - 0.47) * 4
		ArR = 70 + h * 160 : ArG = 110 + h * 50 : ArB = 50 + h * 40
	Else
		ArR = 20 + n * 30 : ArG = 50 + n * 70 : ArB = 110 + n * 120
	EndIf
	c# = JourneyFractal(ux * 4 + uy * 2 + 40, uz * 4 - uy * 2 + 20, 5)
	ArA = JourneyClamp((c - 0.47) * 900)
	; Near the pole: the colours of the ground of the local layer.
	If uy > 0.9 Then
		px# = ux / uy * SP_ARDENR : pz# = uz / uy * SP_ARDENR
		r# = Sqr(px * px + pz * pz)
		If r < OR_POLE Then
			TeColour TeHeight(px * 1000, pz * 1000), 0
			TeCityTint px * 1000, pz * 1000
			w# = (OR_POLE - r) / (OR_POLE * 0.75)
			If w > 1 Then w = 1
			ArR = ArR + (TeR - ArR) * w : ArG = ArG + (TeG - ArG) * w : ArB = ArB + (TeB - ArB) * w
		EndIf
	EndIf
End Function

; Arden as a mesh of radius r (in the parent's units) with n x n quads per face (the top face, over the pole, top times that),
; coloured; clouds: the shell of clouds instead (white, see-through where there are none).
Function ArdenMesh(parent, n, top, r#, clouds)
	m = CreateMesh(parent)
	For f = 0 To 5
		s = CreateSurface(m)
		k = n
		If f = 2 Then k = n * top
		For j = 0 To k
			For i = 0 To k
				a# = i * 2.0 / k - 1 : b# = j * 2.0 / k - 1
				Select f
					Case 0 : x# = 1 : y# = b : z# = -a
					Case 1 : x# = -1 : y# = b : z# = a
					Case 2 : x# = a : y# = 1 : z# = -b
					Case 3 : x# = a : y# = -1 : z# = b
					Case 4 : x# = a : y# = b : z# = 1
					Default : x# = -a : y# = b : z# = -1
				End Select
				l# = Sqr(x * x + y * y + z * z)
				x = x / l : y = y / l : z = z / l
				v = AddVertex(s, x * r, y * r, z * r, i * 1.0 / k, j * 1.0 / k)
				VertexNormal s, v, x, y, z
				ArdenColour x, y, z
				If clouds Then VertexColor s, v, 255, 255, 255, ArA / 255.0 Else VertexColor s, v, ArR, ArG, ArB
			Next
		Next
		For j = 0 To k - 1
			For i = 0 To k - 1
				v = j * (k + 1) + i
				AddTriangle s, v, v + k + 1, v + 1
				AddTriangle s, v + 1, v + k + 1, v + k + 2
			Next
		Next
		or_quads = or_quads + k * k
	Next
	If clouds Then EntityFX m, 2 + 32 Else EntityFX m, 2
	Return m
End Function

Function OrbitCreate()
	or_quads = 0
	n = Int(40 * Sqr(JourneyDetail * OR_GPU)) + 8
	or_planet = ArdenMesh(sp_orb, n, 3, SP_ARDENR, False)
	or_clouds = ArdenMesh(sp_orb, n, 2, SP_ARDENR + 9, True)
	; The air around the edge: two rings in the plane where the sight lines touch the planet, turned to the camera every frame. The
	; haze (blended) runs from over the disc out to the edge, the glow (added) from the edge out to the top of the air; their colours
	; follow the sun around the rim (blue by day, red at the terminator, nothing at night, brighter with the sun behind the planet).
	or_haze = CreateMesh(sp_orb)
	or_hazes = CreateSurface(or_haze)
	or_glow = CreateMesh(sp_orb)
	or_glows = CreateSurface(or_glow)
	For k = 0 To OR_RING * 3 - 1
		AddVertex or_hazes, 0, 0, 0 : AddVertex or_glows, 0, 0, 0
	Next
	For k = 0 To OR_RING - 1
		k1 = (k + 1) Mod OR_RING
		For c = 0 To 1
			AddTriangle or_hazes, k * 3 + c, k1 * 3 + c, k1 * 3 + c + 1 : AddTriangle or_hazes, k * 3 + c, k1 * 3 + c + 1, k * 3 + c + 1
			AddTriangle or_glows, k * 3 + c, k1 * 3 + c, k1 * 3 + c + 1 : AddTriangle or_glows, k * 3 + c, k1 * 3 + c + 1, k * 3 + c + 1
		Next
	Next
	EntityFX or_haze, 1 + 2 + 16 + 32
	EntityFX or_glow, 1 + 2 + 16 + 32
	EntityBlend or_glow, 3
	HideEntity or_haze : HideEntity or_glow
	sp_orbok = False
End Function

; One frame of the orbit layer: the glow of the air placed for the camera; the fog of the local camera (fogfar in metres, 0 for none).
Function OrbitUpdate(fogfar#)
	If sp_orbok = False Then Return
	TFormPoint EntityX(sp_ocam, True), EntityY(sp_ocam, True), EntityZ(sp_ocam, True), 0, sp_orb
	cx# = TFormedX() : cy# = TFormedY() : cz# = TFormedZ()
	d# = Sqr(cx * cx + cy * cy + cz * cz)
	r2# = SP_ARDENR + OR_AIR
	If d > SP_ARDENR * 1.0002 And sp_air < 0.999 Then
		; The plane of the rim, and how far out on it the ground ends and the air ends. Inside the air the band keeps the width it
		; had at its top (the horizon still glows) and fades as the sky of the local layer takes over.
		a# = SP_ARDENR * SP_ARDENR / d
		pd# = d - a
		rim# = SP_ARDENR * Sqr(1 - (SP_ARDENR / d) ^ 2)
		ar# = ASin(SP_ARDENR / d)
		If d > r2 * 1.001 Then w# = ASin(r2 / d) - ar Else w# = 2 + 10 * Sqr((d - SP_ARDENR) / OR_AIR)
		If ar + w > 88 Then w = 88 - ar
		top# = pd * Tan(ar + w)
		th# = top - rim
		fade# = 1 - sp_air
		inner# = rim - th * 3
		If inner < rim * 0.5 Then inner = rim * 0.5
		For e = 0 To 1
			If e = 0 Then ent = or_haze Else ent = or_glow
			PositionEntity ent, cx / d * a, cy / d * a, cz / d * a
			PointEntity ent, sp_ocam
			ShowEntity ent
		Next
		; Towards the sun (in the layer), and towards the camera from the planet.
		TFormVector 0, 0, 1, sp_light, sp_orb
		lx# = -TFormedX() : ly# = -TFormedY() : lz# = -TFormedZ()
		ll# = Sqr(lx * lx + ly * ly + lz * lz) + 0.0001
		lx = lx / ll : ly = ly / ll : lz = lz / ll
		; With the sun behind the planet, the whole rim lights up (light scattered forward, towards the camera).
		back# = -(cx * lx + cy * ly + cz * lz) / d
		If back < 0 Then back = 0
		back = back ^ 4
		For k = 0 To OR_RING - 1
			an# = k * 360.0 / OR_RING
			ux# = Cos(an) : uy# = Sin(an)
			TFormPoint ux * rim, uy * rim, 0, or_haze, sp_orb
			px# = TFormedX() : py# = TFormedY() : pz# = TFormedZ()
			pl# = Sqr(px * px + py * py + pz * pz) + 0.0001
			sun# = (px * lx + py * ly + pz * lz) / pl
			day# = SpClamp01((sun + 0.25) / 0.55)
			dusk# = SpClamp01(1 - Abs(sun - 0.02) / 0.3)
			lit# = (day + back * 1.5) * fade
			r# = 80 + 175 * dusk + 120 * back : g# = 150 - 40 * dusk + 90 * back : b# = 255 - 150 * dusk
			v = k * 3
			; The haze: nothing over the disc, thickest at the rim, thinning above it.
			VertexCoords or_hazes, v, ux * inner, uy * inner, 0
			VertexCoords or_hazes, v + 1, ux * rim, uy * rim, 0
			VertexCoords or_hazes, v + 2, ux * (rim + th * 0.35), uy * (rim + th * 0.35), 0
			VertexColor or_hazes, v, r, g, b, 0
			VertexColor or_hazes, v + 1, r, g, b, SpClamp01(0.55 * lit)
			VertexColor or_hazes, v + 2, r, g, b, SpClamp01(0.25 * lit)
			; The glow: bright just above the ground, gone at the top of the air.
			VertexCoords or_glows, v, ux * (rim - th * 0.1), uy * (rim - th * 0.1), 0
			VertexCoords or_glows, v + 1, ux * (rim + th * 0.25), uy * (rim + th * 0.25), 0
			VertexCoords or_glows, v + 2, ux * top, uy * top, 0
			VertexColor or_glows, v, r, g, b, 0
			VertexColor or_glows, v + 1, r, g, b, SpClamp01(0.9 * lit)
			VertexColor or_glows, v + 2, r, g, b, 0
		Next
	Else
		HideEntity or_haze : HideEntity or_glow
	EndIf
	If fogfar > 0 Then
		CameraFogMode sp_ocam, 1
		CameraFogColor sp_ocam, sp_skyr, sp_skyg, sp_skyb
		CameraFogRange sp_ocam, fogfar * 0.12 / 1000.0, fogfar / 1000.0
	Else
		CameraFogMode sp_ocam, 0
	EndIf
End Function

Function OrbitResult$()
	Return " orbit_quads=" + or_quads
End Function
