; The tornado of the tornado benchmark (tornado.bb): its wind field, the forces it puts on the pieces of the town (tornado_town.bi),
; and what it looks like (the funnel, the dust and debris swirling in it, the storm clouds).
;
; The wind is a Rankine vortex: inside the core (radius TorRc) the air turns like a solid wheel, its speed growing with the distance
; from the centre up to TorV at the edge of the core; outside it falls off as TorRc / r. Near the ground air also flows in towards
; the core; in the core it rises, and above TOR_TOP that updraft fades and the air flows out again. Debris is pulled in, lifted, spun
; around and thrown out at the top, and falls back down far from the funnel. Three weaker sub-vortices turn around the core and make
; the wind gusty.
;
; The push on a piece is drag: acceleration = PcK * |air - body| * (air - body), with PcK = 0.5 * air density * drag coefficient * area
; / mass, applied with PhysicsApplyForce (times the mass); loose pieces are steered towards a slow tumble. A static piece is released when the
; push on it at rest passes its threshold.

Const TOR_TOP# = 70, TOR_REACH# = 6.0, TOR_MAXACC# = 80

Global TorX#, TorZ#, TorVX#, TorVZ#, TorRc# = 16, TorV# = 70, TorIn# = 22, TorUp# = 42, TorS#, TorAngle#
Global TorTime#
; The height of the ground under the funnel (the wind and the funnel are measured from it).
Global TorGY#
Global WAX#, WAY#, WAZ#

