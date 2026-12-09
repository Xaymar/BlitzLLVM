; The original Blitz3D side of the journeys (rpg.bb, space.bb): the same functions as journey_llvm.bi with what the original has, and
; stand-ins for the commands of BlitzLLVM that the journeys use and the original does not have. The runner copies it next to the
; journey as journey_compiler.bi. The journeys are made for BlitzLLVM; this is only so that the original can be compared at all, so
; what it draws and does differs where it has to:
; - models: the .b3d files that journey_b3d.py makes from the glTF files (no normal maps);
; - render targets: the sky of the sewer is drawn into the back buffer and copied into its texture (CopyRect); a camera that draws
;   into a texture (SetCameraBuffer: the cube map of the ship, the warm-up camera) draws into the back buffer instead, where the
;   cameras after it draw over it; post-processing is off (journey.py passes BENCH_POST=0);
; - audio effects (reverb, echo, low-pass): none;
; - physics (Jolt in BlitzLLVM): a stand-in that lets bodies fall and stop on boxes, without bodies hitting each other;
; - EntityCrossFade: the second model fades in with EntityAlpha (alpha blended, where BlitzLLVM dithers).

; Texture flags of a texture that a camera renders into: the original has none, it is copied into (CopyRect) from the back buffer.
Function JourneyTargetFlags()
	Return 1 + 256
End Function

; Renders the world as seen by cam into tex (size x size): into the back buffer, then copied into the texture.
Function JourneyRenderToTexture(cam, tex, size)
	CameraViewport cam, 0, 0, size, size
	RenderWorld
	CopyRect 0, 0, size, size, 0, 0, BackBuffer(), TextureBuffer(tex)
End Function

; The most vertices or triangles one surface may have: the original (Direct3D 7, 16-bit indices) crashes in RenderWorld on a surface
; with more than 65535 of either, so meshes that would be bigger are made of several surfaces.
Function JourneySurfaceMax()
	Return 65535
End Function

; A normal map layer (TextureBlend 6 in BlitzLLVM): the original has no normal maps, the layer is left out (blend 0).
Function JourneyNormalBlend(tex)
	TextureBlend tex, 0
End Function

; The file of a model of benchmarks/assets/journey: its .b3d (journey.py passes the folder of the .b3d files as BENCH_ASSETS).
Function JourneyModelFile$(name$)
	Return Replace$(name$, ".glb", ".b3d")
End Function

; The animations of a model that has more than one (the fox): journey_b3d.py writes their first and last frames into <name>.seq,
; one line each, made into sequences 1, 2, ... as BlitzLLVM makes them from the glTF animations.
Function JourneyModelSequences(m, file$)
	file$ = Replace$(file$, ".b3d", ".seq")
	If FileType(file$) <> 1 Then Return
	f = ReadFile(file$)
	While Not Eof(f)
		l$ = Trim$(ReadLine$(f))
		at = Instr(l$, " ")
		If at > 0 Then ExtractAnimSeq m, Int(Left$(l$, at - 1)), Int(Mid$(l$, at + 1))
	Wend
	CloseFile f
End Function

; A picture of the screen (--shots): the original saves only .bmp.
Function JourneySaveShot(file$)
	SaveBuffer BackBuffer(), Replace$(file$, ".webp", ".bmp")
End Function

