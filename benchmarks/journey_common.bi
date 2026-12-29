; What the scenes of the journeys (rpg.bb, space.bb) share: whole random numbers, value noise, textures made in code, the glTF models of
; benchmarks/assets/journey, sounds (.wav files written at the start), cameras, and particle systems that are one mesh each.

; A whole number from low to high, from BenchRnd.
Function JourneyRndInt(low, high)
	v = Int(Floor(BenchRnd(low, high + 1)))
	If v > high Then v = high
	Return v
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Value noise: a lattice of 256 x 256 random values (seed 1, the same for every scene and every BENCH_SEED, so that the ground of a scene
; does not change with the seed) and a smooth blend between them. JourneyNoise is 0 to 1, JourneyFractal adds octaves.

Const JOURNEY_LATTICE = 256
Dim JourneyLattice#(JOURNEY_LATTICE - 1, JOURNEY_LATTICE - 1)

Function JourneyMakeLattice()
	saved = BenchState
	BenchSeedRnd 1
	For z = 0 To JOURNEY_LATTICE - 1
		For x = 0 To JOURNEY_LATTICE - 1
			JourneyLattice(x, z) = BenchRnd(0, 1)
		Next
	Next
	BenchState = saved
End Function

Function JourneyNoise#(x#, z#)
	fx# = Floor(x) : fz# = Floor(z)
	ix = Int(fx) And (JOURNEY_LATTICE - 1) : iz = Int(fz) And (JOURNEY_LATTICE - 1)
	jx = (ix + 1) And (JOURNEY_LATTICE - 1) : jz = (iz + 1) And (JOURNEY_LATTICE - 1)
	tx# = x - fx : tz# = z - fz
	tx = tx * tx * (3 - 2 * tx) : tz = tz * tz * (3 - 2 * tz)
	a# = JourneyLattice(ix, iz) + (JourneyLattice(jx, iz) - JourneyLattice(ix, iz)) * tx
	b# = JourneyLattice(ix, jz) + (JourneyLattice(jx, jz) - JourneyLattice(ix, jz)) * tx
	Return a + (b - a) * tz
End Function

Function JourneyFractal#(x#, z#, octaves)
	sum# = 0 : amp# = 0.5 : total# = 0
	For o = 1 To octaves
		sum = sum + JourneyNoise(x, z) * amp
		total = total + amp
		x = x * 2.03 : z = z * 2.03
		amp = amp * 0.5
	Next
	Return sum / total
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Textures made in code. ClearWorld frees them with the scene, so every scene makes the ones it uses.

Const TEX_GRASS = 1, TEX_BARK = 2, TEX_LEAVES = 3, TEX_BRICK = 4, TEX_WATER = 5, TEX_PARTICLE = 6, TEX_ROCK = 7, TEX_METAL = 8, TEX_STONE = 9

Function JourneyClamp(v)
	If v < 0 Then Return 0
	If v > 255 Then Return 255
	Return v
End Function

; The nearest power of two to n. The original Blitz3D makes every texture a power of two in size and leaves the pixels it adds
; empty, so a texture made at another size only fills part of itself: the sizes made from the detail are rounded with this.
Function JourneyPow2(n)
	p = 1
	While p * 2 <= n
		p = p * 2
	Wend
	If n - p > p * 2 - n Then p = p * 2
	Return p
End Function

Function JourneyRGB(r, g, b)
	Return $FF000000 Or (JourneyClamp(r) Shl 16) Or (JourneyClamp(g) Shl 8) Or JourneyClamp(b)
End Function

