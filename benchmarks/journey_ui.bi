; The user interface of the journeys, drawn the way Blitz3D games drew theirs with libraries like Draw3D: one mesh with one surface in
; front of the camera, cleared and built again every frame from quads (panels, bars, icons) and one quad per letter, all from one
; texture (an atlas of letters, icons and a white block). Nothing of it is 2D drawing on the back buffer: it is vertices written by
; the CPU every frame and one draw, like a game's HUD.

Const UI_ATLAS = 512
Const UI_CELL = 32               ; letters: 16 per row from character 32 on, rows 0 to 5
Const UI_AREAY# = 300000.0, UI_AREAZ# = 0.0, UI_DIST# = 1000.0
Const UI_ICON = 64               ; icons: 8 per row from y 256 on, 32 of them

Global UiMesh, UiSurf, UiAtlas, UiCamera
Dim UiCellPixel(UI_CELL * UI_CELL - 1)
Global UiW, UiH, UiFontH
Global UiFontScale# = 1
Global UiQuads, UiGlyphs, UiQuadsFrame, UiGlyphsFrame
Global UiClipOn, UiClipX0#, UiClipY0#, UiClipX1#, UiClipY1#
Dim UiGlyphW(127)

; Draws icon number i into the atlas at its cell, from simple shapes in the colours of what it shows (the icons of journey_game.bi's
; items and the HUD).
Function UiDrawIcon(i)
	x = (i Mod 8) * UI_ICON : y = 256 + (i / 8) * UI_ICON
	cx = x + UI_ICON / 2 : cy = y + UI_ICON / 2
	Select i Mod 16
		Case 0 ; potion
			Color 200, 40, 50 : Oval cx - 16, cy - 8, 32, 30
			Color 180, 180, 200 : Rect cx - 5, cy - 22, 10, 16
		Case 1 ; sword
			Color 200, 200, 220 : Rect cx - 3, y + 6, 6, 40
			Color 140, 100, 40 : Rect cx - 12, y + 44, 24, 5 : Rect cx - 2, y + 48, 4, 12
		Case 2 ; shield
			Color 120, 80, 40 : Oval cx - 22, cy - 24, 44, 50
			Color 200, 180, 60 : Oval cx - 8, cy - 8, 16, 16
		Case 3 ; armour
			Color 150, 150, 165 : Rect cx - 18, cy - 20, 36, 40
			Color 110, 110, 120 : Rect cx - 26, cy - 20, 10, 22 : Rect cx + 16, cy - 20, 10, 22
		Case 4 ; helmet
			Color 160, 160, 175 : Oval cx - 18, cy - 20, 36, 36
			Color 40, 40, 50 : Rect cx - 12, cy, 24, 6
		Case 5 ; coin
			Color 230, 190, 40 : Oval cx - 16, cy - 16, 32, 32
			Color 180, 140, 20 : Oval cx - 10, cy - 10, 20, 20
		Case 6 ; key
			Color 210, 180, 80 : Oval cx - 18, cy - 10, 18, 18 : Rect cx - 2, cy - 3, 24, 6 : Rect cx + 14, cy, 4, 10
		Case 7 ; scroll
			Color 230, 210, 160 : Rect cx - 18, cy - 14, 36, 28
			Color 120, 90, 50 : Line cx - 12, cy - 6, cx + 12, cy - 6 : Line cx - 12, cy + 2, cx + 10, cy + 2
		Case 8 ; gem
			Color 60, 200, 230 : Oval cx - 12, cy - 16, 24, 32
		Case 9 ; bow
			Color 140, 90, 40 : Oval cx - 22, y + 6, 30, 52, False : Color 220, 220, 220 : Line cx - 7, y + 8, cx - 7, y + 56
		Case 10 ; boots
			Color 110, 70, 40 : Rect cx - 14, cy - 20, 12, 34 : Rect cx - 14, cy + 6, 26, 10
		Case 11 ; ring
			Color 230, 200, 60 : Oval cx - 14, cy - 14, 28, 28, False : Oval cx - 13, cy - 13, 26, 26, False
		Case 12 ; apple
			Color 200, 40, 30 : Oval cx - 16, cy - 14, 32, 30 : Color 60, 140, 40 : Rect cx - 1, cy - 22, 3, 10
		Case 13 ; mushroom
			Color 200, 60, 50 : Oval cx - 18, cy - 16, 36, 20 : Color 230, 220, 200 : Rect cx - 5, cy - 2, 10, 18
		Case 14 ; gloves
			Color 120, 80, 50 : Rect cx - 14, cy - 10, 28, 26 : Rect cx - 14, cy - 22, 6, 14 : Rect cx + 8, cy - 18, 6, 10
		Case 15 ; skull
			Color 220, 220, 210 : Oval cx - 16, cy - 18, 32, 30 : Color 20, 20, 20 : Oval cx - 10, cy - 8, 8, 8 : Oval cx + 2, cy - 8, 8, 8
	End Select
	; The second set of 16 are the same shapes with a frame, for the rarer items.
	If i >= 16 Then
		Color 230, 200, 80 : Rect x + 2, y + 2, UI_ICON - 4, UI_ICON - 4, False
	EndIf
