; The original Blitz3D side of the journeys: the same functions as journey_llvm.bi with what the original has. It cannot render into a
; texture, so a camera renders into a corner of the back buffer and CopyRect takes the picture into the texture (what Blitz3D games
; did); it has no audio effects, so the sounds stay dry.

Function JourneyTargetFlags()
	Return 1 + 256
End Function

Function JourneyRenderToTexture(cam, tex, size)
	CameraViewport cam, 0, 0, size, size
	RenderWorld
	CopyRect 0, 0, size, size, 0, 0, BackBuffer(), TextureBuffer(tex)
End Function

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