Function JourneyTexture(kind, size)
	flags = 1 + 8
	If kind = TEX_LEAVES Then flags = 1 + 4 + 8
	If kind = TEX_PARTICLE Then flags = 1 + 2
	tex = CreateTexture(size, size, flags)
	buffer = TextureBuffer(tex)
	LockBuffer buffer
	k# = 8.0 / size
	For y = 0 To size - 1
		For x = 0 To size - 1
			n# = JourneyFractal(x * k, y * k, 3)
			Select kind
				Case TEX_GRASS
					c = JourneyRGB(40 + n * 60, 90 + n * 90, 30 + n * 30)
				Case TEX_BARK
					s# = Abs(Sin(x * 360.0 / size * 4 + n * 90))
					c = JourneyRGB(70 + s * 40, 50 + s * 25, 30 + s * 10)
				Case TEX_LEAVES
					; Blobs of leaves; the rest is black with alpha 0, which the masked texture leaves out (BlitzLLVM by the alpha, the original by
					; the black).
					m# = JourneyNoise(x * k * 6 + 50, y * k * 6 + 50)
					dx# = (x - size / 2) / (size / 2.0) : dy# = (y - size / 2) / (size / 2.0)
					If m > 0.45 And dx * dx + dy * dy < 0.9 Then c = JourneyRGB(50 + m * 90, 110 + m * 120, 30 + n * 40) Else c = 0
				Case TEX_BRICK
					row = y / (size / 8)
					off = (row And 1) * (size / 8)
					If (y Mod (size / 8)) < 2 Or ((x + off) Mod (size / 4)) < 2 Then
						c = JourneyRGB(150, 150, 140)
					Else
						c = JourneyRGB(130 + n * 60, 55 + n * 30, 40 + n * 20)
					EndIf
				Case TEX_STONE
					; Grey bricks (the bond of TEX_BRICK) with patches of moss.
					row = y / (size / 8)
					off = (row And 1) * (size / 8)
					m# = JourneyNoise(x * k * 3 + 20, y * k * 3 + 40)
					If (y Mod (size / 8)) < 2 Or ((x + off) Mod (size / 4)) < 2 Then
						c = JourneyRGB(80, 84, 76)
					ElseIf m > 0.7 Then
						c = JourneyRGB(75 + n * 30, 92 + n * 40, 55 + n * 20)
					Else
						c = JourneyRGB(105 + n * 50, 108 + n * 50, 102 + n * 45)
					EndIf
				Case TEX_WATER
					c = JourneyRGB(20 + n * 40, 70 + n * 60, 100 + n * 80)
				Case TEX_PARTICLE
					dx# = (x - size / 2) / (size / 2.0) : dy# = (y - size / 2) / (size / 2.0)
					d# = 1 - Sqr(dx * dx + dy * dy)
					If d < 0 Then d = 0
					c = (JourneyClamp(d * d * 255 * (0.6 + n * 0.4)) Shl 24) Or $FFFFFF
				Case TEX_ROCK
					c = JourneyRGB(90 + n * 90, 88 + n * 85, 80 + n * 80)
				Case TEX_METAL
					If ((x / (size / 8)) + (y / (size / 8))) And 1 Then c = JourneyRGB(150 + n * 40, 155 + n * 40, 165 + n * 40) Else c = JourneyRGB(80 + n * 30, 85 + n * 30, 95 + n * 30)
			End Select
			WritePixelFast x, y, c, buffer
		Next
	Next
	UnlockBuffer buffer
	Return tex
End Function

; Materials of three layers from one height field: a normal map (blend 6, per pixel lighting) on layer 0, the colour of JourneyTexture
; on layer 1 and baked ambient occlusion (darker in the grooves) on layer 2. No shaders of our own: what multitexturing can do. Made
; once per segment and kind (ClearWorld frees them, JourneyFreeCommon forgets them).
Const JOURNEY_KINDS = 9
Dim JourneyMatTex(JOURNEY_KINDS, 2), JourneyMatSize(JOURNEY_KINDS)
Dim JourneyHeight#(255, 255)

Function JourneyHeightAt#(kind, x, y, size)
	k# = 8.0 / size
	n# = JourneyFractal(x * k, y * k, 3)
	Select kind
		Case TEX_BARK
			s# = Abs(Sin(x * 360.0 / size * 4 + n * 90))
			Return s * 0.75 + n * 0.25
		Case TEX_BRICK, TEX_STONE
			row = y / (size / 8)
			off = (row And 1) * (size / 8)
			If (y Mod (size / 8)) < 2 Or ((x + off) Mod (size / 4)) < 2 Then Return 0.1
			Return 0.7 + n * 0.3
		Case TEX_METAL
			If (x Mod (size / 8)) = 0 Or (y Mod (size / 8)) = 0 Then Return 0.2
			Return 0.8 + n * 0.1
		Case TEX_ROCK
			Return JourneyFractal(x * k * 2, y * k * 2, 4)
	End Select
	Return n
End Function

Function JourneyMaterial(kind, size)
	If size > 256 Then size = 256
	If JourneyMatTex(kind, 0) <> 0 And JourneyMatSize(kind) = size Then Return
	For y = 0 To size - 1
		For x = 0 To size - 1
			JourneyHeight(x, y) = JourneyHeightAt(kind, x, y, size)
		Next
	Next
	nm = CreateTexture(size, size, 1 + 8)
	ao = CreateTexture(size, size, 1 + 8)
	bn = TextureBuffer(nm) : ba = TextureBuffer(ao)
	LockBuffer bn : LockBuffer ba
	m = size - 1
	For y = 0 To m
		For x = 0 To m
			dx# = (JourneyHeight((x + 1) And m, y) - JourneyHeight((x + m) And m, y)) * 4
			dy# = (JourneyHeight(x, (y + 1) And m) - JourneyHeight(x, (y + m) And m)) * 4
			l# = Sqr(dx * dx + dy * dy + 1)
			WritePixelFast x, y, JourneyRGB(128 - dx / l * 127, 128 + dy / l * 127, 128 + 127 / l), bn
			a = 255 * (0.5 + 0.5 * JourneyHeight(x, y))
			WritePixelFast x, y, JourneyRGB(a, a, a), ba
		Next
	Next
	UnlockBuffer bn : UnlockBuffer ba
	JourneyNormalBlend nm
	JourneyMatTex(kind, 0) = nm
	JourneyMatTex(kind, 1) = JourneyTexture(kind, size)
	JourneyMatTex(kind, 2) = ao
	JourneyMatSize(kind) = size