End Function

; Makes the atlas: the letters of the current font, the icons and a white block, then the alpha: letters get their brightness as alpha
; (white letters, tinted by the vertex colours), icons are solid where something was drawn.
Function UiMakeAtlas()
	UiAtlas = CreateTexture(UI_ATLAS, UI_ATLAS, 1 + 2)
	buffer = TextureBuffer(UiAtlas)
	UiFontH = FontHeight()
	; The letters are drawn on the back buffer, one at a time, and copied into the atlas, as Blitz3D programs do it: the original
	; Blitz3D's Text onto a texture drew no letters on Windows 11 (the shapes it drew).
	SetBuffer BackBuffer()
	For c = 32 To 127
		i = c - 32
		Color 0, 0, 0 : Rect 0, 0, UI_CELL, UI_CELL, True
		Color 255, 255, 255 : Text 2, 2, Chr$(c)
		UiGlyphW(c) = StringWidth(Chr$(c))
		LockBuffer BackBuffer()
		For y = 0 To UI_CELL - 1
			For x = 0 To UI_CELL - 1
				UiCellPixel(y * UI_CELL + x) = ReadPixelFast(x, y) And $FFFFFF
			Next
		Next
		UnlockBuffer BackBuffer()
		ox = (i Mod 16) * UI_CELL : oy = (i / 16) * UI_CELL
		LockBuffer buffer
		For y = 0 To UI_CELL - 1
			For x = 0 To UI_CELL - 1
				WritePixelFast ox + x, oy + y, $FF000000 Or UiCellPixel(y * UI_CELL + x), buffer
			Next
		Next
		UnlockBuffer buffer
	Next
	SetBuffer buffer
	For i = 0 To 31
		UiDrawIcon i
	Next
	Color 255, 255, 255
	Rect UI_ATLAS - 32, UI_ATLAS - 32, 32, 32, True
	; Read back while the texture is still the buffer that is drawn to (BlitzLLVM 2.1 misses it in some cases after SetBuffer moved on).
	LockBuffer buffer
	For y = 0 To UI_ATLAS - 1
		For x = 0 To UI_ATLAS - 1
			c = ReadPixelFast(x, y, buffer) And $FFFFFF
			r = (c Shr 16) And 255 : g = (c Shr 8) And 255 : b = c And 255
			If y < 6 * UI_CELL Then
				l = r
				If g > l Then l = g
				If b > l Then l = b
				WritePixelFast x, y, (l Shl 24) Or $FFFFFF, buffer
			ElseIf c <> 0 Then
				WritePixelFast x, y, $FF000000 Or c, buffer
			Else
				WritePixelFast x, y, 0, buffer
			EndIf
		Next
	Next
	UnlockBuffer buffer
	SetBuffer BackBuffer()
End Function

; Makes the UI's own camera, as Blitz3D programs do it: in an area of the world of its own (UI_AREAY, UI_AREAZ) that no other camera
; reaches, drawn after the world's cameras (lowest EntityOrder) and clearing only the depth, so the HUD goes over the frame; its range
; reaches only the UI mesh. The mesh is in front of it, at distance UI_DIST with the scale 2 * UI_DIST / width: one pixel of the window
; is one unit of the mesh, and the standard zoom (1) fills the window exactly. A pixel is 2 * UI_DIST / width units big, far above what
; a float resolves out there. cam is the segment's camera; the UI does not move with it.
Function UiAttach(cam)
	UiW = GraphicsWidth() : UiH = GraphicsHeight()
	; The letters of the default font are small: they are drawn bigger on bigger windows.
	UiFontScale = UiH / 480.0
	If UiFontScale < 1 Then UiFontScale = 1
	UiCamera = CreateCamera()
	PositionEntity UiCamera, 0, UI_AREAY, UI_AREAZ
	CameraClsMode UiCamera, False, True
	CameraRange UiCamera, UI_DIST * 0.9, UI_DIST * 1.1
	EntityOrder UiCamera, -100
	UiMakeAtlas()
	UiMesh = CreateMesh(UiCamera)
	UiSurf = CreateSurface(UiMesh)
	PositionEntity UiMesh, 0, 0, UI_DIST
	ScaleEntity UiMesh, 2.0 * UI_DIST / UiW, 2.0 * UI_DIST / UiW, 1
	EntityTexture UiMesh, UiAtlas
	EntityFX UiMesh, 1 + 2 + 8 + 16 + 32
	EntityOrder UiMesh, -10
	MeshCullBox UiMesh, -100000, -100000, -100000, 200000, 200000, 200000
	UiQuads = 0 : UiGlyphs = 0
End Function

Function UiBegin()
	ClearSurface UiSurf
	UiQuadsFrame = 0 : UiGlyphsFrame = 0
	UiClipOn = False
End Function

