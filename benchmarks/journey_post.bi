; Post-processing of the journeys, as games did it without shaders: the camera renders the scene into a texture, smaller cameras
; make blurred copies of it in render targets, and a last camera draws the frame as screen quads on the back buffer:
;   the scene, the blurred copy over it towards the edges of the screen (a faked depth of field: sharp in the middle),
;   bloom: the blurred copy cubed (multiplied with itself, so that bright parts stand out) added in offset copies,
;   god rays: that bright copy added again in copies scaled around the sun on the screen (a radial blur), for outdoor segments.
; All of it is GPU work (render targets and overdraw); the CPU only renders the extra cameras. The UI's camera draws after the last
; one, so that the HUD is neither blurred nor glows. As games do it, the post cameras draw in one more RenderWorld with the scene hidden
; (the segment's entities are under the scene pivot JourneyScene), each into its own buffer (SetCameraBuffer) in EntityOrder.
;
; JourneyPostCreate(cam, bloom#, rays#, dof#)   after the segment's camera and UiAttach; 0 turns a part off
; The god rays come from the sun of JourneySun.
; JourneyPostRender()                           instead of RenderWorld
; JourneyPostSide = a camera with its own buffer that draws with the post cameras (scene hidden), set after JourneyPostCreate
; JourneyPostLayer(cam)                         a camera that draws the scene with the segment's camera (layers drawn on top of each
;                                               other, cube map faces): it is switched off for the post cameras, as the segment's is
; JourneyPass(cam, root)                        a far layer drawn before the scene in a RenderWorld of its own, as Blitz3D programs
;                                               do it: only root (not under JourneyScene) and cam are shown then, in the order added;
;                                               hidden for every other RenderWorld, shown again in between
; JourneyRenderScene()                          the far layers and then the scene, each in its own RenderWorld (JourneyPostRender
;                                               calls it)

Global JourneyPost = Int(Env$("BENCH_POST", "1"))
Global jp_on, jp_cam, jp_scene, jp_blur, jp_bright, jp_cama, jp_camb, jp_camc, jp_w, jp_h, jp_sw, jp_sh, jp_sun
Global jp_rays#, jp_raymesh, jp_raysurf, jp_raytaps, jp_passes
Global jp_bloomtaps, jp_dofmesh, jp_tris, JourneyPostSide
Const JP_LAYERMAX = 7
Dim JpLayer(JP_LAYERMAX), JpLayerMode(JP_LAYERMAX)
Global jp_layers
Const JP_PASSMAX = 3
Dim JpPassCam(JP_PASSMAX), JpPassRoot(JP_PASSMAX), JpPassMode(JP_PASSMAX)
Global jp_npass, jp_draws

Function JourneyPostLayer(cam)
	If jp_layers <= JP_LAYERMAX Then JpLayer(jp_layers) = cam : JpLayerMode(jp_layers) = 1 : jp_layers = jp_layers + 1
End Function

Function JourneyPass(cam, root)
	If jp_npass > JP_PASSMAX Then Return
	JpPassCam(jp_npass) = cam : JpPassRoot(jp_npass) = root : JpPassMode(jp_npass) = 1
	CameraProjMode cam, 0
	jp_npass = jp_npass + 1
End Function

; Switches a layer camera on (mode 1) or off (0): CameraProjMode that the post-processing knows of.
Function JourneyLayerMode(cam, mode)
	For i = 0 To jp_npass - 1
		If JpPassCam(i) = cam Then JpPassMode(i) = mode : Return
	Next
	CameraProjMode cam, mode
	For i = 0 To jp_layers - 1
		If JpLayer(i) = cam Then JpLayerMode(i) = mode
	Next
End Function

; A quad of half size hw x hh at x, y, z in front of cam, showing tex (fullbright, no fog, both sides).
Function JpQuad(cam, x#, y#, z#, hw#, hh#, tex)
	m = CreateMesh(cam)
	s = CreateSurface(m)
	v = AddVertex(s, -hw, hh, 0, 0, 0)
	AddVertex s, hw, hh, 0, 1, 0
	AddVertex s, hw, -hh, 0, 1, 1
	AddVertex s, -hw, -hh, 0, 0, 1
	AddTriangle s, v, v + 1, v + 2
	AddTriangle s, v, v + 2, v + 3
	PositionEntity m, x, y, z
	EntityTexture m, tex
	EntityFX m, 1 + 8 + 16
	MeshCullBox m, -100, -100, -100, 200, 200, 200
	Return m
End Function

; A post camera far away from the scene, drawing into tex (or the current buffer with 0); the higher order draws first.
Function JpCamera(y#, r, g, b, tex, order)
	cam = CreateCamera()
	PositionEntity cam, 0, y, 0
	CameraRange cam, 0.1, 2
	CameraClsColor cam, r, g, b
	CameraProjMode cam, 0
	EntityOrder cam, order
	If tex Then SetCameraBuffer cam, TextureBuffer(tex)
	Return cam
End Function

; Turns the post cameras (and JourneyPostSide) on or off.
Function JpPostCameras(mode)
	CameraProjMode jp_cama, mode
	CameraProjMode jp_camb, mode
	CameraProjMode jp_camc, mode
	If JourneyPostSide Then CameraProjMode JourneyPostSide, mode
	If UiCamera Then
		If mode Then ShowEntity UiCamera Else HideEntity UiCamera
	EndIf
End Function

Function JourneyPostCreate(cam, bloom#, rays#, dof#)
	jp_on = JourneyPost And (bloom > 0 Or rays > 0 Or dof > 0)
	jp_cam = cam : jp_sun = 0 : jp_rays = 0 : jp_passes = 0 : JourneyPostSide = 0 : jp_raymesh = 0 : jp_dofmesh = 0 : jp_tris = 0 : jp_layers = 0 : jp_npass = 0
	If rays > 0 Then jp_sun = JourneySunLight
	JourneySunLight = 0
	If jp_on = False Then Return
	jp_w = GraphicsWidth() : jp_h = GraphicsHeight()
	jp_sw = jp_w / 8 : jp_sh = jp_h / 8
	flags = JourneyTargetFlags() + 16 + 32
	jp_scene = CreateTexture(jp_w, jp_h, flags)
	jp_blur = CreateTexture(jp_sw, jp_sh, flags)
	jp_bright = CreateTexture(jp_sw, jp_sh, flags)
	aspect# = Float(jp_h) / jp_w
	; A: the blurred copy, the scene downsampled in four offset taps (each a quarter: added up they are the average).
	jp_cama = JpCamera(6000, 0, 0, 0, jp_blur, 3)
	px# = 2.0 / jp_w
	For i = 0 To 3
		q = JpQuad(jp_cama, ((i And 1) * 2 - 1) * 2.5 * px, ((i / 2) * 2 - 1) * 2.5 * px, 1 - i * 0.001, 1, aspect, jp_scene)
		EntityBlend q, 3
		EntityColor q, 64, 64, 64
	Next
	; B: the bright copy, the blurred copy cubed (multiplied with itself twice): dark and middle tones fall away, bright ones stay.
	jp_camb = JpCamera(7000, 0, 0, 0, jp_bright, 2)
	JpQuad jp_camb, 0, 0, 1, 1, aspect, jp_blur
	For i = 1 To 2
		q = JpQuad(jp_camb, 0, 0, 1 - i * 0.01, 1, aspect, jp_blur)
		EntityBlend q, 2
	Next
	; C: the frame.
	jp_camc = JpCamera(8000, 0, 0, 0, 0, 1)
	JpQuad jp_camc, 0, 0, 1, 1, aspect, jp_scene
	If dof > 0 Then
		; A grid of quads with the blurred copy, its alpha 0 in the middle of the screen and dof at the edges.
		jp_dofmesh = CreateMesh(jp_camc)
		s = CreateSurface(jp_dofmesh)
		n = 16
		For j = 0 To n
			For i = 0 To n
				u# = Float(i) / n : v# = Float(j) / n
				k = AddVertex(s, (u * 2 - 1), (1 - v * 2) * aspect, 0, u, v)
				dx# = u * 2 - 1 : dy# = v * 2 - 1
				a# = (Sqr(dx * dx + dy * dy) - 0.35) / 0.65
				If a < 0 Then a = 0
				If a > 1 Then a = 1
				VertexColor s, k, 255, 255, 255, a * dof
			Next
		Next
		For j = 0 To n - 1
			For i = 0 To n - 1
				k = j * (n + 1) + i
				AddTriangle s, k, k + 1, k + n + 2
				AddTriangle s, k, k + n + 2, k + n + 1
			Next
		Next
		PositionEntity jp_dofmesh, 0, 0, 0.99
		EntityTexture jp_dofmesh, jp_blur
		EntityFX jp_dofmesh, 1 + 2 + 8 + 16 + 32
		MeshCullBox jp_dofmesh, -100, -100, -100, 200, 200, 200
	EndIf
	If bloom > 0 Then
		; Offset copies of the bright copy on two rings, added.
		jp_bloomtaps = Int(8 * JourneyDetail)
		If jp_bloomtaps < 4 Then jp_bloomtaps = 4
		For i = 0 To jp_bloomtaps - 1
			ring# = 0.012 + (i Mod 2) * 0.012
			a# = i * 360.0 / jp_bloomtaps
			q = JpQuad(jp_camc, Cos(a) * ring, Sin(a) * ring, 0.98 - i * 0.0005, 1, aspect, jp_bright)
			EntityBlend q, 3
			c = 255 * bloom / jp_bloomtaps
			If c > 255 Then c = 255
			EntityColor q, c, c, c
		Next
	EndIf
	If rays > 0 Then
		; One surface of copies of the bright copy, each bigger around the sun's place on the screen (set every frame).
		jp_rays = rays
		jp_raytaps = Int(16 * JourneyDetail)
		If jp_raytaps < 6 Then jp_raytaps = 6
		jp_raymesh = CreateMesh(jp_camc)
		jp_raysurf = CreateSurface(jp_raymesh)
		For i = 0 To jp_raytaps - 1
			v = AddVertex(jp_raysurf, 0, 0, 0, 0, 0) : AddVertex jp_raysurf, 0, 0, 0, 1, 0
			AddVertex jp_raysurf, 0, 0, 0, 1, 1 : AddVertex jp_raysurf, 0, 0, 0, 0, 1
			AddTriangle jp_raysurf, v, v + 1, v + 2
			AddTriangle jp_raysurf, v, v + 2, v + 3
		Next
		PositionEntity jp_raymesh, 0, 0, 0.97
		EntityTexture jp_raymesh, jp_bright
		EntityBlend jp_raymesh, 3
		EntityFX jp_raymesh, 1 + 2 + 8 + 16
		MeshCullBox jp_raymesh, -100, -100, -100, 200, 200, 200
	EndIf
	; The UI's camera draws with the post cameras, after the frame (jp_camc), so that the HUD is neither blurred nor glows.
End Function

; The god rays: the copies around where the sun is on the screen, fainter the farther they reach and the farther the sun is from
; the middle of the screen (none when it is behind the camera).
Function JpRays()
	If jp_raymesh = 0 Then Return
	strength# = 0
	If jp_sun Then
		TFormVector 0, 0, -1, jp_sun, 0
		sx# = EntityX(jp_cam, True) + TFormedX() * 1000 : sy# = EntityY(jp_cam, True) + TFormedY() * 1000 : sz# = EntityZ(jp_cam, True) + TFormedZ() * 1000
		CameraProject jp_cam, sx, sy, sz
		If ProjectedZ() > 0 Then
			cx# = (ProjectedX() - jp_w / 2) / (jp_w / 2.0) : cy# = -(ProjectedY() - jp_h / 2) / (jp_w / 2.0)
			off# = Sqr(cx * cx + cy * cy)
			strength = jp_rays * (1 - off / 1.6)
			If strength < 0 Then strength = 0
		EndIf
	EndIf
	If strength <= 0 Then
		HideEntity jp_raymesh
		Return
	EndIf
	ShowEntity jp_raymesh
	aspect# = Float(jp_h) / jp_w
	For i = 0 To jp_raytaps - 1
		sc# = 1 + (i + 1) * 0.6 / jp_raytaps
		c# = 255 * strength * 1.5 / jp_raytaps * (1 - Float(i) / jp_raytaps)
		v = i * 4
		VertexCoords jp_raysurf, v, cx + (-1 - cx) * sc, cy + (aspect - cy) * sc, 0
		VertexCoords jp_raysurf, v + 1, cx + (1 - cx) * sc, cy + (aspect - cy) * sc, 0
		VertexCoords jp_raysurf, v + 2, cx + (1 - cx) * sc, cy + (-aspect - cy) * sc, 0
		VertexCoords jp_raysurf, v + 3, cx + (-1 - cx) * sc, cy + (-aspect - cy) * sc, 0
		For k = 0 To 3
			VertexColor jp_raysurf, v + k, c, c, c
		Next
	Next
End Function

Function JourneyRenderScene()
	jp_tris = 0 : jp_draws = 0
	If UiCamera Then HideEntity UiCamera
	If jp_npass > 0 Then
		; Each far layer alone: the scene, the other layers and every other camera hidden or off.
		CameraProjMode jp_cam, 0
		For i = 0 To jp_layers - 1
			CameraProjMode JpLayer(i), 0
		Next
		If JourneyScene Then HideEntity JourneyScene
		For i = 0 To jp_npass - 1
			HideEntity JpPassRoot(i)
		Next
		For i = 0 To jp_npass - 1
			If JpPassMode(i) Then
				ShowEntity JpPassRoot(i)
				CameraProjMode JpPassCam(i), 1
				RenderWorld
				jp_tris = jp_tris + TrisRendered() : jp_draws = jp_draws + BenchDraws()
				CameraProjMode JpPassCam(i), 0
				HideEntity JpPassRoot(i)
				jp_passes = jp_passes + 1
			EndIf
		Next
		If JourneyScene Then ShowEntity JourneyScene
		CameraProjMode jp_cam, 1
		For i = 0 To jp_layers - 1
			CameraProjMode JpLayer(i), JpLayerMode(i)
		Next
	EndIf
	; The scene, with the far layers still hidden; they are shown again afterwards, for the game code (EntityInView and the like).
	RenderWorld
	jp_tris = jp_tris + TrisRendered() : jp_draws = jp_draws + BenchDraws()
	If UiCamera <> 0 And jp_on = False Then JourneyRenderUi()
	For i = 0 To jp_npass - 1
		ShowEntity JpPassRoot(i)
	Next
End Function

; The UI alone, in a RenderWorld of its own over the frame: at the origin, the UI's mesh would be in the view of the world's cameras
; too, so it is hidden (with its camera) for every other RenderWorld.
Function JourneyRenderUi()
	CameraProjMode jp_cam, 0
	For i = 0 To jp_layers - 1
		CameraProjMode JpLayer(i), 0
	Next
	If JourneyScene Then HideEntity JourneyScene
	ShowEntity UiCamera
	RenderWorld
	jp_tris = jp_tris + TrisRendered() : jp_draws = jp_draws + BenchDraws()
	HideEntity UiCamera
	If JourneyScene Then ShowEntity JourneyScene
	CameraProjMode jp_cam, 1
	For i = 0 To jp_layers - 1
		CameraProjMode JpLayer(i), JpLayerMode(i)
	Next
	jp_passes = jp_passes + 1
End Function

Function JourneyPostRender()
	If jp_on = False Then
		JourneyRenderScene()
		Return
	EndIf
	JpRays()
	; The scene into its texture: the segment's camera alone.
	SetBuffer TextureBuffer(jp_scene)
	JourneyRenderScene()
	SetBuffer BackBuffer()
	; The post cameras (blurred copy, bright copy, the frame) with the scene hidden, in one RenderWorld.
	CameraProjMode jp_cam, 0
	For i = 0 To jp_layers - 1
		CameraProjMode JpLayer(i), 0
	Next
	If JourneyScene Then HideEntity JourneyScene
	For i = 0 To jp_npass - 1
		HideEntity JpPassRoot(i)
	Next
	JpPostCameras 1
	RenderWorld
	JpPostCameras 0
	If JourneyScene Then ShowEntity JourneyScene
	For i = 0 To jp_npass - 1
		ShowEntity JpPassRoot(i)
	Next
	CameraProjMode jp_cam, 1
	For i = 0 To jp_layers - 1
		CameraProjMode JpLayer(i), JpLayerMode(i)
	Next
	jp_passes = jp_passes + 2
	jp_tris = jp_tris + TrisRendered() : jp_draws = jp_draws + BenchDraws()
End Function

; The triangles and draws of the last frame: TrisRendered and Stats3D count only the last RenderWorld, here all of them together.
Function JourneyTrisRendered()
	Return jp_tris
End Function

Function JourneyDrawsRendered()
	Return jp_draws
End Function
