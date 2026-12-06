; RPG segment 3, the city: a crowded medieval town. Houses in blocks between the streets, a market square full of stalls, and hundreds
; of walkers with skinned meshes: guards on patrol, buyers who walk from stall to stall and stop to buy, people walking the streets, and
; merchants behind their stalls. The player comes in through the gate, crosses the market, buys a helmet at a stall (a trade window in
; the UI) and walks into an alley to a sewer grate. A reverb on everything and an echo in the alley (BlitzLLVM; the original plays dry).

Const CI_STREET# = 30.0           ; streets every 30 units, from -CI_HALF to CI_HALF
Const CI_HALF# = 150.0
Const CI_LINES = 11
Global ci_camera, ci_step, ci_crowd, ci_echo, ci_grate
Global ci_tavern, ci_entities, ci_walkers, ci_guards, ci_bought, ci_turns, ci_stalls
Dim CityStallX#(63), CityStallZ#(63)
Dim CityBooth(2), CityProp(5)

Const CI_GUARD = 0, CI_BUYER = 1, CI_WANDER = 2, CI_MERCHANT = 3

Type CityPerson
	Field ent, role
	Field x#, z#, tx#, tz#, speed#
	Field wait, stall, waypoint, moving
End Type

; The nearest street line to v.
Function CityLine#(v#)
	Return -CI_HALF + Floor((v + CI_HALF) / CI_STREET + 0.5) * CI_STREET
End Function

