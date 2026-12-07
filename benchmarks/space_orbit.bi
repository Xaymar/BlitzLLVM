; Arden up close (the orbit layer, 1 unit = 1 km): the planet as a sphere built from a cube (six faces of quads, the top face, over
; the north pole where the ship comes down, finer than the others), coloured by its vertices from the same noise as the ground of the
; local layer near the pole (TeHeight), a shell of clouds and the glow of the air around the edge. The system layer's Arden is the same
; sphere, coarser (ArdenMesh), so nothing changes when one takes over from the other.
;
; The orbit layer is drawn while the ship is near Arden; down in the air it fogs over with the local layer's fog, so that the edge of
; the ground of the local layer fades into the planet.

Const OR_GPU# = 1.0                  ; the quads of the faces of the sphere (times the detail)
Const OR_POLE# = 400.0               ; within this many km of the pole the colours are those of the local ground

Global or_planet, or_clouds, or_limb, or_quads
Global ArR, ArG, ArB, ArA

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
	; The glow of the air around the edge: a quad facing the camera, on the plane of the circle where the sight lines touch the
	; planet, its ring at the edge.
	or_limb = CreateMesh(sp_orb)
	s = CreateSurface(or_limb)
	AddVertex s, -1, -1, 0, 0, 1 : AddVertex s, 1, -1, 0, 1, 1 : AddVertex s, 1, 1, 0, 1, 0 : AddVertex s, -1, 1, 0, 0, 0
	AddTriangle s, 0, 2, 1 : AddTriangle s, 0, 3, 2
	size = 256
	tex = CreateTexture(size, size, 1 + 2)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	For y = 0 To size - 1
		For x = 0 To size - 1
			dx# = (x - size / 2) / (size / 2.0) : dy# = (y - size / 2) / (size / 2.0)
			d# = Sqr(dx * dx + dy * dy)
			If d < 0.94 Then
				a# = 0.15 + 0.85 * ((d / 0.94) ^ 8)
			Else
				a# = Exp(-((d - 0.94) / 0.022) ^ 2)
			EndIf
			WritePixelFast x, y, (JourneyClamp(a * 255) Shl 24) Or $FFFFFF, buffer
		Next
	Next
	UnlockBuffer buffer
	EntityTexture or_limb, tex
	EntityColor or_limb, 110, 165, 255
	EntityBlend or_limb, 3
	EntityFX or_limb, 1 + 16
	sp_orbok = False
End Function

; One frame of the orbit layer: the glow of the air placed for the camera; the fog of the local camera (fogfar in metres, 0 for none).
Function OrbitUpdate(fogfar#)
	If sp_orbok = False Then Return
	TFormPoint EntityX(sp_ocam, True), EntityY(sp_ocam, True), EntityZ(sp_ocam, True), 0, sp_orb
	cx# = TFormedX() : cy# = TFormedY() : cz# = TFormedZ()
	d# = Sqr(cx * cx + cy * cy + cz * cz)
	rr# = SP_ARDENR * 1.004
	If d > rr Then
		a# = SP_ARDENR * SP_ARDENR / d
		rho# = SP_ARDENR * Sqr(1 - (SP_ARDENR / d) ^ 2)
		PositionEntity or_limb, cx / d * a, cy / d * a, cz / d * a
		PointEntity or_limb, sp_ocam
		ScaleEntity or_limb, rho / 0.94, rho / 0.94, 1
		ShowEntity or_limb
	Else
		HideEntity or_limb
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
