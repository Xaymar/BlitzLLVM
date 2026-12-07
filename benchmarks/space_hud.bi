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
	UiRect x - s, y - s, s * 0.6, 2, r, g, b, 0.9 : UiRect x - s, y - s, 2, s * 0.6, r, g, b, 0.9
	UiRect x + s * 0.4, y - s, s * 0.6, 2, r, g, b, 0.9 : UiRect x + s - 2, y - s, 2, s * 0.6, r, g, b, 0.9
	UiRect x - s, y + s - 2, s * 0.6, 2, r, g, b, 0.9 : UiRect x - s, y + s * 0.4, 2, s * 0.6, r, g, b, 0.9
	UiRect x + s * 0.4, y + s - 2, s * 0.6, 2, r, g, b, 0.9 : UiRect x + s - 2, y + s * 0.4, 2, s * 0.6, r, g, b, 0.9
	UiText x + s + 4, y - s, Int(d) + " m", r, g, b, 0.9, k * 0.7, False
	hud_brackets = hud_brackets + 1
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
		UiPanel 16 * k, 16 * k, 360 * k, 120 * k, "Galaxy Map"
		UiText 28 * k, 48 * k, "Route: 6 jumps to Kepler's Rest", 220, 230, 255, map, k, False
		UiText 28 * k, 70 * k, "Stars simulated: " + ga_stars, 180, 190, 210, map, k * 0.85, False
		UiBar 28 * k, 96 * k, 330 * k, 14 * k, EventTo, 120, 200, 255
	EndIf

	; Hull, shields, energy, experience at the bottom left.
	UiPanel 12 * k, h - 132 * k, 340 * k, 120 * k, "Level " + PlayerLevel + "   Credits " + PlayerGold
	UiText 22 * k, h - 100 * k, "HULL", 200, 200, 200, 1, k * 0.8, False
	UiBar 80 * k, h - 100 * k, 260 * k, 14 * k, PlayerHp / PlayerHpMax, 210, 90, 60
	UiText 22 * k, h - 80 * k, "SHLD", 200, 200, 200, 1, k * 0.8, False
	UiBar 80 * k, h - 80 * k, 260 * k, 14 * k, PlayerMp / PlayerMpMax, 80, 160, 255
	UiText 22 * k, h - 60 * k, "ENRG", 200, 200, 200, 1, k * 0.8, False
	UiBar 80 * k, h - 60 * k, 260 * k, 14 * k, SpEnergy / 100, 230, 210, 80
	lo = PlayerXpNext(PlayerLevel - 1) : hi = PlayerXpNext(PlayerLevel)
	If PlayerLevel = 1 Then lo = 0
	UiBar 22 * k, h - 38 * k, 318 * k, 8 * k, Float(PlayerXp - lo) / (hi - lo), 170, 120, 255

	; Speed, height and heat in the middle at the bottom.
	UiPanel w / 2 - 150 * k, h - 92 * k, 300 * k, 80 * k, "Flight"
	UiText w / 2 - 136 * k, h - 64 * k, "SPD " + Int(SpSpeed * 60) + " m/s", 220, 240, 255, 1, k, False
	If SpAltitude > 0 Then UiText w / 2 + 10 * k, h - 64 * k, "ALT " + Int(SpAltitude) + " m", 220, 240, 255, 1, k, False
	If SpHeat > 0.01 Then UiBar w / 2 - 136 * k, h - 38 * k, 272 * k, 10 * k, SpHeat, 255, 120, 40

	; The radar at the top right: contacts around the ship, turned with it, with a line for how far above or below they are.
	If map <= 0 Then
		m# = 180 * k
		mx# = w - m - 16 * k : my# = 16 * k
		UiPanel mx, my, m, m + 22 * k, "Radar"
		cx# = mx + m / 2 : cy# = my + 22 * k + m / 2
		UiClip mx + 2, my + 22 * k, m - 4, m - 2
		range# = 3000
		For i = 0 To hud_contacts - 1
			TFormVector HudCX(i), HudCY(i), HudCZ(i), 0, sp_ship
			rx# = TFormedX() / range * m / 2 : rz# = TFormedZ() / range * m / 2 : ry# = TFormedY() / range * m / 2
			c = HudCC(i)
			UiRect cx + rx - 2, cy - rz - 2, 4, 4, (c Shr 16) And 255, (c Shr 8) And 255, c And 255, 1
			If Abs(ry) > 2 Then UiRect cx + rx, cy - rz - ry * (ry > 0), 1, Abs(ry), (c Shr 16) And 255, (c Shr 8) And 255, c And 255, 0.5
		Next
		UiNoClip()
		UiRect cx - 3, cy - 3, 7, 7, 255, 255, 255, 1
		hud_contacts = 0
	EndIf

	; Missions under the radar.
	y# = 16 * k + 180 * k + 36 * k
	For q.GameQuest = Each GameQuest
		If q\done Then c = 120 Else c = 255
		UiText w - 196 * k, y, q\title, c * 0.6, c * 0.85, c, 1, k, False
		UiText w - 188 * k, y + 18 * k, q\objective, c * 0.8, c * 0.8, c * 0.8, 1, k * 0.85, False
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
		UiRect w / 2 - 220 * k, h / 4, 440 * k, 60 * k, 10, 20, 40, a * 0.8
		UiText w / 2, h / 4 + 12 * k, "RANK UP!", 140, 200, 255, a, k * 2.2, True
	EndIf

	; The sight in the middle.
	UiFrame w / 2 - 12 * k, h / 2 - 12 * k, 24 * k, 24 * k, 140, 220, 255, 0.6
	UiRect w / 2 - 1, h / 2 - 1, 3, 3, 140, 220, 255, 0.9

	If GameInventoryOpen Then GameInventory k
End Function