Function UiClip(x#, y#, w#, h#)
	UiClipOn = True
	UiClipX0 = x : UiClipY0 = y : UiClipX1 = x + w : UiClipY1 = y + h
End Function

Function UiNoClip()
	UiClipOn = False
End Function

; A quad from x, y (pixels from the top left) of w x h with the atlas pixels u0, v0 to u1, v1, cut to the clip rectangle.
Function UiQuad(x#, y#, w#, h#, u0#, v0#, u1#, v1#, r, g, b, a#)
	x1# = x + w : y1# = y + h
	If UiClipOn Then
		If x >= UiClipX1 Or y >= UiClipY1 Or x1 <= UiClipX0 Or y1 <= UiClipY0 Then Return
		If x < UiClipX0 Then u0 = u0 + (u1 - u0) * (UiClipX0 - x) / w : x = UiClipX0
		If y < UiClipY0 Then v0 = v0 + (v1 - v0) * (UiClipY0 - y) / h : y = UiClipY0
		If x1 > UiClipX1 Then u1 = u1 - (u1 - u0) * (x1 - UiClipX1) / (x1 - x) : x1 = UiClipX1
		If y1 > UiClipY1 Then v1 = v1 - (v1 - v0) * (y1 - UiClipY1) / (y1 - y) : y1 = UiClipY1
	EndIf
	hw# = UiW / 2 : hh# = UiH / 2
	s# = 1.0 / UI_ATLAS
	v = AddVertex(UiSurf, x - hw, hh - y, 0, u0 * s, v0 * s)
	AddVertex UiSurf, x1 - hw, hh - y, 0, u1 * s, v0 * s
	AddVertex UiSurf, x1 - hw, hh - y1, 0, u1 * s, v1 * s
	AddVertex UiSurf, x - hw, hh - y1, 0, u0 * s, v1 * s
	VertexColor UiSurf, v, r, g, b, a
	VertexColor UiSurf, v + 1, r, g, b, a
	VertexColor UiSurf, v + 2, r, g, b, a
	VertexColor UiSurf, v + 3, r, g, b, a
	AddTriangle UiSurf, v, v + 1, v + 2
	AddTriangle UiSurf, v, v + 2, v + 3
	UiQuadsFrame = UiQuadsFrame + 1
	UiQuads = UiQuads + 1
End Function

Function UiRect(x#, y#, w#, h#, r, g, b, a#)
	UiQuad x, y, w, h, UI_ATLAS - 28, UI_ATLAS - 28, UI_ATLAS - 4, UI_ATLAS - 4, r, g, b, a
End Function

Function UiFrame(x#, y#, w#, h#, r, g, b, a#)
	UiRect x, y, w, 2, r, g, b, a
	UiRect x, y + h - 2, w, 2, r, g, b, a
	UiRect x, y + 2, 2, h - 4, r, g, b, a
	UiRect x + w - 2, y + 2, 2, h - 4, r, g, b, a
End Function

Function UiIcon(x#, y#, size#, icon, r, g, b, a#)
	u = (icon Mod 8) * UI_ICON : v = 256 + ((icon / 8) Mod 4) * UI_ICON
	UiQuad x, y, size, size, u, v, u + UI_ICON, v + UI_ICON, r, g, b, a
End Function

Function UiTextWidth#(s$, scale#)
	scale = scale * UiFontScale
	w# = 0
	For i = 1 To Len(s$)
		c = Asc(Mid$(s$, i, 1))
		If c >= 32 And c < 128 Then w = w + UiGlyphW(c) * scale
	Next
	Return w
End Function

; Text from x, y; centred around x when centre is True.
Function UiText(x#, y#, s$, r, g, b, a#, scale#, centre)
	If centre Then x = x - UiTextWidth(s$, scale) / 2
	scale = scale * UiFontScale
	h# = (UiFontH + 2) * scale
	For i = 1 To Len(s$)
		c = Asc(Mid$(s$, i, 1))
		If c > 32 And c < 128 Then
			k = c - 32
			u = (k Mod 16) * UI_CELL + 1 : v = (k / 16) * UI_CELL + 1
			UiQuad x, y, (UiGlyphW(c) + 2) * scale, h, u, v, u + UiGlyphW(c) + 2, v + UiFontH + 2, r, g, b, a
			UiGlyphsFrame = UiGlyphsFrame + 1
			UiGlyphs = UiGlyphs + 1
		EndIf
		If c >= 32 And c < 128 Then x = x + UiGlyphW(c) * scale
	Next
End Function

; A bar of w x h filled to fraction f.
Function UiBar(x#, y#, w#, h#, f#, r, g, b)
	If f < 0 Then f = 0
	If f > 1 Then f = 1
	UiRect x, y, w, h, 20, 20, 24, 0.8
	UiRect x + 2, y + 2, (w - 4) * f, h - 4, r, g, b, 1
	UiRect x + 2, y + 2, (w - 4) * f, (h - 4) / 3, 255, 255, 255, 0.25
End Function

; A window: a dark body, a title bar and a frame.
Function UiPanel(x#, y#, w#, h#, title$)
	UiRect x, y, w, h, 18, 16, 22, 0.85
	UiRect x, y, w, UiFontH * UiFontScale + 8, 70, 55, 35, 0.95
	UiText x + 8, y + 4, title$, 240, 220, 170, 1, 1, False
	UiFrame x, y, w, h, 140, 115, 70, 1
End Function
