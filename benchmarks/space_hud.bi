; The cockpit HUD and the game of the space journey, built every frame through journey_ui.bi from the state of journey_game.bi: hull
; and shields (the health and mana of the game), energy, credits, level and experience, speed and height, a radar of what is around,
; brackets around the nearest enemies with their distance, missions, messages, floating numbers, the cargo hold (the inventory) and,
; in the first segment, the galaxy map with the route.

Global ITEM_LASER, ITEM_PLATING, ITEM_REPAIR, ITEM_CELL, ITEM_ORE, ITEM_PLATINUM, ITEM_DATA, ITEM_SHIELDGEN, ITEM_MISSILE
Global SpEnergy#, SpHeat#, SpAltitude#
Global hud_brackets, hud_contacts

Const HUD_MAXCONTACTS = 256
Dim HudCX#(HUD_MAXCONTACTS - 1), HudCY#(HUD_MAXCONTACTS - 1), HudCZ#(HUD_MAXCONTACTS - 1), HudCC(HUD_MAXCONTACTS - 1)

Function SpaceItems()
	ItemCount = 0
	ITEM_LASER = ItemDefine("Pulse Laser", ITEM_WEAPON, 1, 400, 12, SLOT_WEAPON, 2)
	ITEM_PLATING = ItemDefine("Hull Plating", ITEM_ARMOUR, 3, 300, 10, SLOT_BODY, 8)
	ITEM_SHIELDGEN = ItemDefine("Shield Booster", ITEM_ARMOUR, 2, 500, 6, SLOT_SHIELD, 3)
	ITEM_REPAIR = ItemDefine("Repair Kit", ITEM_POTION, 0, 60, 40, -1, 1)
	ITEM_CELL = ItemDefine("Energy Cell", ITEM_POTION, 16, 40, 30, -1, 0.5)
	ITEM_ORE = ItemDefine("Iron Ore", ITEM_MISC, 15, 8, 0, -1, 2)
	ITEM_PLATINUM = ItemDefine("Platinum", ITEM_MISC, 24, 90, 0, -1, 1)
	ITEM_DATA = ItemDefine("Data Core", ITEM_MISC, 7, 150, 0, -1, 0.2)
	ITEM_MISSILE = ItemDefine("Missile", ITEM_WEAPON, 9, 30, 20, -1, 1)
	ITEM_COIN = ItemDefine("Credit Chip", ITEM_MISC, 5, 1, 0, -1, 0.01)
	SpEnergy = 100 : SpHeat = 0
End Function