; Audio effects: the original has none.
Function JourneyReverb(size#, mix#)
	Return 0
End Function

Function JourneyEcho(delay#, feedback#, mix#)
	Return 0
End Function

Function JourneyEffectParam(fx, param, value#, fade_ms)
End Function

Function JourneyFreeEffect(fx)
End Function

Function JourneyChannelLowpass(channel)
	Return 0
End Function

Function JourneyLowpassFrequency(fx, hz#)
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; Stand-ins for commands of BlitzLLVM, with the same names and parameters.

; A camera that draws into a texture: here into the back buffer, at its viewport (the cameras after it draw over it).
Function SetCameraBuffer(camera, buffer)
End Function

; Two models of the same thing (levels of detail), amount 0 the first, 1 the second: the second fades in over the first.
Function EntityCrossFade(near, far, amount#)
	If amount < 0 Then amount = 0
	If amount > 1 Then amount = 1
	If amount >= 1 Then JourneyAlphaTree near, 0 Else JourneyAlphaTree near, 1
	JourneyAlphaTree far, amount
End Function

Function JourneyAlphaTree(ent, alpha#)
	If EntityClass$(ent) = "Mesh" Then EntityAlpha ent, alpha
	For c = 1 To CountChildren(ent)
		JourneyAlphaTree GetChild(ent, c), alpha
	Next
End Function

; Physics: bodies are pivots (the models hang from them). Dynamic bodies (motion 3) fall and stop on boxes that are not dynamic;
; a dynamic body is a box (shape 1, half sizes a, b, c), a sphere (2, radius a) or an upright cylinder (5, radius a, half height b).
; Bodies do not hit each other, and they do not tip over.
Type JourneyBody
	Field ent, shape, motion
	Field hx#, hy#, hz#
	Field vx#, vy#, vz#, ax#, ay#, az#
End Type

Global JourneyGravity# = -9.81
; The boxes that bodies stop on (bodies that are not dynamic), so that a dynamic body only looks at those.
Const JOURNEY_SOLIDMAX = 64
Dim JourneySolid.JourneyBody(JOURNEY_SOLIDMAX)
Global JourneySolids = 0

Function JourneySolidsFind()
	JourneySolids = 0
	For s.JourneyBody = Each JourneyBody
		If s\motion <> 3 And s\shape = 1 And JourneySolids <= JOURNEY_SOLIDMAX Then
			JourneySolid(JourneySolids) = s
			JourneySolids = JourneySolids + 1
		EndIf
	Next
End Function

Function JourneyBodyOf.JourneyBody(ent)
	Return Object.JourneyBody(Int(EntityName$(ent)))
End Function

Function PhysicsGravity(x#, y#, z#, world = 0)
	JourneyGravity = y
End Function

Function PhysicsDeterministic(enable, world = 0)
End Function

Function CreatePhysicsBody(shape, motion, sizeA#, sizeB#, sizeC#, parent = 0, world = 0)
	b.JourneyBody = New JourneyBody
	b\ent = CreatePivot(parent)
	NameEntity b\ent, Handle(b)
	b\shape = shape : b\motion = motion
	Select shape
		Case 1 : b\hx = sizeA : b\hy = sizeB : b\hz = sizeC
		Case 5 : b\hx = sizeA : b\hy = sizeB : b\hz = sizeA
		Default : b\hx = sizeA : b\hy = sizeA : b\hz = sizeA
	End Select
	If motion <> 3 And shape = 1 Then JourneySolidsFind()
	Return b\ent
End Function

Function PhysicsBodyMotion(entity, motion)
	b.JourneyBody = JourneyBodyOf(entity)
	If b <> Null Then b\motion = motion : JourneySolidsFind()
End Function

Function PhysicsMass(entity, kilograms#)
End Function

Function PhysicsLinearVelocity(entity, x#, y#, z#, glob = 0)
	b.JourneyBody = JourneyBodyOf(entity)
	If b <> Null Then b\vx = x : b\vy = y : b\vz = z
End Function

Function PhysicsAngularVelocity(entity, x#, y#, z#, glob = 0)
	b.JourneyBody = JourneyBodyOf(entity)
	If b <> Null Then b\ax = x : b\ay = y : b\az = z
End Function

Function PhysicsUpdate(deltaTime# = 0, world = 0)
	If deltaTime <= 0 Then deltaTime = 1.0 / 60
	For b.JourneyBody = Each JourneyBody
		If b\motion = 3 Then
			b\vy = b\vy + JourneyGravity * deltaTime
			x# = EntityX(b\ent, True) + b\vx * deltaTime
			y# = EntityY(b\ent, True) + b\vy * deltaTime
			z# = EntityZ(b\ent, True) + b\vz * deltaTime
			For i = 0 To JourneySolids - 1
				s.JourneyBody = JourneySolid(i)
				If s <> Null Then
					sx# = EntityX(s\ent, True) : sy# = EntityY(s\ent, True) : sz# = EntityZ(s\ent, True)
					px# = b\hx + s\hx - Abs(x - sx)
					py# = b\hy + s\hy - Abs(y - sy)
					pz# = b\hz + s\hz - Abs(z - sz)
					If px > 0 And py > 0 And pz > 0 Then
						; Out along the axis it is least deep in.
						If py <= px And py <= pz Then
							If y > sy Then y = y + py Else y = y - py
							b\vy = -b\vy * 0.2 : b\vx = b\vx * 0.7 : b\vz = b\vz * 0.7
							b\ax = b\ax * 0.5 : b\ay = b\ay * 0.5 : b\az = b\az * 0.5
						ElseIf px <= pz Then
							If x > sx Then x = x + px Else x = x - px
							b\vx = -b\vx * 0.2
						Else
							If z > sz Then z = z + pz Else z = z - pz
							b\vz = -b\vz * 0.2
						EndIf
					EndIf
				EndIf
			Next
			PositionEntity b\ent, x, y, z, True
			If b\ax <> 0 Or b\ay <> 0 Or b\az <> 0 Then TurnEntity b\ent, b\ax * deltaTime, b\ay * deltaTime, b\az * deltaTime
		ElseIf b\motion = 2 Then
			TranslateEntity b\ent, b\vx * deltaTime, b\vy * deltaTime, b\vz * deltaTime, True
		EndIf
	Next
End Function