; The wind at x, y, z into WAX, WAY, WAZ (m/s).
Function TorWind(x#, y#, z#)
	y = y - TorGY
	If y < 0 Then y = 0
	dx# = x - TorX : dz# = z - TorZ
	r# = Sqr(dx * dx + dz * dz) + 0.001
	rc# = TorRc
	If r < rc Then
		vt# = TorV * r / rc : q# = r / rc
	Else
		vt# = TorV * rc / r : q# = rc / r
	EndIf
	; Gusts: three sub-vortices turn around the core.
	a# = ATan2(dz, dx)
	vt = vt * (1 + 0.22 * Sin(a * 3 - TorAngle * 2.5))
	; In-flow near the ground, out-flow above the top.
	low# = Exp(-y / 25.0)
	vr# = -TorIn * q * low
	If y > TOR_TOP - 20 Then
		out# = (y - (TOR_TOP - 20)) / 40.0
		If out > 1 Then out = 1
		vr = vr + TorIn * 1.2 * out * q
	EndIf
	; The updraft: strong in the core, fading above the top.
	up# = TorUp * Exp(-(r * r) / (rc * rc * 1.8))
	If y > TOR_TOP Then
		f# = 1 - (y - TOR_TOP) / 50.0
		If f < 0 Then f = 0
		up = up * f
	EndIf
	; Turning counter-clockwise seen from above, as most tornadoes do in the north.
	nx# = dx / r : nz# = dz / r
	s# = TorS
	WAX = (vr * nx - vt * nz) * s + TorVX
	WAZ = (vr * nz + vt * nx) * s + TorVZ
	WAY = up * s
End Function

; Stats of the last frame.
Global TorAffected, TorAirborne, TorAwake, TorReleasedNow

; One frame of the wind on all pieces: releases what breaks off and pushes what is loose. dt is the time of the frame.
; With stats, also counts the bodies that are awake and in the air (costs a call per body, so it is not done every frame).
Function TorApply(stats, dt#)
	reach# = TorRc * TOR_REACH
	reach2# = reach * reach
	TorAffected = 0 : TorReleasedNow = 0
	If stats Then TorAirborne = 0 : TorAwake = 0
	For i = 0 To TnPieces - 1
		If PcState(i) = 0 Then
			; Static: the push at rest against its threshold.
			dx# = PcX(i) - TorX : dz# = PcZ(i) - TorZ
			If dx * dx + dz * dz < reach2 Then
				TorWind PcX(i), PcY(i), PcZ(i)
				acc# = PcK(i) * (WAX * WAX + WAY * WAY + WAZ * WAZ)
				If acc > PcThr(i) Then
					PieceRelease i
					TorReleasedNow = TorReleasedNow + 1
				EndIf
			EndIf
		Else
			e = PcEnt(i)
			x# = EntityX(e, True) : y# = EntityY(e, True) : z# = EntityZ(e, True)
			If stats Then
				If y > TnHSoft(x, z) + 3 Then TorAirborne = TorAirborne + 1
				If GetPhysicsAwake(e) Then TorAwake = TorAwake + 1
			EndIf
			dx# = x - TorX : dz# = z - TorZ
			If dx * dx + dz * dz < reach2 Then
				TorWind x, y, z
				rx# = WAX - GetPhysicsLinearVelocityX(e) : ry# = WAY - GetPhysicsLinearVelocityY(e) : rz# = WAZ - GetPhysicsLinearVelocityZ(e)
				sp# = Sqr(rx * rx + ry * ry + rz * rz)
				k# = PcK(i) * sp
				; The push is capped, so that light pieces do not reach speeds the solver cannot hold.
				If k * sp > TOR_MAXACC Then k = TOR_MAXACC / sp
				If k * sp > 0.5 Then
					m# = PcMass(i) * k
					PhysicsApplyForce e, rx * m, ry * m, rz * m, True
					; Tumbling: the spin is steered towards a slow turn about an axis across the wind (at most about half a turn a
					; second), instead of a torque that only grows, so pieces turn over as they fly around the funnel.
					wt# = PcSpin(i) * sp * 0.15
					If wt > 3.2 Then wt = 3.2
					If wt < -3.2 Then wt = -3.2
					al# = Sqr(rx * rx + rz * rz) + 0.001
					f# = dt * 3 : If f > 1 Then f = 1
					wx# = GetPhysicsAngularVelocityX(e, True) : wy# = GetPhysicsAngularVelocityY(e, True) : wz# = GetPhysicsAngularVelocityZ(e, True)
					wx = wx + (rz / al * wt - wx) * f : wy = wy + (wt * 0.3 - wy) * f : wz = wz + (-rx / al * wt - wz) * f
					PhysicsAngularVelocity e, wx, wy, wz, True
					TorAffected = TorAffected + 1
				EndIf
			EndIf
		EndIf
	Next
End Function

; ---------------------------------------------------------------------------------------------------------------------------------
; The look of it.

Const FUNNEL_LAYERS = 3
Dim FunnelMesh(FUNNEL_LAYERS - 1)
Global TorPivot, TorTilt, TorClouds, TorWall
Global DebMesh, DebSurf, DebCount, BitMesh, BitSurf, BitCount
Dim DebA#(0), DebR#(0), DebH#(0), DebUp#(0), DebSize#(0)
; The funnel cloud: soft quads that fill the funnel from the ground to the cloud base, in the tilted frame of the funnel.
Const FUN_HEIGHT# = 168
; How much nearer to the camera than the foot of the funnel the mesh of the funnel cloud is (the dust twice that), so they are drawn after it.
Const TOR_NEAR# = 2
Global FunMesh, FunSurf, FunCount
Dim FunA#(0), FunT#(0), FunOff#(0), FunUp#(0), FunSize#(0)
Global TorSkirt.JourneyPs

; A cone of rings from the ground up to height, widening as it rises; its alpha fades in at the ground and out at the top.
Function TorFunnelMesh(radius0#, radius1#, height#, rings, sides, r, g, b, alpha#, tex)
	m = CreateMesh(TorTilt)
	s = CreateSurface(m)
	For j = 0 To rings
		t# = Float(j) / rings
		y# = height * t
		rad# = radius0 + (radius1 - radius0) * t * t * t
		a# = alpha
		If t < 0.08 Then a = alpha * t / 0.08
		If t > 0.85 Then a = alpha * (1 - (t - 0.85) / 0.15 * 0.6)
		shade# = 0.75 + 0.25 * t
		For k = 0 To sides
			ang# = k * 360.0 / sides
			v = AddVertex(s, Cos(ang) * rad, y, Sin(ang) * rad, Float(k) / sides * 3, t * 2)
			VertexNormal s, v, Cos(ang), 0, Sin(ang)
			VertexColor s, v, r * shade, g * shade, b * shade, a
		Next
	Next
	For j = 0 To rings - 1
		For k = 0 To sides - 1
			v = j * (sides + 1) + k
			AddTriangle s, v, v + sides + 1, v + sides + 2
			AddTriangle s, v, v + sides + 2, v + 1
		Next
	Next
	EntityTexture m, tex
	EntityFX m, 1 + 2 + 16 + 32
	EntityBlend m, 1
	Return m
End Function

Function TorCreateLook(cam)
	TorPivot = CreatePivot(JourneyScene)
	TorTilt = CreatePivot(TorPivot)
	tex = TnFunnelTexture(256)
	; The condensation funnel (dark and dense, narrow at the ground), and two thinner layers of dust and cloud around it.
	FunnelMesh(0) = TorFunnelMesh(TorRc * 0.4, TorRc * 3.5, 165, 24, 32, 96, 100, 102, 0.8, tex)
	FunnelMesh(1) = TorFunnelMesh(TorRc * 0.75, TorRc * 4.2, 160, 24, 32, 120, 116, 108, 0.3, tex)
	FunnelMesh(2) = TorFunnelMesh(TorRc * 1.4, TorRc * 5.0, 120, 16, 32, 140, 128, 108, 0.15, tex)
	; The cloud base: a wide dark layer over everything, and the lowered wall cloud turning around the funnel.
	ctex = TnCloudTexture(256)
	TorClouds = CreatePlane(4, JourneyScene)
	FlipMesh TorClouds
	PositionEntity TorClouds, 0, 175, 0
	EntityTexture TorClouds, ctex
	ScaleTexture ctex, 160, 160
	EntityColor TorClouds, 70, 76, 74
	EntityFX TorClouds, 1
	TorWall = TorFunnelMesh(0, TorRc * 12, 25, 6, 40, 70, 76, 76, 0.95, ctex)
	EntityParent TorWall, TorPivot
	PositionEntity TorWall, 0, 150, 0
	; Dust and debris swirling in the funnel: soft dust quads and small dark bits, both one mesh each, moved on the CPU.
	DebCount = Int(6000 * TnScale / 2)
	BitCount = Int(3000 * TnScale / 2)
	Dim DebA#(DebCount + BitCount), DebR#(DebCount + BitCount), DebH#(DebCount + BitCount), DebUp#(DebCount + BitCount), DebSize#(DebCount + BitCount)
	ptex = JourneyTexture(TEX_PARTICLE, 64)
	DebMesh = TorQuadMesh(DebCount, ptex, 1)
	DebSurf = GetSurface(DebMesh, 1)
	BitMesh = TorQuadMesh(BitCount, 0, 0)
	BitSurf = GetSurface(BitMesh, 1)
	; See-through meshes are drawn from far to near by where the entity is, not by where their quads are, so the dust goes with the
	; tornado (see TorUpdateLook), not left at 0, 0, 0, where it was drawn behind the funnel or over it by how far the camera was from there.
	EntityParent DebMesh, TorPivot, False
	EntityParent BitMesh, TorPivot, False
	For i = 0 To DebCount + BitCount - 1
		TorSpawn i, BenchRnd(0, 140)
		If i < DebCount Then DebSize(i) = BenchRnd(2.5, 7) Else DebSize(i) = BenchRnd(0.08, 0.3)
	Next
	For i = 0 To DebCount - 1
		c = BenchRnd(95, 140)
		For k = 0 To 3
			VertexColor DebSurf, i * 4 + k, c * 1.05, c, c * 0.88, BenchRnd(0.25, 0.55)
		Next
	Next
	For i = 0 To BitCount - 1
		c = BenchRnd(30, 90)
		For k = 0 To 3
			VertexColor BitSurf, i * 4 + k, c * 1.1, c, c * 0.8, 1
		Next
	Next
	; The funnel cloud: BENCH_DETAIL sets how many (it is mostly fill rate, so it costs the GPU).
	FunCount = Int(9000 * JourneyDetail)
	Dim FunA#(FunCount), FunT#(FunCount), FunOff#(FunCount), FunUp#(FunCount), FunSize#(FunCount)
	FunMesh = TorQuadMesh(FunCount, ptex, 1)
	EntityParent FunMesh, TorTilt, False
	FunSurf = GetSurface(FunMesh, 1)
	For i = 0 To FunCount - 1
		FunA(i) = BenchRnd(0, 360)
		FunT(i) = BenchRnd(0, 1)
		; Most of them on the shell of the funnel, fewer inside.
		FunOff(i) = Sqr(BenchRnd(0.05, 1)) * 1.15
		FunUp(i) = BenchRnd(0.6, 1.4)
		FunSize(i) = BenchRnd(0.7, 1.3)
		c = BenchRnd(70, 118)
		a# = BenchRnd(0.3, 0.6)
		For k = 0 To 3
			VertexColor FunSurf, i * 4 + k, c, c * 1.03, c * 1.06, a
		Next
	Next
	; The skirt: dust kicked up around the base, moving out from it.
	TorSkirt = JourneyPsCreate(Int(1500 * TnScale / 2), ptex, 1, 90, 1.5, 0.03, -0.0005, 125, 112, 96)
	TorSkirt\alpha = 0.6 : TorSkirt\fadein = True
End Function

Function TorQuadMesh(count, tex, alpha)
	m = CreateMesh(JourneyScene)
	s = CreateSurface(m)
	For i = 0 To count - 1
		v = AddVertex(s, 0, 0, 0, 0, 0)
		AddVertex s, 0, 0, 0, 1, 0
		AddVertex s, 0, 0, 0, 1, 1
		AddVertex s, 0, 0, 0, 0, 1
		AddTriangle s, v, v + 1, v + 2
		AddTriangle s, v, v + 2, v + 3
	Next
	If tex <> 0 Then EntityTexture m, tex
	If alpha Then
		EntityFX m, 1 + 2 + 16 + 32
	Else
		EntityFX m, 2 + 16
	EndIf
	MeshCullBox m, -100000, -100000, -100000, 200000, 200000, 200000
	Return m
End Function

; A swirling particle starts again near the ground, at height h.
Function TorSpawn(i, h#)
	DebA(i) = BenchRnd(0, 360)
	DebR(i) = TorRc * BenchRnd(0.3, 2.2)
	DebH(i) = h
	DebUp(i) = BenchRnd(0.5, 1.3)
End Function

; Moves the swirling particles one frame (dt seconds) and writes their quads, turned to cam.
Function TorUpdateLook(cam, dt#)
	PositionEntity TorPivot, TorX, TorGY, TorZ
	; The funnel leans after its motion, and its layers turn at their own speeds.
	RotateEntity TorTilt, TorVZ * 0.4, 0, -TorVX * 0.4
	For k = 0 To FUNNEL_LAYERS - 1
		TurnEntity FunnelMesh(k), 0, -dt * (260 - k * 70), 0
	Next
	TurnEntity TorWall, 0, -dt * 12, 0
	For k = 0 To FUNNEL_LAYERS - 1
		ScaleEntity FunnelMesh(k), TorS, 1, TorS
	Next
	; The funnel cloud is drawn over the funnel layers, which sit at the foot of the funnel, and the dust (around the foot, outside of
	; both) over the funnel cloud: their meshes sit TOR_NEAR and twice that closer to the camera than the foot, so they are always the
	; nearer ones in that order, and their quads are written around those points.
	TFormPoint 0, 0, 0, cam, TorPivot
	dx# = TFormedX() : dy# = TFormedY() : dz# = TFormedZ()
	d# = Sqr(dx * dx + dy * dy + dz * dz)
	If d > 0 Then d = TOR_NEAR * 2 / d
	dox# = dx * d : doy# = dy * d : doz# = dz * d
	PositionEntity DebMesh, dox, doy, doz
	PositionEntity BitMesh, dox, doy, doz
	TFormPoint 0, 0, 0, cam, TorTilt
	dx = TFormedX() : dy = TFormedY() : dz = TFormedZ()
	d = Sqr(dx * dx + dy * dy + dz * dz)
	If d > 0 Then d = TOR_NEAR / d
	fox# = dx * d : foy# = dy * d : foz# = dz * d
	PositionEntity FunMesh, fox, foy, foz
	TFormVector 1, 0, 0, cam, 0
	rx# = TFormedX() : ry# = TFormedY() : rz# = TFormedZ()
	TFormVector 0, 1, 0, cam, 0
	ux# = TFormedX() : uy# = TFormedY() : uz# = TFormedZ()
	rc# = TorRc
	For i = 0 To DebCount + BitCount - 1
		r# = DebR(i) : h# = DebH(i)
		If r < rc Then omega# = TorV * TorS / rc Else omega# = TorV * TorS * rc / (r * r)
		DebA(i) = DebA(i) + omega * dt * 57.29578
		DebH(i) = h + TorUp * TorS * DebUp(i) * dt * (0.4 + 0.6 * Exp(-r * r / (rc * rc * 4)))
		; In near the ground, out above the top.
		If h < 25 Then
			DebR(i) = r + (rc * 0.8 - r) * dt * 0.3
		ElseIf h > TOR_TOP - 10 Then
			DebR(i) = r + dt * (6 + h * 0.08)
		EndIf
		; Dust stays in the debris cloud at the base, the bits go higher and are thrown out.
		If i < DebCount Then top# = 90 Else top# = 140
		If DebH(i) > top Or DebR(i) > rc * 4 Then TorSpawn i, BenchRnd(0, 4)
		; Wider funnel higher up: the particles follow its shape.
		flare# = 1 + (DebH(i) / 160.0) * (DebH(i) / 160.0) * 1.2
		x# = Cos(DebA(i)) * DebR(i) * flare * TorS - dox
		z# = Sin(DebA(i)) * DebR(i) * flare * TorS - doz
		y# = DebH(i) - doy
		s# = DebSize(i)
		If i < DebCount Then
			surf = DebSurf : v = i * 4
		Else
			surf = BitSurf : v = (i - DebCount) * 4
		EndIf
		VertexCoords surf, v, x - (rx - ux) * s, y - (ry - uy) * s, z - (rz - uz) * s
		VertexCoords surf, v + 1, x + (rx + ux) * s, y + (ry + uy) * s, z + (rz + uz) * s
		VertexCoords surf, v + 2, x + (rx - ux) * s, y + (ry - uy) * s, z + (rz - uz) * s
		VertexCoords surf, v + 3, x - (rx + ux) * s, y - (ry + uy) * s, z - (rz + uz) * s
	Next
	; The funnel cloud, in the frame of the tilted funnel: it turns with the core and rises slowly up to the cloud base.
	TFormVector 1, 0, 0, cam, TorTilt
	rx = TFormedX() : ry = TFormedY() : rz = TFormedZ()
	TFormVector 0, 1, 0, cam, TorTilt
	ux = TFormedX() : uy = TFormedY() : uz = TFormedZ()
	w# = TorV * TorS / rc * 57.29578 * 0.8
	For i = 0 To FunCount - 1
		t# = FunT(i) + dt * FunUp(i) * 0.03
		If t > 1 Then t = t - 1
		FunT(i) = t
		rad# = (rc * 0.4 + rc * 3.3 * t * t * t) * FunOff(i)
		a# = FunA(i) + dt * w / (0.6 + 1.6 * t) / (0.3 + FunOff(i))
		FunA(i) = a
		x# = Cos(a) * rad * TorS - fox : z# = Sin(a) * rad * TorS - foz : y# = t * FUN_HEIGHT - foy
		; Small at the ground, large and soft under the cloud base, fading in and out at both ends.
		s# = FunSize(i) * (2.5 + 14 * t)
		If t < 0.05 Then s = s * t / 0.05
		If t > 0.92 Then s = s * (1 - t) / 0.08
		v = i * 4
		VertexCoords FunSurf, v, x - (rx - ux) * s, y - (ry - uy) * s, z - (rz - uz) * s
		VertexCoords FunSurf, v + 1, x + (rx + ux) * s, y + (ry + uy) * s, z + (rz + uz) * s
		VertexCoords FunSurf, v + 2, x + (rx - ux) * s, y + (ry - uy) * s, z + (rz - uz) * s
		VertexCoords FunSurf, v + 3, x - (rx + ux) * s, y - (ry + uy) * s, z - (rz + uz) * s
	Next
	; The skirt: dust kicked up around the base.
	n = Int(6 * TnScale * TorS) + 1
	For k = 1 To n
		a# = BenchRnd(0, 360) : d# = TorRc * BenchRnd(0.8, 2.6)
		JourneyPsEmit TorSkirt, 1, TorX + Cos(a) * d, TorGY + BenchRnd(0, 2), TorZ + Sin(a) * d, 0.12, 0.08
	Next
	JourneyPsUpdate TorSkirt, cam
End Function