; Contacts for the radar: every frame the segment adds what is near (relative to the ship).
Function HudContact(x#, y#, z#, c)
	If hud_contacts >= HUD_MAXCONTACTS Then Return
	HudCX(hud_contacts) = x : HudCY(hud_contacts) = y : HudCZ(hud_contacts) = z : HudCC(hud_contacts) = c
	hud_contacts = hud_contacts + 1
End Function

; Brackets around an entity on the screen, with its distance; r, g, b its colour.
Function HudBracket(ent, r, g, b, k#)
	CameraProject sp_cam, EntityX(ent, True), EntityY(ent, True), EntityZ(ent, True)
	If ProjectedZ() <= 0 Then Return
	x# = ProjectedX() : y# = ProjectedY()
	If x < 0 Or y < 0 Or x > UiW Or y > UiH Then Return
	d# = EntityDistance(ent, sp_ship)
	s# = 14 * k
	HudCorners x - s, y - s, s * 2, s * 2, s * 0.6, r, g, b, 0.9
	UiText x + s + 4, y - s, Int(d) + " m", r, g, b, 0.9, k * 0.7, False
	UiText x + s + 4, y - s + 12 * k, "HOSTILE", r, g, b, 0.6, k * 0.55, False
	hud_brackets = hud_brackets + 1
End Function

; The holographic look: a faint glass pane with only its corners drawn, a title in small caps above it.
Function HudGlass(x#, y#, w#, h#, title$, k#)
	UiRect x, y, w, h, 4, 14, 20, 0.45
	HudCorners x, y, w, h, 10 * k, 120, 220, 255, 0.85
	; Scan lines across the pane.
	For i = 1 To Int(h / (6 * k))
		UiRect x + 2, y + i * 6 * k, w - 4, 1, 120, 220, 255, 0.05
	Next
	If title$ <> "" Then UiText x + 8 * k, y - 16 * k, Upper$(title$), 120, 220, 255, 0.9, k * 0.75, False
End Function

; Corners only: four L shapes of length l.
Function HudCorners(x#, y#, w#, h#, l#, r, g, b, a#)
	UiRect x, y, l, 1.5, r, g, b, a : UiRect x, y, 1.5, l, r, g, b, a
	UiRect x + w - l, y, l, 1.5, r, g, b, a : UiRect x + w - 1.5, y, 1.5, l, r, g, b, a
	UiRect x, y + h - 1.5, l, 1.5, r, g, b, a : UiRect x, y + h - l, 1.5, l, r, g, b, a
	UiRect x + w - l, y + h - 1.5, l, 1.5, r, g, b, a : UiRect x + w - 1.5, y + h - l, 1.5, l, r, g, b, a
End Function

; A bar of cells, lit up to fraction f, with its label before and its value in per cent after it.
Function HudCells(x#, y#, w#, h#, f#, label$, r, g, b, k#)
	If f < 0 Then f = 0
	If f > 1 Then f = 1
	UiText x, y - 1, label$, r, g, b, 0.9, k * 0.7, False
	lw# = UiTextWidth("ENRG", k * 0.7) + 8 * k
	x = x + lw : w = w - lw - UiTextWidth("100%", k * 0.7) - 12 * k
	n = 24
	cw# = w / n
	For i = 0 To n - 1
		If (i + 0.5) / n <= f Then
			UiRect x + i * cw, y, cw - 2, h, r, g, b, 0.85
		Else
			UiRect x + i * cw, y, cw - 2, h, r, g, b, 0.15
		EndIf
	Next
	UiText x + w + 8 * k, y - 1, Right$("00" + Int(f * 100), 3) + "%", r, g, b, 0.9, k * 0.7, False
End Function

; A tape of numbers scrolling past a marker (speed on the left, height on the right), the value in a box at the marker.
Function HudTape(x#, y#, h#, value#, stp#, unit$, right, k#)
	UiRect x, y, 1.5, h, 120, 220, 255, 0.6
	base# = Floor(value / stp) * stp
	For i = -5 To 5
		v# = base + i * stp
		ty# = y + h / 2 - (v - value) / stp * (h / 10)
		If ty > y And ty < y + h And v >= 0 And Abs(ty - y - h / 2) > 12 * k Then
			If right Then
				UiRect x, ty, 8 * k, 1.5, 120, 220, 255, 0.7
				UiText x + 12 * k, ty - 6 * k, Int(v), 120, 220, 255, 0.6, k * 0.6, False
			Else
				UiRect x - 8 * k, ty, 8 * k, 1.5, 120, 220, 255, 0.7
				UiText x - 12 * k - UiTextWidth(Int(v), k * 0.6), ty - 6 * k, Int(v), 120, 220, 255, 0.6, k * 0.6, False
			EndIf
		EndIf
	Next
	t$ = Int(value) + " " + unit$
	tw# = UiTextWidth(t$, k * 0.8) + 12 * k
	If right Then bx# = x + 4 * k Else bx# = x - 4 * k - tw
	UiRect bx, y + h / 2 - 9 * k, tw, 18 * k, 10, 30, 45, 0.6
	HudCorners bx, y + h / 2 - 9 * k, tw, 18 * k, 5 * k, 160, 240, 255, 1
	UiText bx + 6 * k, y + h / 2 - 7 * k, t$, 200, 245, 255, 1, k * 0.8, False
End Function

; The HUD of one frame; map# shows the galaxy map (segment 1) as much as it is above 0.
Function SpaceHud(frame, map#)
	PlayerRecalc()
	UiBegin()
	w# = UiW : h# = UiH
	k# = h / 720.0
	If k < 0.5 Then k = 0.5

	If map > 0 Then
		GaMapUi k, map
		HudGlass 16 * k, 32 * k, 360 * k, 92 * k, "Galaxy map", k
		UiText 28 * k, 44 * k, "ROUTE  6 JUMPS  KEPLER'S REST", 160, 230, 255, map, k * 0.85, False
		UiText 28 * k, 64 * k, "STARS SIMULATED " + ga_stars + "   BODIES " + ga_bodies, 120, 200, 230, map, k * 0.7, False
		HudCells 28 * k, 92 * k, 330 * k, 10 * k, EventTo, "PLOT", 120, 220, 255, k
	EndIf

	; Hull, shields, energy, experience at the bottom left.
	HudGlass 12 * k, h - 132 * k, 360 * k, 118 * k, "Pilot  rank " + PlayerLevel + "  /  " + PlayerGold + " cr", k
	HudCells 24 * k, h - 118 * k, 336 * k, 10 * k, PlayerHp / PlayerHpMax, "HULL", 255, 120, 80, k
	HudCells 24 * k, h - 98 * k, 336 * k, 10 * k, PlayerMp / PlayerMpMax, "SHLD", 90, 190, 255, k
	HudCells 24 * k, h - 78 * k, 336 * k, 10 * k, SpEnergy / 100, "ENRG", 255, 220, 90, k
	lo = PlayerXpNext(PlayerLevel - 1) : hi = PlayerXpNext(PlayerLevel)
	If PlayerLevel = 1 Then lo = 0
	HudCells 24 * k, h - 58 * k, 336 * k, 6 * k, Float(PlayerXp - lo) / (hi - lo), "XP", 190, 140, 255, k
	UiText 24 * k, h - 42 * k, "XP " + PlayerXp + " / " + hi + "   HEAT " + Int(SpHeat * 100) + "%", 120, 200, 230, 0.8, k * 0.65, False

	; Speed and height on tapes left and right of the middle; numbers of the flight under the sight.
	HudTape w / 2 - 260 * k, h / 2 - 110 * k, 220 * k, SpSpeed * 60, 50, "m/s", False, k
	If SpAltitude > 0 Then HudTape w / 2 + 260 * k, h / 2 - 110 * k, 220 * k, SpAltitude, 100, "m", True, k
	TFormVector 0, 0, 1, sp_ship, 0
	hdg# = ATan2(TFormedX(), TFormedZ()) : If hdg < 0 Then hdg = hdg + 360
	UiText w / 2, 14 * k, "HDG " + Right$("00" + Int(hdg), 3) + "   PIT " + Int(EntityPitch(sp_ship, True)) + "   ROLL " + Int(EntityRoll(sp_ship, True)), 120, 220, 255, 0.8, k * 0.7, True
	UiText w / 2, 30 * k, "FRAME " + frame + "   CONTACTS " + hud_contacts + "   TGT " + hud_brackets, 120, 200, 230, 0.6, k * 0.6, True
	If SpHeat > 0.01 Then HudCells w / 2 - 170 * k, h - 40 * k, 340 * k, 10 * k, SpHeat, "HEAT", 255, 140, 60, k

	; The radar at the top right: contacts around the ship, turned with it, with a line for how far above or below they are.
	If map <= 0 Then
		m# = 180 * k
		mx# = w - m - 16 * k : my# = 32 * k
		HudGlass mx, my, m, m, "Radar  3 km", k
		cx# = mx + m / 2 : cy# = my + m / 2
		For i = 1 To 3
			rr# = m / 2 * i / 3
			For j = 0 To 31
				UiRect cx + Cos(j * 11.25) * rr, cy + Sin(j * 11.25) * rr, 1.5, 1.5, 120, 220, 255, 0.35
			Next
		Next
		UiRect cx, my + 4, 1, m - 8, 120, 220, 255, 0.15 : UiRect mx + 4, cy, m - 8, 1, 120, 220, 255, 0.15
		UiClip mx + 2, my + 2, m - 4, m - 4
		range# = 3000
		For i = 0 To hud_contacts - 1
			TFormVector HudCX(i), HudCY(i), HudCZ(i), 0, sp_ship
			rx# = TFormedX() / range * m / 2 : rz# = TFormedZ() / range * m / 2 : ry# = TFormedY() / range * m / 2
			c = HudCC(i)
			UiRect cx + rx - 2, cy - rz - 2, 4, 4, (c Shr 16) And 255, (c Shr 8) And 255, c And 255, 1
			If Abs(ry) > 2 Then UiRect cx + rx, cy - rz - ry * (ry > 0), 1, Abs(ry), (c Shr 16) And 255, (c Shr 8) And 255, c And 255, 0.5
		Next
		UiNoClip()
		HudCorners cx - 4, cy - 4, 8, 8, 3, 255, 255, 255, 1
		hud_contacts = 0
	EndIf

	; Missions under the radar.
	y# = 32 * k + 180 * k + 20 * k
	For q.GameQuest = Each GameQuest
		If q\done Then c = 120 Else c = 255
		UiText w - 16 * k - UiTextWidth(Upper$(q\title), k * 0.7), y, Upper$(q\title), c * 0.45, c * 0.85, c, 1, k * 0.7, False
		UiText w - 16 * k - UiTextWidth(q\objective, k * 0.65), y + 15 * k, q\objective, c * 0.7, c * 0.8, c * 0.85, 1, k * 0.65, False
		y = y + 40 * k
	Next

	; Messages on the left, newest at the bottom, fading.
	y# = h - 160 * k
	n.GameNote = Last GameNote
	While n <> Null
		prev.GameNote = Before n
		n\life = n\life - 1
		If n\life <= 0 Then
			Delete n
		Else
			a# = n\life / 60.0
			If a > 1 Then a = 1
			UiText 16 * k, y - 18 * k, n\text, n\r, n\g, n\b, a, k, False
			y = y - 20 * k
		EndIf
		n = prev
	Wend

	; Floating numbers over the world or rising from the middle.
	For f.GameFloat = Each GameFloat
		f\life = f\life - 1
		If f\life <= 0 Then
			Delete f
		Else
			If f\world Then
				CameraProject sp_cam, f\x, f\y, f\z
				If ProjectedZ() > 0 Then UiText ProjectedX(), ProjectedY() - (90 - f\life) * k * 0.5, f\text, f\r, f\g, f\b, f\life / 60.0, k * 1.2, True
			Else
				UiText w / 2, h / 2 - 60 * k - (90 - f\life) * k, f\text, f\r, f\g, f\b, f\life / 90.0, k * 1.3, True
			EndIf
		EndIf
	Next

	If GameLevelUp > 0 Then
		GameLevelUp = GameLevelUp - 1
		a# = GameLevelUp / 60.0
		If a > 1 Then a = 1
		UiRect w / 2 - 220 * k, h / 4, 440 * k, 60 * k, 20, 60, 80, a * 0.3
		HudCorners w / 2 - 220 * k, h / 4, 440 * k, 60 * k, 14 * k, 120, 220, 255, a
		UiText w / 2, h / 4 + 12 * k, "RANK UP", 140, 220, 255, a, k * 2.2, True
	EndIf

	; The sight in the middle.
	HudCorners w / 2 - 14 * k, h / 2 - 14 * k, 28 * k, 28 * k, 6 * k, 140, 220, 255, 0.7
	UiRect w / 2 - 40 * k, h / 2, 18 * k, 1.5, 140, 220, 255, 0.6 : UiRect w / 2 + 22 * k, h / 2, 18 * k, 1.5, 140, 220, 255, 0.6
	UiRect w / 2 - 1, h / 2 - 1, 3, 3, 140, 220, 255, 0.9

	If GameInventoryOpen Then GameInventory k
End Function