Function CityInMarket(x#, z#)
	Return Abs(x) < CI_STREET And Abs(z) < CI_STREET
End Function

; The next crossing for someone walking the streets from x, z: one of the neighbouring crossings, inside the town.
Function CityNextCrossing(p.CityPerson)
	For tries = 1 To 4
		dir = JourneyRndInt(0, 3)
		tx# = CityLine(p\x) : tz# = CityLine(p\z)
		Select dir
			Case 0 : tx = tx + CI_STREET
			Case 1 : tx = tx - CI_STREET
			Case 2 : tz = tz + CI_STREET
			Case 3 : tz = tz - CI_STREET
		End Select
		If Abs(tx) <= CI_HALF - CI_STREET And Abs(tz) <= CI_HALF - CI_STREET Then
			p\tx = tx : p\tz = tz
			Return
		EndIf
	Next
	p\tx = 0 : p\tz = 0
End Function

; The guards walk the ring of streets around the market: waypoint 0 to 7.
Function CityGuardPoint(p.CityPerson)
	r# = CI_STREET * 2
	Select p\waypoint Mod 4
		Case 0 : p\tx = -r : p\tz = -r
		Case 1 : p\tx = r : p\tz = -r
		Case 2 : p\tx = r : p\tz = r
		Case 3 : p\tx = -r : p\tz = r
	End Select
End Function

Function CityHouse(x#, z#, w#, d#, plaster, roofs)
	; Every third house is the tavern (a model, about 5 x 5 x 10 units at this scale).
	If JourneyRndInt(0, 2) = 0 Then
		t = CopyEntity(ci_tavern)
		PositionEntity t, x, 0, z
		TurnEntity t, 0, JourneyRndInt(0, 3) * 90, 0
		ShowEntity t
		ci_entities = ci_entities + 1
		Return
	EndIf
	h# = BenchRnd(5, 9)
	base = JourneyBox(0, x, 0, z, w, h, d, 230, 220, 200)
	EntityTexture base, plaster
	beam = JourneyBox(base, 0, 0.1, 0, 1.01, 0.08, 1.01, 90, 60, 40)
	roof = CopyEntity(roofs)
	PositionEntity roof, x, h + 2, z
	ScaleEntity roof, w * 0.75, 2.5, d * 0.75
	ShowEntity roof
	ci_entities = ci_entities + 3
End Function

Function CityCreate()
	ci_camera = JourneyCamera(160, 175, 200, 400)
	JourneyFog ci_camera, 160, 175, 200, 120, 380
	JourneySun 50, 70
	AmbientLight 100, 95, 90
	JourneyListener ci_camera
	UiAttach ci_camera
	JourneyKeepFx JourneyReverb(0.5, 0.2)
	ci_echo = JourneyKeepFx(JourneyEcho(0.25, 0.35, 0))
	ci_step = JourneyLoadSound(JOURNEY_STEP$, False)
	ci_crowd = JourneyLoadSound(JOURNEY_STREAM$, True)

	ground = CreatePlane()
	cobble = JourneyTexture(TEX_ROCK, 128)
	ScaleTexture cobble, 4, 4
	EntityTexture ground, cobble
	plaster = JourneyTexture(TEX_BRICK, 128)
	wood = JourneyTexture(TEX_BARK, 64)
	ci_tavern = JourneyModel("tavern.glb", False)
	ScaleEntity ci_tavern, 0.55, 0.55, 0.55
	roofs = CreateCone(4)
	RotateMesh roofs, 0, 45, 0
	EntityColor roofs, 150, 60, 45
	HideEntity roofs

	; Houses: blocks between the streets, four houses each, but none on the market square and an alley in the block at the far side.
	ci_entities = 0
	For bz = 0 To CI_LINES - 2
		JourneyLoading "Building the town...", 0.1 + 0.4 * bz / (CI_LINES - 1)
		For bx = 0 To CI_LINES - 2
			cx# = -CI_HALF + (bx + 0.5) * CI_STREET : cz# = -CI_HALF + (bz + 0.5) * CI_STREET
			If CityInMarket(cx, cz) = False Then
				For q = 0 To 3
					If (bx = CI_LINES - 3 And bz = 6 And (q And 1) = 0) = False Then
						If JourneyScale >= 0.3 Or q < 2 Then CityHouse cx + ((q And 1) * 2 - 1) * 5.5, cz + ((q / 2) * 2 - 1) * 5.5, 9.5, 9.5, plaster, roofs
					EndIf
				Next
			EndIf
		Next
	Next

	; The market: stalls (three models) in two rings, facing the middle.

	CityBooth(0) = JourneyModel("booth_food2.glb", False)
	CityBooth(1) = JourneyModel("booth_wear.glb", False)
	CityBooth(2) = JourneyModel("booth_game.glb", False)
	ci_stalls = 0
	For ring = 0 To 1
		n = 8 + ring * 8
		For i = 0 To n - 1
			a# = i * 360.0 / n + ring * 11
			r# = 12 + ring * 12
			x# = Sin(a) * r : z# = Cos(a) * r
			stall = CopyEntity(CityBooth(JourneyRndInt(0, 2)))
			PositionEntity stall, x, 0, z
			RotateEntity stall, 0, 180 - a, 0
			ShowEntity stall
			ci_entities = ci_entities + 1
			; Where buyers stand: in front of the stall, towards the middle.
			CityStallX(ci_stalls) = Sin(a) * (r - 2) : CityStallZ(ci_stalls) = Cos(a) * (r - 2)
			ci_stalls = ci_stalls + 1
		Next
	Next
	crowd = CreatePivot()
	JourneyEmit ci_crowd, crowd

	; Props along the streets (models): barrels, tables, carts, lamps, sign posts, flags.
	JourneyLoading "Filling the streets...", 0.6

	CityProp(0) = JourneyModel("barrel.glb", False)
	CityProp(1) = JourneyModel("smallbarrel.glb", False)
	CityProp(2) = JourneyModel("table.glb", False)
	CityProp(3) = JourneyModel("cart.glb", False)
	CityProp(4) = JourneyModel("lamp.glb", False)
	CityProp(5) = JourneyModel("signpost.glb", False)
	props = Int(8000 * JourneyScale) + 20
	For i = 1 To props
		line# = -CI_HALF + JourneyRndInt(1, CI_LINES - 2) * CI_STREET + BenchRnd(-3.6, 3.6) * (JourneyRndInt(0, 1) * 2 - 1)
		along# = BenchRnd(-CI_HALF + 5, CI_HALF - 5)
		If JourneyRndInt(0, 1) Then x# = line : z# = along Else x# = along : z# = line
		If CityInMarket(x, z) = False Then
			k = JourneyRndInt(0, 11)
			If k > 5 Then k = k Mod 3
			e = CopyEntity(CityProp(k))
			PositionEntity e, x, 0, z
			TurnEntity e, 0, BenchRnd(0, 360), 0
			ShowEntity e
			ci_entities = ci_entities + 1
		EndIf
	Next

	; The grate in the alley.
	metal = JourneyTexture(TEX_METAL, 32)
	ci_grate = CreatePivot()
	PositionEntity ci_grate, CI_HALF - 2 * CI_STREET + 3, 0.02, -CI_HALF + 6.5 * CI_STREET
	g = JourneyBox(ci_grate, 0, 0, 0, 1.6, 0.06, 1.6, 90, 90, 100) : EntityTexture g, metal
	JourneyBox 0, EntityX(ci_grate), -0.6, EntityZ(ci_grate), 1.5, 0.6, 1.5, 5, 5, 5

	; People.
	JourneyLoading "Waking the townsfolk...", 0.8
	walker = JourneyWalker()
	ci_walkers = Int(1200 * JourneyScale) + 12
	ci_guards = 0
	For i = 1 To ci_walkers
		p.CityPerson = New CityPerson
		p\ent = CopyEntity(walker)
		ShowEntity p\ent
		k = i Mod 10
		If k = 0 Then
			p\role = CI_GUARD : ci_guards = ci_guards + 1
			JourneyTint p\ent, 80, 80, 110
			spear = CreateCylinder(4, True, p\ent) : ScaleEntity spear, 0.03, 1.2, 0.03 : PositionEntity spear, 0.45, 1.3, 0.2
			p\waypoint = JourneyRndInt(0, 3)
			CityGuardPoint p
			p\x = p\tx + BenchRnd(-5, 5) : p\z = p\tz + BenchRnd(-5, 5)
			p\speed = 0.07
		ElseIf k <= 6 Then
			p\role = CI_BUYER
			JourneyTint p\ent, JourneyRndInt(100, 255), JourneyRndInt(80, 220), JourneyRndInt(60, 200)
			p\stall = JourneyRndInt(0, ci_stalls - 1)
			p\x = BenchRnd(-28, 28) : p\z = BenchRnd(-28, 28)
			p\tx = CityStallX(p\stall) : p\tz = CityStallZ(p\stall)
			p\speed = BenchRnd(0.04, 0.07)
		Else
			p\role = CI_WANDER
			JourneyTint p\ent, JourneyRndInt(100, 255), JourneyRndInt(80, 220), JourneyRndInt(60, 200)
			p\x = CityLine(BenchRnd(-CI_HALF + CI_STREET, CI_HALF - CI_STREET)) : p\z = BenchRnd(-CI_HALF + CI_STREET, CI_HALF - CI_STREET)
			CityNextCrossing p
			p\speed = BenchRnd(0.05, 0.08)
		EndIf
		p\moving = -1
		SetAnimTime p\ent, BenchRnd(0, JourneyWalkFrames)
	Next
	; Merchants behind the stalls.
	For i = 0 To ci_stalls - 1
		p.CityPerson = New CityPerson
		p\ent = CopyEntity(walker)
		ShowEntity p\ent
		p\role = CI_MERCHANT
		JourneyTint p\ent, 200, 170, 120
		p\x = CityStallX(i) * 1.25 : p\z = CityStallZ(i) * 1.25
		PositionEntity p\ent, p\x, 0, p\z
		JourneyFace p\ent, -p\x, -p\z, 0
		Animate p\ent, 1, 0.1
	Next

	; The script: through the gate, across the market, to a stall, into the alley, to the grate.
	PathClear()
	PathKey 0.00, -CI_HALF + 2, 1.7, 0, -90, 0
	PathKey 0.15, -CI_HALF + 60, 1.7, 0, -90, 0
	PathKey 0.28, -32, 1.7, 0, -100, 0
	PathKey 0.36, -18, 1.7, -8, -150, 5
	PathLook 0.40, CityStallX(1) * 0.8, 1.7, CityStallZ(1) * 0.8, CityStallX(1) * 1.2, 1.0, CityStallZ(1) * 1.2
	PathLook 0.52, CityStallX(1) * 0.8, 1.7, CityStallZ(1) * 0.8, CityStallX(1) * 1.2, 1.0, CityStallZ(1) * 1.2
	PathKey 0.60, 10, 1.7, CI_STREET, -90, 0
	PathKey 0.74, CI_HALF - 2 * CI_STREET - 1, 1.7, CI_STREET, -90, 0
	PathKey 0.80, CI_HALF - 2 * CI_STREET + 1, 1.7, CI_STREET + 6, 0, 0
	PathLook 0.90, EntityX(ci_grate) - 0.3, 1.7, EntityZ(ci_grate) + 2.2, EntityX(ci_grate), 0, EntityZ(ci_grate)
	PathLook 1.00, EntityX(ci_grate) - 0.3, 1.7, EntityZ(ci_grate) + 2.2, EntityX(ci_grate), 0, EntityZ(ci_grate)
	ci_bought = 0 : ci_turns = 0
	GameQuestAdd "Under the Town", "Find a way into the sewers"
End Function

Function CityUpdate(frame, u#)
	EventStep u
	PathApply ci_camera, u
	If PathSpeed > 0.01 Then JourneyStep ci_step, ci_camera, True
	cx# = EntityX(ci_camera) : cz# = EntityZ(ci_camera)
	GameMapBegin cx, cz, EntityYaw(ci_camera), 50

	n = 0
	For p.CityPerson = Each CityPerson
		If p\role <> CI_MERCHANT Then
			moving = True
			If p\wait > 0 Then
				; Standing at a stall, buying.
				p\wait = p\wait - 1
				moving = False
				If p\wait = 0 Then
					ci_bought = ci_bought + 1
					p\stall = (p\stall + JourneyRndInt(1, ci_stalls - 1)) Mod ci_stalls
					p\tx = CityStallX(p\stall) : p\tz = CityStallZ(p\stall)
				EndIf
			Else
				dx# = p\tx - p\x : dz# = p\tz - p\z
				d# = Sqr(dx * dx + dz * dz)
				If d < 0.3 Then
					Select p\role
						Case CI_GUARD : p\waypoint = p\waypoint + 1 : CityGuardPoint p
						Case CI_BUYER : p\wait = JourneyRndInt(60, 240)
						Case CI_WANDER : CityNextCrossing p
					End Select
					ci_turns = ci_turns + 1
				Else
					p\x = p\x + dx / d * p\speed : p\z = p\z + dz / d * p\speed
					JourneyFace p\ent, dx, dz, 0
				EndIf
			EndIf
			; Walking or standing: the animation is started or stopped only when that changes.
			If moving <> p\moving Then
				If moving Then Animate p\ent, 1, JourneyWalkSpeed(p\speed) Else Animate p\ent, 1, 0.05
				p\moving = moving
			EndIf
			PositionEntity p\ent, p\x, 0, p\z
			If ((frame + n) And 15) = 0 And moving Then
				dx# = p\x - cx : dz# = p\z - cz
				If dx * dx + dz * dz < 30 * 30 Then JourneyStep ci_step, p\ent, False
			EndIf
			If p\role = CI_GUARD Then GameMapDot p\x, p\z, $6060FF Else GameMapDot p\x, p\z, $C0C0C0
		EndIf
		n = n + 1
	Next
	UpdateWorld

	; Buying a helmet: the trade window of the merchant (drawn after the HUD).
	If Event(0.48) Then
		PlayerGold = PlayerGold - 60
		GameGive ITEM_HELMET, 1
		slot = GameFind(ITEM_HELMET)
		If slot >= 0 Then GameEquip slot
		GameXp 20
	EndIf
	; The alley: an echo comes in.
	If Event(0.78) Then JourneyEffectParam ci_echo, 1, 0.45, 1500
	If Event(0.92) Then GameQuestUpdate "Under the Town", "Climb down the grate", False
	If Between(0.93, 1.01) Then RotateEntity ci_grate, 0, 0, Blend(0.93, 0.98) * 100
	JourneyAudioUpdate ci_camera
	GameHud ci_camera, frame
	If Between(0.42, 0.51) Then CityTradeWindow UiH / 720.0, Blend(0.43, 0.48)
End Function

; The merchant's window: what the stall sells, with prices, the cursor moving to the helmet.
Function CityTradeWindow(k#, t#)
	If k < 0.5 Then k = 0.5
	w# = 520 * k : h# = 360 * k
	x# = (UiW - w) / 2 : y# = (UiH - h) / 2
	UiPanel x, y, w, h, "Merchant - Arms and Armour"
	For i = 0 To 7
		item = ITEM_SWORD + i
		ry# = y + 40 * k + i * 38 * k
		If i = 3 Then UiRect x + 8, ry - 2, w - 16, 36 * k, 80, 70, 40, 0.8
		UiIcon x + 12, ry, 32 * k, ItemIcon(item), 255, 255, 255, 1
		UiText x + 56 * k, ry + 6 * k, ItemName(item), 230, 230, 220, 1, k, False
		UiText x + w - 90 * k, ry + 6 * k, ItemValue(item) + " g", 230, 200, 80, 1, k, False
	Next
	UiText x + 12, y + h - 28 * k, "Your gold: " + PlayerGold, 230, 200, 80, 1, k, False
	cxp# = UiW / 2 + (x + w - 60 * k - UiW / 2) * t : cyp# = UiH / 2 + (y + 40 * k + 3 * 38 * k + 14 * k - UiH / 2) * t
	UiRect cxp, cyp, 4, 14, 255, 255, 255, 1
	UiRect cxp, cyp, 10, 4, 255, 255, 255, 1
End Function

Function CityResult$()
	Return " entities=" + ci_entities + " stalls=" + ci_stalls + " walkers=" + ci_walkers + " guards=" + ci_guards + " bought=" + ci_bought + " turns=" + ci_turns + " sounds=" + JourneySoundsPlayed + GameResult$()
End Function

Function CityFree()
	Delete Each CityPerson
End Function
