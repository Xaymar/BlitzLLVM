; Loading in the flight: what a later part of the journey shows for the first time (models, their textures) is drawn once, one
; model per frame, by a small camera far away into a texture of its own, while the segments before it run. So its first frame in
; view does not upload it all at once. Games hide this behind a long elevator ride; here it rides along with the frames that are
; timed, a little each.

Const SP_WARMMAX = 128
Const SP_WARMY# = 3000000.0             ; where the models are drawn: far beyond every other camera's range

Global sp_warmcam, sp_warmtex, sp_warmpiv, sp_warmn, sp_warmi, sp_warmcopy, sp_warmed
Dim SpWarmEnt(SP_WARMMAX - 1)

Function SpWarmCreate()
	sp_warmtex = CreateTexture(64, 64, 1 + 256 + 4096)
	sp_warmcam = CreateCamera()
	CameraViewport sp_warmcam, 0, 0, 64, 64
	CameraRange sp_warmcam, 0.5, 20000
	CameraClsColor sp_warmcam, 0, 0, 0
	EntityOrder sp_warmcam, 45
	SetCameraBuffer sp_warmcam, TextureBuffer(sp_warmtex)
	CameraProjMode sp_warmcam, 0
	sp_warmpiv = CreatePivot(JourneyScene)
	PositionEntity sp_warmpiv, 0, SP_WARMY, 0
	sp_warmn = 0 : sp_warmi = 0 : sp_warmcopy = 0 : sp_warmed = 0
End Function

; A model to draw once before it is needed (in the order they are added).
Function SpWarmAdd(ent)
	If ent = 0 Or sp_warmn >= SP_WARMMAX Then Return
	SpWarmEnt(sp_warmn) = ent
	sp_warmn = sp_warmn + 1
End Function

; Every frame: the copy of last frame goes, the next model is drawn.
Function SpWarmStep()
	If sp_warmcopy <> 0 Then FreeEntity sp_warmcopy : sp_warmcopy = 0
	If sp_warmi >= sp_warmn Then
		JourneyLayerMode sp_warmcam, 0
		Return
	EndIf
	src = SpWarmEnt(sp_warmi)
	sp_warmi = sp_warmi + 1
	sp_warmcopy = CopyEntity(src, sp_warmpiv)
	PositionEntity sp_warmcopy, 0, 0, 0
	ShowEntity sp_warmcopy
	size# = 10
	If EntityClass$(src) = "Mesh" Then
		size = MeshWidth(src)
		If MeshHeight(src) > size Then size = MeshHeight(src)
		If MeshDepth(src) > size Then size = MeshDepth(src)
		If size < 1 Then size = 1
	EndIf
	PositionEntity sp_warmcam, 0, SP_WARMY, -size * 1.5
	PointEntity sp_warmcam, sp_warmpiv
	JourneyLayerMode sp_warmcam, 1
	sp_warmed = sp_warmed + 1
End Function
