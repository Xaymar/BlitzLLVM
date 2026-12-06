; RPG segment 1, the hut: a furnished room lit by a fire and candles. The player gets up from the bed, takes potions, coins, a key and
; a mushroom from the table and the shelf (CameraPick shows what is aimed at, LinePick takes it), opens a chest, equips the armour in
; it through the inventory window, and walks out of the door. The HUD, the sword in hand and the inventory are the single-surface UI.

Global hut_camera
Global hut_fireps.JourneyPs, hut_firelight, hut_lid, hut_door, hut_sword, hut_step
Global hut_picks, hut_aims, hut_hits, hut_props
Dim HutItem(7), HutItemKind(7), HutTaken(7)

; An item on the table or the shelf that can be picked up: a small shape that picks as a box.
Function HutPickable(index, kind, x#, y#, z#)
	Select ItemIcon(kind) Mod 16
		Case 0 : e = CreateCylinder(8) : ScaleEntity e, 0.06, 0.1, 0.06 : EntityColor e, 200, 40, 50
		Case 5 : e = CreateCylinder(10) : ScaleEntity e, 0.12, 0.02, 0.12 : EntityColor e, 230, 190, 40
		Case 6 : e = CreateCube() : ScaleEntity e, 0.1, 0.02, 0.03 : EntityColor e, 210, 180, 80
		Default : e = CreateSphere(8) : ScaleEntity e, 0.08, 0.06, 0.08 : EntityColor e, 200, 60, 50
	End Select
	PositionEntity e, x, y, z
	EntityPickMode e, 1
	EntityRadius e, 0.15
	NameEntity e, index
	HutItem(index) = e : HutItemKind(index) = kind : HutTaken(index) = False
End Function

; Takes the item that the camera aims at: a LinePick of 3 units along the view. Returns True if one was taken.
Function HutTake()
	TFormVector 0, 0, 3, hut_camera, 0
	hit = LinePick(EntityX(hut_camera, True), EntityY(hut_camera, True), EntityZ(hut_camera, True), TFormedX(), TFormedY(), TFormedZ())
	hut_picks = hut_picks + 1
	If hit = 0 Then Return False
	If EntityName(hit) = "" Then Return False
	i = Int(EntityName(hit))
	If HutItem(i) <> hit Then Return False
	If HutItemKind(i) = ITEM_COIN Then GameGive ITEM_COIN, 15 Else GameGive HutItemKind(i), 1
	GameFloatWorld "+" + ItemName(HutItemKind(i)), PickedX(), PickedY(), PickedZ(), 255, 230, 160
	GameXp 10
	EntityPickMode hit, 0
	HideEntity hit
	HutTaken(i) = True
	hut_hits = hut_hits + 1
	Return True
End Function

Function HutCreate()
	hut_camera = JourneyCamera(0, 0, 0, 60)
	JourneyListener hut_camera
	AmbientLight 35, 30, 30
	JourneyKeepFx JourneyReverb(0.25, 0.25)
	UiAttach hut_camera
	JourneyLoading "Loading the hut...", 0.3
	planks = JourneyTexture(TEX_BARK, 128)
	ScaleTexture planks, 0.5, 2
	stone = JourneyTexture(TEX_ROCK, 64)
	metal = JourneyTexture(TEX_METAL, 32)

	; The room: 10 x 8, 3.2 high, a door in the wall at z = -4.
	floor = JourneyBox(0, 0, -0.1, 0, 10, 0.1, 8, 150, 110, 80) : EntityTexture floor, planks
	ceiling = JourneyBox(0, 0, 3.2, 0, 10, 0.1, 8, 110, 80, 60) : EntityTexture ceiling, planks
	For i = 0 To 4
		beam = JourneyBox(0, -4 + i * 2, 2.9, 0, 0.25, 0.3, 8, 90, 60, 40) : EntityTexture beam, planks
	Next
	w = JourneyBox(0, -5, 0, 0, 0.2, 3.2, 8, 160, 120, 90) : EntityTexture w, planks
	w = JourneyBox(0, 5, 0, 0, 0.2, 3.2, 8, 160, 120, 90) : EntityTexture w, planks
	w = JourneyBox(0, 0, 0, 4, 10, 3.2, 0.2, 160, 120, 90) : EntityTexture w, planks
	w = JourneyBox(0, -3, 0, -4, 4, 3.2, 0.2, 160, 120, 90) : EntityTexture w, planks
	w = JourneyBox(0, 3, 0, -4, 4, 3.2, 0.2, 160, 120, 90) : EntityTexture w, planks
	w = JourneyBox(0, 0, 2.2, -4, 2, 1.0, 0.2, 160, 120, 90) : EntityTexture w, planks
	; The door, turning on its hinge at x = -1.
	hinge = CreatePivot()
	PositionEntity hinge, -1, 0, -4
	hut_door = hinge
	d = JourneyBox(hinge, 1, 0, 0, 2, 2.2, 0.1, 120, 80, 50) : EntityTexture d, planks
	JourneyBox d, 0.8, -0.05, -0.8, 0.1, 0.1, 0.2, 60, 60, 60

	; The bed along the wall at x = -5.
	JourneyBox 0, -3.8, 0, 2.6, 2.2, 0.45, 1.2, 110, 70, 45
	JourneyBox 0, -3.8, 0.45, 2.6, 2.1, 0.15, 1.1, 210, 200, 180
	JourneyBox 0, -4.6, 0.6, 2.6, 0.4, 0.12, 0.8, 240, 240, 235
	JourneyBox 0, -3.5, 0.6, 2.6, 1.3, 0.05, 1.12, 140, 40, 40
	; The table and chairs in the middle.
	top = JourneyBox(0, 1, 0.8, 0.6, 1.8, 0.08, 1.1, 150, 100, 60) : EntityTexture top, planks
	For i = 0 To 3
		JourneyBox 0, 1 + ((i And 1) * 2 - 1) * 0.8, 0, 0.6 + ((i / 2) * 2 - 1) * 0.45, 0.08, 0.8, 0.08, 120, 80, 50
	Next
	For i = 0 To 1
		cx# = 1 + (i * 2 - 1) * 1.3
		JourneyBox 0, cx, 0.45, 0.6, 0.5, 0.06, 0.5, 130, 90, 55
		JourneyBox 0, cx + (i * 2 - 1) * 0.22, 0.45, 0.6, 0.06, 0.6, 0.5, 130, 90, 55
	Next
	; The shelf on the wall at x = 5, with books and bottles.
	For s = 0 To 3
		board = JourneyBox(0, 4.7, 0.5 + s * 0.6, 2.4, 0.5, 0.05, 2.4, 140, 95, 60) : EntityTexture board, planks
	Next
	hut_props = 0
	n = Int(2400 * JourneyScale)
	If n < 24 Then n = 24
	For i = 1 To n
		s = JourneyRndInt(0, 3)
		z# = BenchRnd(1.3, 3.5)
		If JourneyRndInt(0, 2) = 0 Then
			b = CreateCylinder(16) : ScaleEntity b, 0.05, 0.12, 0.05 : PositionEntity b, BenchRnd(4.55, 4.85), 0.67 + s * 0.6, z
			EntityColor b, BenchRnd(40, 120), BenchRnd(80, 160), BenchRnd(40, 120) : EntityAlpha b, 0.8
		Else
			b = JourneyBox(0, BenchRnd(4.6, 4.8), 0.53 + s * 0.6, z, 0.25, BenchRnd(0.2, 0.32), 0.06, BenchRnd(60, 200), BenchRnd(30, 120), BenchRnd(20, 90))
		EndIf
		hut_props = hut_props + 1
	Next
	; Barrels, crates and a rug.
	For i = 0 To 5
		b = CreateCylinder(12) : ScaleEntity b, 0.35, 0.5, 0.35 : PositionEntity b, 4.4 - (i Mod 3) * 0.75, 0.5, -3.4 + (i / 3) * 0.75
		EntityTexture b, planks : hut_props = hut_props + 1
	Next
	For i = 0 To 3
		c = JourneyBox(0, -1.8 + i * 0.7, 0, 3.5, 0.6, 0.6, 0.6, 150, 110, 70) : EntityTexture c, planks : hut_props = hut_props + 1
	Next
	JourneyBox 0, 0.5, 0, -0.5, 3, 0.02, 2.2, 120, 40, 40

	; The fireplace in the wall at z = 4 with its fire, a flickering light and the sound of the fire.
	For i = 0 To 6
		st = JourneyBox(0, -1.5 + (i Mod 2) * 3, 0, 3.6, 0.5, 1.4, 0.6, 140, 135, 130) : EntityTexture st, stone
	Next
	st = JourneyBox(0, 0, 1.4, 3.6, 3.5, 0.4, 0.8, 140, 135, 130) : EntityTexture st, stone
	hut_fireps = JourneyPsCreate(Int(8000 * JourneyScale) + 100, JourneyTexture(TEX_PARTICLE, 32), 3, 40, 0.12, 0.006, -0.0004, 255, 150, 60)
	hut_firelight = CreateLight(2)
	PositionEntity hut_firelight, 0, 0.6, 3.3
	LightRange hut_firelight, 8
	For i = 0 To 2
		candle = CreateCylinder(6) : ScaleEntity candle, 0.03, 0.08, 0.03 : PositionEntity candle, 0.4 + i * 0.5, 0.92, 0.6 + (i - 1) * 0.3
		EntityColor candle, 240, 235, 210
		l = CreateLight(2) : PositionEntity l, 0.4 + i * 0.5, 1.1, 0.6 + (i - 1) * 0.3 : LightColor l, 120, 90, 50 : LightRange l, 3
	Next
	fire = CreatePivot() : PositionEntity fire, 0, 0.5, 3.4
	JourneyEmit JourneyLoadSound(JOURNEY_STREAM$, True), fire
	hut_step = JourneyLoadSound(JOURNEY_STEP$, False)
	JourneyLoading "Loading the hut...", 0.7

	; The chest by the wall, with its lid on a hinge.
	chest = JourneyBox(0, -4.2, 0, -3.1, 1.0, 0.55, 0.6, 120, 80, 40) : EntityTexture chest, planks
	hut_lid = CreatePivot() : PositionEntity hut_lid, -4.2, 0.55, -3.4
	lid = JourneyBox(hut_lid, 0, 0, 0.3, 1.0, 0.12, 0.62, 110, 75, 35) : EntityTexture lid, planks
	band = JourneyBox(hut_lid, 0, -0.01, 0.3, 1.04, 0.14, 0.1, 80, 80, 90) : EntityTexture band, metal

	; What can be picked up.
	HutPickable 0, ITEM_HEALTH, 0.7, 0.94, 0.4
	HutPickable 1, ITEM_COIN, 1.2, 0.86, 0.5
	HutPickable 2, ITEM_HEALTH, 1.6, 0.94, 0.7
	HutPickable 3, ITEM_KEY, 4.6, 1.15, 2.0
	HutPickable 4, ITEM_MUSHROOM, 4.6, 1.75, 2.9

	; The sword in the right hand.
	hut_sword = CreatePivot(hut_camera)
	PositionEntity hut_sword, 0.38, -0.38, 0.75
	RotateEntity hut_sword, -40, 15, -25
	ScaleEntity hut_sword, 1.3, 1.3, 1.3
	blade = JourneyBox(hut_sword, 0, 0.1, 0, 0.06, 0.7, 0.015, 200, 200, 215) : EntityTexture blade, metal : EntityShininess blade, 0.8
	JourneyBox hut_sword, 0, 0.07, 0, 0.25, 0.04, 0.05, 120, 90, 40
	JourneyBox hut_sword, 0, -0.08, 0, 0.04, 0.16, 0.04, 70, 45, 30

	; The script: lying in the bed, getting up, the table, the shelf, the chest, the door.
	PathClear()
	PathKey 0.00, -4.0, 0.75, 2.6, -90, -80
	PathKey 0.05, -4.0, 0.75, 2.6, -90, -80
	PathKey 0.10, -3.2, 1.6, 1.8, -120, 10
	PathLook 0.17, 0.4, 1.6, -0.3, 0.7, 0.94, 0.4
	PathLook 0.21, 0.4, 1.6, -0.3, 0.7, 0.94, 0.4
	PathLook 0.23, 0.6, 1.6, -0.2, 1.2, 0.86, 0.5
	PathLook 0.26, 0.6, 1.6, -0.2, 1.2, 0.86, 0.5
	PathLook 0.28, 1.0, 1.6, -0.1, 1.6, 0.94, 0.7
	PathLook 0.31, 1.0, 1.6, -0.1, 1.6, 0.94, 0.7
	PathLook 0.38, 3.2, 1.6, 2.0, 4.6, 1.15, 2.0
	PathLook 0.41, 3.2, 1.6, 2.0, 4.6, 1.15, 2.0
	PathLook 0.43, 3.4, 1.6, 2.6, 4.6, 1.75, 2.9
	PathLook 0.46, 3.4, 1.6, 2.6, 4.6, 1.75, 2.9
	PathLook 0.53, -3.3, 1.6, -2.3, -4.2, 0.6, -3.1
	PathLook 0.78, -3.3, 1.6, -2.3, -4.2, 0.6, -3.1
	PathLook 0.84, -0.2, 1.6, -1.5, 0, 1.4, -4
	PathLook 0.92, -0.2, 1.6, -2.6, 0, 1.4, -6
	PathLook 1.00, 0.0, 1.6, -5.5, 0, 1.4, -9

	hut_picks = 0 : hut_aims = 0 : hut_hits = 0
	GameQuestAdd "A New Day", "Gather your things"
End Function

Function HutUpdate(frame, u#)
	EventStep u
	PathApply hut_camera, u
	; Walking: the sword sways and the steps sound.
	If PathSpeed > 0.004 Then
		If (frame Mod 22) = 0 Then JourneyEmit hut_step, hut_camera
		TurnEntity hut_sword, Sin(frame * 16) * 0.4, 0, 0
	EndIf

	; What is aimed at: a CameraPick in the middle of the window every frame, its name as the tooltip when it is near.
	GameTooltip$ = ""
	hut_aims = hut_aims + 1
	hit = CameraPick(hut_camera, UiW / 2, UiH / 2)
	If hit <> 0 Then
		If EntityName(hit) <> "" And EntityDistance(hit, hut_camera) < 3 Then
			i = Int(EntityName(hit))
			If HutItem(i) = hit Then GameTooltip$ = "Take " + ItemName(HutItemKind(i))
		EndIf
	EndIf
	If Event(0.205) Or Event(0.25) Or Event(0.30) Or Event(0.40) Or Event(0.45) Then HutTake()
	If Event(0.46) Then GameQuestUpdate "A New Day", "Open the chest", False

	; The chest: the lid opens, its loot goes into the inventory.
	If Between(0.53, 0.57) Then RotateEntity hut_lid, -Blend(0.53, 0.57) * 100, 0, 0
	If Event(0.575) Then
		GameGive ITEM_MAIL, 1
		GameGive ITEM_COIN, 40
		GameGive ItemRandomLoot(), 1
		GameGive ItemRandomLoot(), 1
		GameXp 40
	EndIf
	; The inventory: the cursor goes to the chain mail, drags it onto the body and lets go.
	If Event(0.59) Then GameInventoryOpen = True : GameCursorX = UiW / 2 : GameCursorY = UiH / 2
	If Between(0.59, 0.76) Then
		slot = GameFind(ITEM_MAIL)
		If slot >= 0 Then
			If EventTo < 0.65 Then
				t# = Blend(0.6, 0.65)
				GameCursorX = UiW / 2 + (GameSlotX(slot) - UiW / 2) * t : GameCursorY = UiH / 2 + (GameSlotY(slot) - UiH / 2) * t
			Else
				GameDragItem = ITEM_MAIL
				t# = Blend(0.65, 0.71)
				GameCursorX = GameSlotX(slot) + (GameEquipX(SLOT_BODY) - GameSlotX(slot)) * t
				GameCursorY = GameSlotY(slot) + (GameEquipY(SLOT_BODY) - GameSlotY(slot)) * t
			EndIf
			If Event(0.715) Then GameEquip slot : GameDragItem = 0
		EndIf
	EndIf
	If Event(0.76) Then GameInventoryOpen = False : GameQuestUpdate "A New Day", "Leave the hut", False
	; The door.
	If Between(0.86, 0.95) Then RotateEntity hut_door, 0, Blend(0.86, 0.93) * 100, 0
	If Event(0.97) Then GameQuestUpdate "A New Day", "Done", True

	; The fire and its light.
	JourneyPsEmit hut_fireps, 3, 0, 0.3, 3.4, 0.006, 0.02
	JourneyPsUpdate hut_fireps, hut_camera
	f# = 0.8 + Sin(frame * 23) * 0.1 + Sin(frame * 7) * 0.1
	LightColor hut_firelight, 255 * f, 140 * f, 60 * f

	GameMapBegin EntityX(hut_camera), EntityZ(hut_camera), EntityYaw(hut_camera), 12
	For i = 0 To 4
		If HutTaken(i) = False Then GameMapDot EntityX(HutItem(i)), EntityZ(HutItem(i)), $FFD040
	Next
	GameMapDot -4.2, -3.1, $C08040
	GameMapDot 0, -4, $80FF80
	JourneyAudioUpdate hut_camera
	GameHud hut_camera, frame
End Function

Function HutResult$()
	Return " props=" + hut_props + " aims=" + hut_aims + " picks=" + hut_picks + " taken=" + hut_hits + GameResult$()
End Function