End Function

; Gives ent the three layers of a material (size a power of two up to 256), with its textures scaled by u, v.
Function JourneyMaterialApply(ent, kind, size, u#, v#)
	JourneyMaterial kind, size
	For layer = 0 To 2
		ScaleTexture JourneyMatTex(kind, layer), u, v
		EntityTexture ent, JourneyMatTex(kind, layer), 0, layer
	Next
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Cameras and lights.

; The scene pivot: everything of a segment is under it, except the cameras and what is on them (the HUD, the weapon). The segment
; makes it first (JourneySceneCreate, SegmentCreate does), ClearWorld frees it. Hiding it hides the scene, as games do it for
; cameras that should not see the world (post-processing, render targets).
Global JourneyScene
; Sectors, as Blitz3D games keep what is far from the origin precise with float positions: the scene's own coordinates can be far
; out, but JourneyOrigin moves the scene so that the point JourneyOrX, JourneyOrY, JourneyOrZ of it is at 0, 0, 0, and everything
; near the player is near the origin. JourneyFree is a pivot of the scene that stays at the origin: what is placed in coordinates of
; the world (the particles) hangs from it.
Global JourneyFree, JourneyOrX#, JourneyOrY#, JourneyOrZ#

Function JourneySceneCreate()
	JourneyScene = CreatePivot()
	JourneyFree = CreatePivot(JourneyScene)
	JourneyOrX = 0 : JourneyOrY = 0 : JourneyOrZ = 0
End Function


Function JourneyCamera(r, g, b, far#)
	cam = CreateCamera()
	CameraRange cam, 0.5, far
	CameraClsColor cam, r, g, b
	Return cam
End Function

; Turns ent to look along dx, dz (a direction on the ground), pitch degrees down.
Function JourneyFace(ent, dx#, dz#, pitch#)
	RotateEntity ent, pitch, -ATan2(dx, dz), 0
End Function

Function JourneyFog(cam, r, g, b, near#, far#)
	CameraFogMode cam, 1
	CameraFogColor cam, r, g, b
	CameraFogRange cam, near, far
End Function

Global JourneySunLight
Function JourneySun(pitch#, yaw#)
	light = CreateLight(1, JourneyScene)
	RotateEntity light, pitch, yaw, 0
	JourneySunLight = light
	Return light
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Models: glTF files in benchmarks/assets/journey (made by journey_assets.py, see CREDITS.md there); the runner passes the folder as
; BENCH_ASSETS. A model is loaded once and hidden, and copied with CopyEntity where it is used.

Global JourneyAssets$ = Env$("BENCH_ASSETS", "assets/journey/")
Global JourneyWalkFrames# = 32

; A scanned model (Poly Haven) standing on y = 0 and size wide at its widest.
Function JourneyScan(name$, size#)
	m = JourneyModel(name$, False)
	low# = 1000000000.0
	For i = 1 To CountSurfaces(m)
		surf = GetSurface(m, i)
		For v = 0 To CountVertices(surf) - 1
			If VertexY(surf, v) < low Then low = VertexY(surf, v)
		Next
	Next
	PositionMesh m, 0, -low, 0
	w# = MeshWidth(m)
	If MeshDepth(m) > w Then w = MeshDepth(m)
	ScaleMesh m, size / w, size / w, size / w
	Return m
End Function

Function JourneyModel(name$, animated)
	file$ = JourneyAssets$ + JourneyModelFile$(name$)
	If animated Then m = LoadAnimMesh(file$) Else m = LoadMesh(file$)
	If m = 0 Then RuntimeError "Could not load " + file$
	If animated Then JourneyModelSequences m, file$
	HideEntity m
	Return m
End Function

; Colours ent and every mesh under it (a loaded model is a tree of entities, EntityColor only colours the one it is given).
Function JourneyTint(ent, r, g, b)
	If EntityClass$(ent) = "Mesh" Then EntityColor ent, r, g, b
	For c = 1 To CountChildren(ent)
		JourneyTint GetChild(ent, c), r, g, b
	Next
End Function

; The person who walks everywhere (CesiumMan, a walk of 2 seconds); JourneyWalkSpeed turns a speed on the ground into the speed of its
; animation, so that its feet keep up.
Function JourneyWalker()
	m = JourneyModel("cesiumman.glb", True)
	JourneyWalkFrames = AnimLength(m)
	If JourneyWalkFrames < 1 Then JourneyWalkFrames = 32
	Return m
End Function

Function JourneyWalkSpeed#(speed#)
	Return speed * JourneyWalkFrames / 4.0
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Files a journey writes at the start, next to the program, and removes at the end.

Const JOURNEY_STEP$ = "journey_step.wav"
Const JOURNEY_DRIP$ = "journey_drip.wav"
Const JOURNEY_STREAM$ = "journey_stream.wav"
Const JOURNEY_HUM$ = "journey_hum.wav"

; A .wav file of samples 16-bit mono samples at 22050 Hz: kind 1 a step (a soft heel and toe: muffled noise over a low thud), 2 a drip (a falling tone), 3 running water (a
; loop of soft noise), 4 a hum (a loop of a low tone).
Function JourneyWriteWav(name$, kind, samples)
	file = WriteFile(name$)
	WriteByte file, Asc("R") : WriteByte file, Asc("I") : WriteByte file, Asc("F") : WriteByte file, Asc("F")
	WriteInt file, 36 + samples * 2
	WriteByte file, Asc("W") : WriteByte file, Asc("A") : WriteByte file, Asc("V") : WriteByte file, Asc("E")
	WriteByte file, Asc("f") : WriteByte file, Asc("m") : WriteByte file, Asc("t") : WriteByte file, Asc(" ")
	WriteInt file, 16 : WriteShort file, 1 : WriteShort file, 1 : WriteInt file, 22050 : WriteInt file, 44100
	WriteShort file, 2 : WriteShort file, 16
	WriteByte file, Asc("d") : WriteByte file, Asc("a") : WriteByte file, Asc("t") : WriteByte file, Asc("a")
	WriteInt file, samples * 2
	prev# = 0
	For i = 0 To samples - 1
		t# = Float(i) / samples
		Select kind
			Case 1
				sec# = Float(i) / 22050
				prev = prev + (BenchRnd(-1, 1) - prev) * 0.08
				env# = Exp(-sec * 45)
				If sec > 0.05 Then env = env + Exp(-(sec - 0.05) * 60) * 0.6
				attack# = sec * 300
				If attack > 1 Then attack = 1
				v# = (prev * 2.5 * env + Sin(sec * 85 * 360) * Exp(-sec * 35) * 0.5) * attack * 0.6
			Case 2 : v# = Sin(i * (1200 - 800 * t) * 360.0 / 22050) * (1 - t)
			Case 3 : prev = prev * 0.9 + BenchRnd(-1, 1) * 0.1 : v# = prev * 3
			Case 4 : v# = Sin(i * 110 * 360.0 / 22050) * 0.5 + Sin(i * 220 * 360.0 / 22050) * 0.2
		End Select
		WriteShort file, Int(v * 12000) And $FFFF
	Next
	CloseFile file
End Function

Function JourneyMakeAssets()
	JourneyMakeLattice()
	saved = BenchState
	BenchSeedRnd 2
	JourneyWriteWav JOURNEY_STEP$, 1, 3300
	JourneyWriteWav JOURNEY_DRIP$, 2, 3300
	JourneyWriteWav JOURNEY_STREAM$, 3, 22050
	JourneyWriteWav JOURNEY_HUM$, 4, 22050
	BenchState = saved
End Function

Function JourneyCleanupFiles()
	DeleteFile JOURNEY_STEP$
	DeleteFile JOURNEY_DRIP$
	DeleteFile JOURNEY_STREAM$
	DeleteFile JOURNEY_HUM$
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Sounds: loaded per scene (JourneyFreeCommon frees them) and only with BENCH_AUDIO=1, otherwise 0, which JourneyEmit ignores.

Type JourneySound
	Field ref
End Type

Global JourneySoundsPlayed = 0

Function JourneyLoadSound(name$, looped)
	If JourneyAudio = 0 Then Return 0
	snd = Load3DSound(name$)
	If snd = 0 Then Return 0
	If looped Then LoopSound snd
	t.JourneySound = New JourneySound
	t\ref = snd
	Return snd
End Function

Type JourneyChannel
	Field ref
End Type

Function JourneyDropChannels()
	For c.JourneyChannel = Each JourneyChannel
		If ChannelPlaying(c\ref) = 0 Then Delete c
	Next
End Function

; Plays snd from entity. The channel is kept, so that it is stopped with the segment; finished ones are dropped every 64 sounds.
Function JourneyEmit(snd, entity)
	If snd = 0 Then Return 0
	JourneySoundsPlayed = JourneySoundsPlayed + 1
	If (JourneySoundsPlayed Mod 64) = 0 Then JourneyDropChannels()
	channel = EmitSound(snd, entity)
	If channel <> 0 Then
		c.JourneyChannel = New JourneyChannel
		c\ref = channel
	EndIf
	Return channel
End Function

; A footstep of the player (player True) or of someone else from entity. The script is stepped by frames, not by time, so the steps
; are spaced in real time instead: the player's 380 ms apart, the others' at most one every 90 ms. That makes them independent of the
; frame rate, and they are not counted in JourneySoundsPlayed, which must not depend on time. Each step is a little higher or lower and
; louder or softer than the one before.
Global JourneyStepPlayer, JourneyStepOther, JourneySteps

Function JourneyStep(snd, entity, player)
	If snd = 0 Then Return 0
	now = MilliSecs()
	If player Then
		If now - JourneyStepPlayer < 380 Then Return 0
		JourneyStepPlayer = now
	Else
		If now - JourneyStepOther < 90 Then Return 0
		JourneyStepOther = now
	EndIf
	JourneySteps = JourneySteps + 1
	If (JourneySteps Mod 64) = 0 Then JourneyDropChannels()
	channel = EmitSound(snd, entity)
	If channel = 0 Then Return 0
	c.JourneyChannel = New JourneyChannel
	c\ref = channel
	k = (JourneySteps * 37) Mod 29
	ChannelPitch channel, 22050 * (0.85 + k * 0.01)
	ChannelVolume channel, 0.45 + (k Mod 7) * 0.05
	Return channel
End Function

Function JourneyListener(cam)
	If JourneyAudio = 0 Then Return
	CreateListener cam, 1, 1, 1
End Function

Function JourneyResetCommon()
	JourneySoundsPlayed = 0
	AmbientLight 80, 80, 80
End Function

Function JourneyFreeCommon()
	For c.JourneyChannel = Each JourneyChannel
		If ChannelPlaying(c\ref) Then StopChannel c\ref
		Delete c
	Next
	JourneyFreeAudio()
	For t.JourneySound = Each JourneySound
		FreeSound t\ref
		Delete t
	Next
	For p.JourneyPs = Each JourneyPs
		Delete p
	Next
	JourneyPsUsed = 0
	For k = 0 To JOURNEY_KINDS
		JourneyMatTex(k, 0) = 0 : JourneyMatTex(k, 1) = 0 : JourneyMatTex(k, 2) = 0 : JourneyMatSize(k) = 0
	Next
End Function

; surf, or a new surface of mesh when verts more vertices or tris more triangles would not fit into surf (JourneySurfaceMax).
Function JourneySurfaceRoom(mesh, surf, verts, tris)
	max = JourneySurfaceMax()
	If CountVertices(surf) + verts > max Or CountTriangles(surf) + tris > max Then Return CreateSurface(mesh)
	Return surf
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Particle systems that are one mesh each, the way games did it in Blitz3D: every particle is a quad of the one surface, and every frame
; the CPU moves the particles and writes the four corners of every quad, turned to the camera, with VertexCoords and fades it with
; VertexColor. The particles of all systems live in one set of arrays, each system has its range.

Const JOURNEY_PS_MAX = 200000
Dim JourneyPx#(JOURNEY_PS_MAX - 1), JourneyPy#(JOURNEY_PS_MAX - 1), JourneyPz#(JOURNEY_PS_MAX - 1)
Dim JourneyPvx#(JOURNEY_PS_MAX - 1), JourneyPvy#(JOURNEY_PS_MAX - 1), JourneyPvz#(JOURNEY_PS_MAX - 1)
Dim JourneyPlife(JOURNEY_PS_MAX - 1)
Global JourneyPsUsed = 0

Type JourneyPs
	Field mesh, surf
	Field quads                        ; quads per surface (all in one unless JourneySurfaceMax says otherwise)
	Field base, cap, nextfree
	Field life, size#, grow#, gravity#
	Field r, g, b
	Field alive
	Field alpha#, fadein               ; alpha at its most (1), and fading in as well as out (False: only out)
	Field warm                         ; haze: already filled the air around the camera once
	Field cx#, cy#, cz#                ; where the mesh goes next frame: the middle of the particles that lived this frame
End Type

; A system of cap particles that live life frames, size units big (growing by grow per frame), falling by gravity per frame squared.
; blend is 1 (alpha) or 3 (added).
Function JourneyPsCreate.JourneyPs(cap, tex, blend, life, size#, grow#, gravity#, r, g, b)
	If JourneyPsUsed + cap > JOURNEY_PS_MAX Then cap = JOURNEY_PS_MAX - JourneyPsUsed
	ps.JourneyPs = New JourneyPs
	ps\base = JourneyPsUsed : ps\cap = cap : JourneyPsUsed = JourneyPsUsed + cap
	ps\life = life : ps\size = size : ps\grow = grow : ps\gravity = gravity
	ps\r = r : ps\g = g : ps\b = b
	ps\alpha = 1
	ps\mesh = CreateMesh(JourneyFree)
	ps\quads = JourneySurfaceMax() / 4
	If ps\quads > cap Then ps\quads = cap
	If ps\quads < 1 Then ps\quads = 1
	For i = 0 To cap - 1
		If i Mod ps\quads = 0 Then surf = CreateSurface(ps\mesh)
		v = AddVertex(surf, 0, 0, 0, 0, 0)
		AddVertex surf, 0, 0, 0, 1, 0
		AddVertex surf, 0, 0, 0, 1, 1
		AddVertex surf, 0, 0, 0, 0, 1
		AddTriangle surf, v, v + 1, v + 2
		AddTriangle surf, v, v + 2, v + 3
		JourneyPlife(ps\base + i) = 0
	Next
	ps\surf = GetSurface(ps\mesh, 1)
	EntityTexture ps\mesh, tex
	EntityFX ps\mesh, 1 + 2 + 16 + 32
	EntityBlend ps\mesh, blend
	; The quads move every frame: the bounds of the mesh would be stale, so the mesh is never culled.
	MeshCullBox ps\mesh, -100000, -100000, -100000, 200000, 200000, 200000
	Return ps
End Function

; Moves the scene so that its point x, y, z is at the origin. What is kept in coordinates of the world moves with it: the particles
; here; the caller moves its cameras and the rest of its own (by the returned shift, JourneyShiftX/Y/Z).
Global JourneyShiftX#, JourneyShiftY#, JourneyShiftZ#
Function JourneyOrigin(x#, y#, z#)
	dx# = JourneyOrX - x : dy# = JourneyOrY - y : dz# = JourneyOrZ - z
	JourneyShiftX = dx : JourneyShiftY = dy : JourneyShiftZ = dz
	If dx = 0 And dy = 0 And dz = 0 Then Return False
	JourneyOrX = x : JourneyOrY = y : JourneyOrZ = z
	PositionEntity JourneyScene, -x, -y, -z
	PositionEntity JourneyFree, x, y, z
	For i = 0 To JourneyPsUsed - 1
		JourneyPx(i) = JourneyPx(i) + dx : JourneyPy(i) = JourneyPy(i) + dy : JourneyPz(i) = JourneyPz(i) + dz
	Next
	For ps.JourneyPs = Each JourneyPs
		ps\cx = ps\cx + dx : ps\cy = ps\cy + dy : ps\cz = ps\cz + dz
		PositionEntity ps\mesh, ps\cx, ps\cy, ps\cz
	Next
	Return True
End Function

; Starts count particles at x, y, z, going up at speed with spread to the sides.
; Haze around the camera: large faint sprites that live 300 frames, emitted within radius of the camera (x and z) between heights
; y0 and y1, so that the air near the player always holds them. Their cost is overdraw, so a segment sizes them by its detail.
Function JourneyHazeCreate.JourneyPs(count, size#, r, g, b, alpha#)
	ps.JourneyPs = JourneyPsCreate(count, JourneyTexture(TEX_PARTICLE, 64), 1, 300, size, 0.003, 0, r, g, b)
	ps\alpha = alpha : ps\fadein = True
	Return ps
End Function

Function JourneyHazeStep(ps.JourneyPs, cam, radius#, y0#, y1#)
	; The first step fills the air, so the haze is already there when the timed frames start.
	steps = 1
	If ps\warm = False Then ps\warm = True : steps = 300
	x# = EntityX(cam, True) : z# = EntityZ(cam, True)
	For f = 1 To steps
		For k = 1 To ps\cap / 300 + 1
			JourneyPsEmit ps, 1, x + BenchRnd(-radius, radius), BenchRnd(y0, y1), z + BenchRnd(-radius, radius), 0.003, 0.0005
		Next
		; The haze moves with the camera: a particle that falls more than radius behind on x or z wraps around to the other side,
		; so the camera never walks out of it (they live 300 frames, far longer than it takes to walk through them).
		For n = 0 To ps\cap - 1
			i = ps\base + n
			If JourneyPx(i) - x > radius Then JourneyPx(i) = JourneyPx(i) - 2 * radius
			If JourneyPx(i) - x < -radius Then JourneyPx(i) = JourneyPx(i) + 2 * radius
			If JourneyPz(i) - z > radius Then JourneyPz(i) = JourneyPz(i) - 2 * radius
			If JourneyPz(i) - z < -radius Then JourneyPz(i) = JourneyPz(i) + 2 * radius
		Next
		JourneyPsUpdate ps, cam
	Next
End Function

Function JourneyPsEmit(ps.JourneyPs, count, x#, y#, z#, spread#, speed#)
	For n = 1 To count
		i = ps\base + ps\nextfree
		ps\nextfree = (ps\nextfree + 1) Mod ps\cap
		JourneyPx(i) = x : JourneyPy(i) = y : JourneyPz(i) = z
		JourneyPvx(i) = BenchRnd(-spread, spread) : JourneyPvy(i) = speed * BenchRnd(0.6, 1.0) : JourneyPvz(i) = BenchRnd(-spread, spread)
		JourneyPlife(i) = ps\life
	Next
End Function

; Moves the particles one frame and writes every quad, turned to cam. Dead particles become quads of size 0.
Function JourneyPsUpdate(ps.JourneyPs, cam)
	TFormVector 1, 0, 0, cam, 0
	rx# = TFormedX() : ry# = TFormedY() : rz# = TFormedZ()
	TFormVector 0, 1, 0, cam, 0
	ux# = TFormedX() : uy# = TFormedY() : uz# = TFormedZ()
	surf = ps\surf
	; See-through meshes are drawn from far to near by where the entity is, not by where its quads are. A mesh left at 0, 0, 0 was drawn
	; in front of or behind the rest of the scene by how far the camera was from the middle of the world, so the mesh sits in the
	; middle of its particles and the quads are written around it. It is last frame's middle, so it costs no second walk over them.
	PositionEntity ps\mesh, ps\cx, ps\cy, ps\cz
	ox# = ps\cx : oy# = ps\cy : oz# = ps\cz
	sx# = 0 : sy# = 0 : sz# = 0
	alive = 0
	v = -4
	For n = 0 To ps\cap - 1
		i = ps\base + n
		v = v + 4
		If v >= ps\quads * 4 Then surf = GetSurface(ps\mesh, n / ps\quads + 1) : v = 0
		If JourneyPlife(i) > 0 Then
			alive = alive + 1
			JourneyPlife(i) = JourneyPlife(i) - 1
			JourneyPvy(i) = JourneyPvy(i) - ps\gravity
			JourneyPx(i) = JourneyPx(i) + JourneyPvx(i) : JourneyPy(i) = JourneyPy(i) + JourneyPvy(i) : JourneyPz(i) = JourneyPz(i) + JourneyPvz(i)
			age# = 1.0 - Float(JourneyPlife(i)) / ps\life
			s# = ps\size + ps\grow * (ps\life - JourneyPlife(i))
			x# = JourneyPx(i) : y# = JourneyPy(i) : z# = JourneyPz(i)
			sx = sx + x : sy = sy + y : sz = sz + z
			x = x - ox : y = y - oy : z = z - oz
			VertexCoords surf, v, x - (rx - ux) * s, y - (ry - uy) * s, z - (rz - uz) * s
			VertexCoords surf, v + 1, x + (rx + ux) * s, y + (ry + uy) * s, z + (rz + uz) * s
			VertexCoords surf, v + 2, x + (rx - ux) * s, y + (ry - uy) * s, z + (rz - uz) * s
			VertexCoords surf, v + 3, x - (rx + ux) * s, y - (ry + uy) * s, z - (rz + uz) * s
			If ps\fadein Then a# = Sin(age * 180) * ps\alpha Else a# = (1 - age) * ps\alpha
			For k = 0 To 3
				VertexColor surf, v + k, ps\r, ps\g, ps\b, a
			Next
		ElseIf JourneyPlife(i) = 0 Then
			; Collapsed once when it dies, then left alone.
			JourneyPlife(i) = -1
			For k = 0 To 3
				VertexCoords surf, v + k, 0, -10000, 0
			Next
		EndIf
	Next
	ps\alive = alive
	If alive > 0 Then ps\cx = sx / alive : ps\cy = sy / alive : ps\cz = sz / alive
	Return alive
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Scripted camera paths: keys at points u of the segment (0 to 1) with a position, a turn (yaw) and a tilt (pitch), blended smoothly
; between the keys. A key that repeats the one before is a stop (the player looks around, picks something up).

Const PATH_KEYS = 96
Dim PathU#(PATH_KEYS - 1), PathX#(PATH_KEYS - 1), PathY#(PATH_KEYS - 1), PathZ#(PATH_KEYS - 1), PathYaw#(PATH_KEYS - 1), PathPitch#(PATH_KEYS - 1)
Global PathCount, PathLinear
Global PathSpeed#, PathLastX#, PathLastZ#

Function PathClear()
	PathCount = 0
	PathSpeed = 0
	PathLinear = False
End Function

Function PathKey(u#, x#, y#, z#, yaw#, pitch#)
	If PathCount >= PATH_KEYS Then Return
	PathU(PathCount) = u : PathX(PathCount) = x : PathY(PathCount) = y : PathZ(PathCount) = z
	PathYaw(PathCount) = yaw : PathPitch(PathCount) = pitch
	PathCount = PathCount + 1
End Function

; Moves ent to where the path is at u. PathSpeed is how far it moved on the ground since the last call.
Function PathApply(ent, u#)
	If PathCount = 0 Then Return
	i = 0
	While i < PathCount - 2 And u > PathU(i + 1)
		i = i + 1
	Wend
	If PathCount = 1 Or u <= PathU(0) Then
		t# = 0
	ElseIf u >= PathU(PathCount - 1) Then
		i = PathCount - 2 : t# = 1
	Else
		t# = (u - PathU(i)) / (PathU(i + 1) - PathU(i))
	EndIf
	; Eased between keys (a stop at every key), or with PathLinear at an even speed through them.
	If PathLinear = False Then t = t * t * (3 - 2 * t)
	j = i + 1
	If j >= PathCount Then j = i
	x# = PathX(i) + (PathX(j) - PathX(i)) * t
	y# = PathY(i) + (PathY(j) - PathY(i)) * t
	z# = PathZ(i) + (PathZ(j) - PathZ(i)) * t
	dyaw# = PathYaw(j) - PathYaw(i)
	dyaw = dyaw - Floor((dyaw + 180) / 360) * 360
	PositionEntity ent, x, y, z
	RotateEntity ent, PathPitch(i) + (PathPitch(j) - PathPitch(i)) * t, PathYaw(i) + dyaw * t, 0
	PathSpeed = Sqr((x - PathLastX) * (x - PathLastX) + (z - PathLastZ) * (z - PathLastZ))
	PathLastX = x : PathLastZ = z
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Audio effects and air absorption (the effects are BlitzLLVM only, see journey_llvm.bi). Effects on the master bus are kept here and
; freed with the segment; sounds that travel through air get a low-pass filter whose frequency falls with their distance.

Type JourneyFx
	Field ref
End Type

Type JourneyVoice
	Field channel, entity, fx
End Type

Global JourneyVoices

Function JourneyKeepFx(fx)
	If fx = 0 Then Return 0
	e.JourneyFx = New JourneyFx
	e\ref = fx
	Return fx
End Function

; Plays snd from entity with air absorption.
Function JourneyEmitAir(snd, entity)
	channel = JourneyEmit(snd, entity)
	If channel = 0 Then Return 0
	fx = JourneyChannelLowpass(channel)
	If fx <> 0 Then
		v.JourneyVoice = New JourneyVoice
		v\channel = channel : v\entity = entity : v\fx = fx
	EndIf
	Return channel
End Function

; Every frame: the filters of the sounds that travel through air follow their distance to the listener; finished sounds are dropped.
Function JourneyAudioUpdate(listener)
	JourneyVoices = 0
	For v.JourneyVoice = Each JourneyVoice
		If ChannelPlaying(v\channel) = 0 Then
			Delete v
		Else
			d# = EntityDistance(v\entity, listener)
			JourneyLowpassFrequency v\fx, 20000.0 / (1 + d * 0.06)
			JourneyVoices = JourneyVoices + 1
		EndIf
	Next
End Function

Function JourneyFreeAudio()
	For e.JourneyFx = Each JourneyFx
		JourneyFreeEffect e\ref
		Delete e
	Next
	Delete Each JourneyVoice
End Function

; A key that looks from x, y, z at tx, ty, tz.
Function PathLook(u#, x#, y#, z#, tx#, ty#, tz#)
	dx# = tx - x : dy# = ty - y : dz# = tz - z
	PathKey u, x, y, z, -ATan2(dx, dz), -ATan2(dy, Sqr(dx * dx + dz * dz))
End Function

; Events of a script: EventFrom and EventTo are the u of the last frame and of this one; Event(t) is True in the one frame that passes t.
Global EventFrom#, EventTo#

Function EventStep(u#)
	EventFrom = EventTo : EventTo = u
	If u = 0 Then EventFrom = -1
End Function

Function Event(t#)
	Return EventFrom < t And t <= EventTo
End Function

Function Between(t0#, t1#)
	Return EventTo >= t0 And EventTo < t1
End Function

; 0 before t0, 1 after t1, a smooth blend between.
Function Blend#(t0#, t1#)
	If EventTo <= t0 Then Return 0
	If EventTo >= t1 Then Return 1
	t# = (EventTo - t0) / (t1 - t0)
	Return t * t * (3 - 2 * t)
End Function

; A box (CreateCube scaled to w x h x d, with its base at y) in a colour, as furniture is made of.
Function JourneyBox(parent, x#, y#, z#, w#, h#, d#, r, g, b)
	e = CreateCube(parent)
	ScaleEntity e, w / 2, h / 2, d / 2
	PositionEntity e, x, y + h / 2, z
	EntityColor e, r, g, b
	Return e
End Function
