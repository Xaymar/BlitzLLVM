; The game of the journeys: what an RPG (or a shooter with RPG parts) keeps track of every frame and shows in its HUD. Items and loot
; tables, an inventory with stacks, equipment that changes the stats, experience and levels, quests, notifications, damage numbers
; floating over the world, a minimap and a compass. It is real code that runs every frame, as a game's would, and it draws through
; journey_ui.bi. The state lasts for the whole journey (segment after segment), like a save game, unless a segment resets it.

; ---------------------------------------------------------------------------------------------------------------------------------
; Items.

Const ITEM_MISC = 0, ITEM_POTION = 1, ITEM_WEAPON = 2, ITEM_ARMOUR = 3, ITEM_FOOD = 4
Const SLOT_HEAD = 0, SLOT_BODY = 1, SLOT_HANDS = 2, SLOT_FEET = 3, SLOT_WEAPON = 4, SLOT_SHIELD = 5, SLOTS = 6
Const ITEMS = 32

Dim ItemName$(ITEMS), ItemKind(ITEMS), ItemIcon(ITEMS), ItemValue(ITEMS), ItemPower(ITEMS), ItemSlot(ITEMS), ItemWeight#(ITEMS)
Global ItemCount = 0

Function ItemDefine(name$, kind, icon, value, power, slot, weight#)
	ItemCount = ItemCount + 1
	i = ItemCount
	ItemName(i) = name$ : ItemKind(i) = kind : ItemIcon(i) = icon : ItemValue(i) = value : ItemPower(i) = power
	ItemSlot(i) = slot : ItemWeight(i) = weight
	Return i
End Function

Global ITEM_HEALTH, ITEM_MANA, ITEM_SWORD, ITEM_SHIELD, ITEM_MAIL, ITEM_HELMET, ITEM_COIN, ITEM_KEY, ITEM_SCROLL, ITEM_GEM
Global ITEM_BOW, ITEM_BOOTS, ITEM_RING, ITEM_APPLE, ITEM_MUSHROOM, ITEM_GLOVES, ITEM_SKULL, ITEM_PLATE, ITEM_BLADE

Function ItemsDefine()
	ItemCount = 0
	ITEM_HEALTH = ItemDefine("Health Potion", ITEM_POTION, 0, 25, 40, -1, 0.5)
	ITEM_SWORD = ItemDefine("Rusty Sword", ITEM_WEAPON, 1, 40, 6, SLOT_WEAPON, 3)
	ITEM_SHIELD = ItemDefine("Wooden Shield", ITEM_ARMOUR, 2, 30, 3, SLOT_SHIELD, 4)
	ITEM_MAIL = ItemDefine("Chain Mail", ITEM_ARMOUR, 3, 120, 8, SLOT_BODY, 12)
	ITEM_HELMET = ItemDefine("Iron Helmet", ITEM_ARMOUR, 4, 60, 4, SLOT_HEAD, 3)
	ITEM_COIN = ItemDefine("Gold Coin", ITEM_MISC, 5, 1, 0, -1, 0.01)
	ITEM_KEY = ItemDefine("Old Key", ITEM_MISC, 6, 5, 0, -1, 0.1)
	ITEM_SCROLL = ItemDefine("Scroll of Light", ITEM_MISC, 7, 50, 0, -1, 0.2)
	ITEM_GEM = ItemDefine("Blue Gem", ITEM_MISC, 8, 200, 0, -1, 0.1)
	ITEM_BOW = ItemDefine("Hunting Bow", ITEM_WEAPON, 9, 80, 8, SLOT_WEAPON, 2)
	ITEM_BOOTS = ItemDefine("Leather Boots", ITEM_ARMOUR, 10, 25, 2, SLOT_FEET, 2)
	ITEM_RING = ItemDefine("Copper Ring", ITEM_MISC, 11, 70, 0, -1, 0.05)
	ITEM_APPLE = ItemDefine("Apple", ITEM_FOOD, 12, 2, 5, -1, 0.2)
	ITEM_MUSHROOM = ItemDefine("Red Mushroom", ITEM_FOOD, 13, 4, 8, -1, 0.1)
	ITEM_GLOVES = ItemDefine("Work Gloves", ITEM_ARMOUR, 14, 15, 1, SLOT_HANDS, 1)
	ITEM_SKULL = ItemDefine("Old Skull", ITEM_MISC, 15, 1, 0, -1, 1)
	ITEM_MANA = ItemDefine("Mana Potion", ITEM_POTION, 16, 30, 30, -1, 0.5)
	ITEM_PLATE = ItemDefine("Knight's Plate", ITEM_ARMOUR, 19, 400, 16, SLOT_BODY, 25)
	ITEM_BLADE = ItemDefine("Fine Blade", ITEM_WEAPON, 17, 250, 14, SLOT_WEAPON, 3)
End Function

; A loot table: a random item, the cheap ones more often (the chance of an item falls with its value).
Function ItemRandomLoot()
	total# = 0
	For i = 1 To ItemCount
		total = total + 100.0 / (10 + ItemValue(i))
	Next
	pick# = BenchRnd(0, total)
	For i = 1 To ItemCount
		pick = pick - 100.0 / (10 + ItemValue(i))
		If pick <= 0 Then Return i
	Next
	Return ItemCount
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; The player.

Const INV_COLS = 8, INV_ROWS = 5, INV_SLOTS = 40
Dim InvItem(INV_SLOTS - 1), InvCount(INV_SLOTS - 1)
Dim EquipItem(SLOTS - 1)

Global PlayerHp#, PlayerHpMax#, PlayerMp#, PlayerMpMax#, PlayerXp, PlayerLevel, PlayerGold
Global PlayerStr, PlayerDex, PlayerInt, PlayerArmour, PlayerAttack, PlayerWeight#
Global PlayerX#, PlayerZ#, PlayerYaw#

Function PlayerReset()
	PlayerHpMax = 100 : PlayerHp = 80 : PlayerMpMax = 50 : PlayerMp = 50
	PlayerXp = 0 : PlayerLevel = 1 : PlayerGold = 12
	PlayerStr = 5 : PlayerDex = 5 : PlayerInt = 5
	For i = 0 To INV_SLOTS - 1
		InvItem(i) = 0 : InvCount(i) = 0
	Next
	For i = 0 To SLOTS - 1
		EquipItem(i) = 0
	Next
	EquipItem(SLOT_WEAPON) = ITEM_SWORD
	GameGive ITEM_APPLE, 3
	For n.GameNote = Each GameNote
		Delete n
	Next
	For q.GameQuest = Each GameQuest
		Delete q
	Next
End Function

Function PlayerXpNext(level)
	Return 100 * level * level
End Function

; The stats from the base values, the level and what is worn: worked out every frame, as many games do.
Function PlayerRecalc()
	PlayerArmour = 0 : PlayerAttack = 2 + PlayerStr / 2 : PlayerWeight = 0
	For i = 0 To SLOTS - 1
		item = EquipItem(i)
		If item <> 0 Then
			If ItemKind(item) = ITEM_WEAPON Then PlayerAttack = PlayerAttack + ItemPower(item) Else PlayerArmour = PlayerArmour + ItemPower(item)
			PlayerWeight = PlayerWeight + ItemWeight(item)
		EndIf
	Next
	For i = 0 To INV_SLOTS - 1
		If InvItem(i) <> 0 Then PlayerWeight = PlayerWeight + ItemWeight(InvItem(i)) * InvCount(i)
	Next
	PlayerHpMax = 100 + (PlayerLevel - 1) * 15 + PlayerStr * 2
	PlayerMpMax = 50 + (PlayerLevel - 1) * 10 + PlayerInt * 3
	If PlayerHp > PlayerHpMax Then PlayerHp = PlayerHpMax
	If PlayerMp < PlayerMpMax Then PlayerMp = PlayerMp + 0.02
End Function

; Puts count of item in the inventory (on a stack of the same item, else in the first free slot). Returns False when it is full.
Function GameGive(item, count)
	If item = ITEM_COIN Then
		PlayerGold = PlayerGold + count
		GameNotify "+" + count + " gold", 230, 200, 60
		Return True
	EndIf
	free = -1
	For i = 0 To INV_SLOTS - 1
		If InvItem(i) = item Then
			InvCount(i) = InvCount(i) + count
			GameNotify "+" + count + " " + ItemName(item), 220, 220, 220
			Return True
		EndIf
		If InvItem(i) = 0 And free < 0 Then free = i
	Next
	If free < 0 Then Return False
	InvItem(free) = item : InvCount(free) = count
	GameNotify "+" + count + " " + ItemName(item), 220, 220, 220
	Return True
End Function

; Wears the item of inventory slot i (what was worn there goes back into the slot).
Function GameEquip(i)
	item = InvItem(i)
	If item = 0 Then Return
	slot = ItemSlot(item)
	If slot < 0 Then Return
	old = EquipItem(slot)
	EquipItem(slot) = item
	InvCount(i) = InvCount(i) - 1
	If InvCount(i) <= 0 Then InvItem(i) = 0 : InvCount(i) = 0
	If old <> 0 Then GameGive old, 1
	GameNotify "Equipped " + ItemName(item), 140, 220, 140
End Function

; Uses one of item (potions heal, food heals a little). Returns False if there is none.
Function GameUse(item)
	For i = 0 To INV_SLOTS - 1
		If InvItem(i) = item Then
			If ItemKind(item) = ITEM_POTION Or ItemKind(item) = ITEM_FOOD Then PlayerHp = PlayerHp + ItemPower(item)
			InvCount(i) = InvCount(i) - 1
			If InvCount(i) <= 0 Then InvItem(i) = 0 : InvCount(i) = 0
			GameNotify "Used " + ItemName(item), 200, 120, 120
			Return True
		EndIf
	Next
	Return False
End Function

Function GameXp(amount)
	PlayerXp = PlayerXp + amount
	GameFloatScreen "+" + amount + " XP", 160, 200, 255
	While PlayerXp >= PlayerXpNext(PlayerLevel)
		PlayerLevel = PlayerLevel + 1
		PlayerStr = PlayerStr + 2 : PlayerDex = PlayerDex + 1 : PlayerInt = PlayerInt + 1
		PlayerRecalc()
		PlayerHp = PlayerHpMax
		GameLevelUp = 180
		GameNotify "Level up! You are now level " + PlayerLevel, 255, 220, 100
	Wend
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Messages: notifications on the left that fade, numbers that float up from a point in the world or the middle of the screen, the
; level-up banner, quests.

Type GameNote
	Field text$, r, g, b, life
End Type

Type GameFloat
	Field text$, r, g, b, life
	Field x#, y#, z#, world
End Type

Type GameQuest
	Field title$, objective$, done
End Type

Global GameLevelUp
Global GameTooltip$, GameTooltipItem
Global GameStealth# = -1
Global GameInventoryOpen, GameCursorX#, GameCursorY#, GameDragItem
Global GameNotes, GameFloats

Function GameNotify(text$, r, g, b)
	n.GameNote = New GameNote
	n\text = text$ : n\r = r : n\g = g : n\b = b : n\life = 240
	GameNotes = GameNotes + 1
End Function

Function GameFloatWorld(text$, x#, y#, z#, r, g, b)
	f.GameFloat = New GameFloat
	f\text = text$ : f\r = r : f\g = g : f\b = b : f\life = 60 : f\x = x : f\y = y : f\z = z : f\world = True
	GameFloats = GameFloats + 1
End Function

Function GameFloatScreen(text$, r, g, b)
	f.GameFloat = New GameFloat
	f\text = text$ : f\r = r : f\g = g : f\b = b : f\life = 90 : f\world = False
	GameFloats = GameFloats + 1
End Function

Function GameQuestAdd(title$, objective$)
	q.GameQuest = New GameQuest
	q\title = title$ : q\objective = objective$
	GameNotify "New quest: " + title$, 255, 210, 120
End Function

Function GameQuestUpdate(title$, objective$, done)
	For q.GameQuest = Each GameQuest
		If q\title = title$ Then
			q\objective = objective$
			If done And q\done = False Then GameNotify "Quest complete: " + title$, 255, 210, 120 : GameXp 150
			q\done = done
		EndIf
	Next
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; The minimap: segments add the dots of what is near every frame (relative to the player), the HUD turns them with the player.

Const MAP_DOTS = 512
Dim MapDotX#(MAP_DOTS - 1), MapDotZ#(MAP_DOTS - 1), MapDotC(MAP_DOTS - 1)
Global MapDots, MapRange#

Function GameMapBegin(x#, z#, yaw#, range#)
	PlayerX = x : PlayerZ = z : PlayerYaw = yaw : MapRange = range : MapDots = 0
End Function

Function GameMapDot(x#, z#, c)
	If MapDots >= MAP_DOTS Then Return
	dx# = x - PlayerX : dz# = z - PlayerZ
	If dx * dx + dz * dz > MapRange * MapRange Then Return
	MapDotX(MapDots) = dx : MapDotZ(MapDots) = dz : MapDotC(MapDots) = c
	MapDots = MapDots + 1
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; The HUD, built every frame through journey_ui.bi.

Function GameHud(cam, frame)
	PlayerRecalc()
	UiBegin()
	w# = UiW : h# = UiH
	k# = h / 720.0
	If k < 0.5 Then k = 0.5

	; Bars, level and gold at the bottom left.
	UiPanel 12 * k, h - 120 * k, 330 * k, 108 * k, "Level " + PlayerLevel + "   Gold " + PlayerGold
	UiBar 22 * k, h - 84 * k, 300 * k, 18 * k, PlayerHp / PlayerHpMax, 200, 40, 40
	UiText 28 * k, h - 84 * k, Int(PlayerHp) + " / " + Int(PlayerHpMax), 255, 255, 255, 1, k, False
	UiBar 22 * k, h - 62 * k, 300 * k, 14 * k, PlayerMp / PlayerMpMax, 50, 80, 210
	lo = PlayerXpNext(PlayerLevel - 1) : hi = PlayerXpNext(PlayerLevel)
	If PlayerLevel = 1 Then lo = 0
	UiBar 22 * k, h - 44 * k, 300 * k, 10 * k, Float(PlayerXp - lo) / (hi - lo), 200, 170, 60
	UiText 22 * k, h - 32 * k, "ATK " + PlayerAttack + "  ARM " + PlayerArmour + "  WT " + Int(PlayerWeight), 200, 200, 200, 1, k * 0.9, False

	; The quick bar in the middle at the bottom: the first eight inventory slots.
	size# = 48 * k
	x0# = w / 2 - 4 * (size + 6 * k)
	For i = 0 To 7
		x# = x0 + i * (size + 6 * k)
		UiRect x, h - size - 14 * k, size, size, 25, 22, 30, 0.8
		UiFrame x, h - size - 14 * k, size, size, 120, 100, 70, 1
		If InvItem(i) <> 0 Then
			UiIcon x + 2, h - size - 12 * k, size - 4, ItemIcon(InvItem(i)), 255, 255, 255, 1
			If InvCount(i) > 1 Then UiText x + size - 16 * k, h - 30 * k, InvCount(i), 255, 255, 255, 1, k * 0.8, False
		EndIf
		UiText x + 4, h - size - 12 * k, (i + 1), 200, 200, 160, 0.8, k * 0.7, False
	Next

	; The minimap at the top right, turned with the player.
	m# = 180 * k
	mx# = w - m - 16 * k : my# = 16 * k
	UiPanel mx, my, m, m + 22 * k, "Map"
	cx# = mx + m / 2 : cy# = my + 22 * k + m / 2
	UiClip mx + 2, my + 22 * k, m - 4, m - 2
	ca# = Cos(PlayerYaw) : sa# = Sin(PlayerYaw)
	For i = 0 To MapDots - 1
		rx# = (MapDotX(i) * ca - MapDotZ(i) * sa) / MapRange * m / 2
		rz# = (MapDotX(i) * sa + MapDotZ(i) * ca) / MapRange * m / 2
		c = MapDotC(i)
		UiRect cx - rx - 2, cy - rz - 2, 5, 5, (c Shr 16) And 255, (c Shr 8) And 255, c And 255, 1
	Next
	UiNoClip()
	UiRect cx - 3, cy - 3, 7, 7, 255, 255, 255, 1

	; The compass at the top: marks every 15 degrees, letters for the directions.
	UiRect w / 2 - 200 * k, 10 * k, 400 * k, 26 * k, 15, 15, 20, 0.7
	UiClip w / 2 - 200 * k, 10 * k, 400 * k, 26 * k
	For d = 0 To 359 Step 15
		off# = d + PlayerYaw
		off = off - Floor((off + 180) / 360) * 360
		x# = w / 2 + off * 2.2 * k
		Select d
			Case 0 : UiText x, 14 * k, "N", 255, 120, 100, 1, k, True
			Case 90 : UiText x, 14 * k, "W", 230, 230, 230, 1, k, True
			Case 180 : UiText x, 14 * k, "S", 230, 230, 230, 1, k, True
			Case 270 : UiText x, 14 * k, "E", 230, 230, 230, 1, k, True
			Default : UiRect x, 26 * k, 2, 8 * k, 180, 180, 180, 1
		End Select
	Next
	UiNoClip()

	; Quests under the map.
	y# = my + m + 36 * k
	For q.GameQuest = Each GameQuest
		If q\done Then c = 120 Else c = 255
		UiText mx, y, q\title, c, c * 0.85, c * 0.5, 1, k, False
		UiText mx + 8 * k, y + 18 * k, q\objective, c * 0.8, c * 0.8, c * 0.8, 1, k * 0.85, False
		y = y + 40 * k
	Next

	; Notifications on the left, newest at the bottom, fading.
	y# = h - 150 * k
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

	; Floating numbers: projected from the world, or rising from the middle.
	For f.GameFloat = Each GameFloat
		f\life = f\life - 1
		If f\life <= 0 Then
			Delete f
		Else
			If f\world Then
				f\y = f\y + 0.02
				CameraProject cam, f\x, f\y, f\z
				If ProjectedZ() > 0 Then UiText ProjectedX(), ProjectedY(), f\text, f\r, f\g, f\b, f\life / 60.0, k * 1.2, True
			Else
				UiText w / 2, h / 2 - 60 * k - (90 - f\life) * k, f\text, f\r, f\g, f\b, f\life / 90.0, k * 1.3, True
			EndIf
		EndIf
	Next

	; The level-up banner.
	If GameLevelUp > 0 Then
		GameLevelUp = GameLevelUp - 1
		a# = GameLevelUp / 60.0
		If a > 1 Then a = 1
		UiRect w / 2 - 220 * k, h / 4, 440 * k, 60 * k, 40, 30, 10, a * 0.8
		UiText w / 2, h / 4 + 12 * k, "LEVEL UP!", 255, 220, 100, a, k * 2.2, True
	EndIf

	; The stealth eye at the top middle (dungeon).
	If GameStealth >= 0 Then
		UiBar w / 2 - 80 * k, 44 * k, 160 * k, 12 * k, GameStealth, 230, 200, 80
		UiText w / 2, 58 * k, "Seen", 230, 200, 80, GameStealth, k, True
	EndIf

	; The crosshair and the tooltip of what is aimed at.
	UiRect w / 2 - 1, h / 2 - 8, 2, 16, 255, 255, 255, 0.7
	UiRect w / 2 - 8, h / 2 - 1, 16, 2, 255, 255, 255, 0.7
	If GameTooltip$ <> "" Then
		tw# = UiTextWidth(GameTooltip$, k) + 20 * k
		UiRect w / 2 + 20 * k, h / 2 + 10 * k, tw, 26 * k, 15, 15, 20, 0.85
		UiFrame w / 2 + 20 * k, h / 2 + 10 * k, tw, 26 * k, 160, 140, 90, 1
		UiText w / 2 + 30 * k, h / 2 + 14 * k, GameTooltip$, 255, 240, 200, 1, k, False
	EndIf

	If GameInventoryOpen Then GameInventory k
End Function

; The inventory window: the equipment on the left, the grid on the right, the stats under it, the tooltip of the slot under the cursor
; and the item being dragged.
Function GameInventory(k#)
	w# = UiW : h# = UiH
	cell# = 58 * k
	pw# = cell * INV_COLS + 260 * k + 40 * k : ph# = cell * INV_ROWS + 220 * k
	px# = (w - pw) / 2 : py# = (h - ph) / 2
	UiPanel px, py, pw, ph, "Inventory"
	; Equipment.
	For s = 0 To SLOTS - 1
		ex# = px + 20 * k + (s Mod 2) * (cell + 50 * k) : ey# = py + 50 * k + (s / 2) * (cell + 20 * k)
		UiRect ex, ey, cell, cell, 30, 28, 36, 0.9
		UiFrame ex, ey, cell, cell, 150, 130, 90, 1
		If EquipItem(s) <> 0 Then UiIcon ex + 3, ey + 3, cell - 6, ItemIcon(EquipItem(s)), 255, 255, 255, 1
	Next
	; The grid.
	gx# = px + 260 * k : gy# = py + 50 * k
	hover = -1
	For i = 0 To INV_SLOTS - 1
		x# = gx + (i Mod INV_COLS) * cell : y# = gy + (i / INV_COLS) * cell
		over = GameCursorX >= x And GameCursorX < x + cell And GameCursorY >= y And GameCursorY < y + cell
		If over Then hover = i
		If over Then UiRect x + 1, y + 1, cell - 2, cell - 2, 70, 60, 40, 0.9 Else UiRect x + 1, y + 1, cell - 2, cell - 2, 28, 26, 32, 0.9
		If InvItem(i) <> 0 Then
			UiIcon x + 4, y + 4, cell - 8, ItemIcon(InvItem(i)), 255, 255, 255, 1
			If InvCount(i) > 1 Then UiText x + cell - 18 * k, y + cell - 18 * k, InvCount(i), 255, 255, 255, 1, k * 0.8, False
		EndIf
	Next
	; Stats.
	sy# = gy + INV_ROWS * cell + 16 * k
	UiText gx, sy, "Strength " + PlayerStr + "   Dexterity " + PlayerDex + "   Intellect " + PlayerInt, 220, 220, 200, 1, k, False
	UiText gx, sy + 22 * k, "Attack " + PlayerAttack + "   Armour " + PlayerArmour + "   Weight " + Int(PlayerWeight) + " / " + (60 + PlayerStr * 5), 220, 220, 200, 1, k, False
	UiText gx, sy + 44 * k, "Experience " + PlayerXp + " / " + PlayerXpNext(PlayerLevel), 200, 190, 120, 1, k, False
	; The tooltip of the slot under the cursor.
	If hover >= 0 Then
		If InvItem(hover) <> 0 Then
			item = InvItem(hover)
			UiRect GameCursorX + 16, GameCursorY + 16, 220 * k, 80 * k, 10, 10, 14, 0.95
			UiFrame GameCursorX + 16, GameCursorY + 16, 220 * k, 80 * k, 180, 160, 100, 1
			UiText GameCursorX + 24, GameCursorY + 22, ItemName(item), 255, 230, 160, 1, k, False
			UiText GameCursorX + 24, GameCursorY + 44, "Value " + ItemValue(item) + "  Weight " + ItemWeight(item), 200, 200, 200, 1, k * 0.85, False
			If ItemPower(item) > 0 Then UiText GameCursorX + 24, GameCursorY + 62, "Power " + ItemPower(item), 140, 220, 140, 1, k * 0.85, False
		EndIf
	EndIf
	; What is being dragged, and the cursor.
	If GameDragItem <> 0 Then UiIcon GameCursorX - cell / 2, GameCursorY - cell / 2, cell, ItemIcon(GameDragItem), 255, 255, 255, 0.8
	UiRect GameCursorX, GameCursorY, 4, 14, 255, 255, 255, 1
	UiRect GameCursorX, GameCursorY, 10, 4, 255, 255, 255, 1
End Function

; Where inventory slot i is on the screen (for the scripted cursor): the middle of its cell.
Function GameSlotX#(i)
	k# = UiH / 720.0
	If k < 0.5 Then k = 0.5
	cell# = 58 * k
	pw# = cell * INV_COLS + 300 * k
	Return (UiW - pw) / 2 + 260 * k + (i Mod INV_COLS) * cell + cell / 2
End Function

Function GameSlotY#(i)
	k# = UiH / 720.0
	If k < 0.5 Then k = 0.5
	cell# = 58 * k
	ph# = cell * INV_ROWS + 220 * k
	Return (UiH - ph) / 2 + 50 * k + (i / INV_COLS) * cell + cell / 2
End Function

Function GameEquipX#(s)
	k# = UiH / 720.0
	If k < 0.5 Then k = 0.5
	cell# = 58 * k
	pw# = cell * INV_COLS + 300 * k
	Return (UiW - pw) / 2 + 20 * k + (s Mod 2) * (cell + 50 * k) + cell / 2
End Function

Function GameEquipY#(s)
	k# = UiH / 720.0
	If k < 0.5 Then k = 0.5
	cell# = 58 * k
	ph# = cell * INV_ROWS + 220 * k
	Return (UiH - ph) / 2 + 50 * k + (s / 2) * (cell + 20 * k) + cell / 2
End Function

; The slot of the inventory that holds item, or -1.
Function GameFind(item)
	For i = 0 To INV_SLOTS - 1
		If InvItem(i) = item Then Return i
	Next
	Return -1
End Function

Function GameResult$()
	Return " level=" + PlayerLevel + " xp=" + PlayerXp + " gold=" + PlayerGold + " ui_quads=" + UiQuadsFrame + " ui_glyphs=" + UiGlyphsFrame
End Function
