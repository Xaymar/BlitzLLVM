; The BlitzLLVM side of the journeys (rpg.bb, space.bb): render targets and audio effects. The runner copies it next to the journey as
; journey_compiler.bi.

; Texture flags of a texture that a camera renders into: a render target (4096) in video memory (256).
Function JourneyTargetFlags()
	Return 1 + 256 + 4096
End Function

; Renders the world as seen by cam into tex (size x size): straight into the texture.
Function JourneyRenderToTexture(cam, tex, size)
	CameraViewport cam, 0, 0, size, size
	SetBuffer TextureBuffer(tex)
	RenderWorld
	SetBuffer BackBuffer()
End Function

; The most vertices or triangles one surface may have: BlitzLLVM has no such limit, so nothing is split.
Function JourneySurfaceMax()
	Return 1000000000
End Function

; A normal map layer: bends the lights (green up).
Function JourneyNormalBlend(tex)
	TextureBlend tex, 6
End Function

; The file of a model of benchmarks/assets/journey: the glTF file itself.
Function JourneyModelFile$(name$)
	Return name$
End Function

; The animations of a model: BlitzLLVM makes a sequence of each glTF animation by itself.
Function JourneyModelSequences(m, file$)
End Function

; A picture of the screen (--shots), lossless WebP.
Function JourneySaveShot(file$)
	SaveBuffer BackBuffer(), file$, "lossless=1"
End Function

; Audio effects (docs/Audio-Effects.md). The numbers are those of Include "<audio.bb>": effect 1 low-pass, 7 echo, 8 reverb;
; parameter 1 mix, 2 frequency, 5 delay, 6 feedback, 8 size.

; A reverb on everything (the master bus), for rooms and streets: size 0 to 1, mix 0 (dry) to 1. Returns the effect.
Function JourneyReverb(size#, mix#)
	fx = AddAudioEffect(0, 8)
	AudioEffectParam fx, 8, size
	AudioEffectParam fx, 1, mix
	Return fx
End Function

; An echo on everything, for alleys and halls.
Function JourneyEcho(delay#, feedback#, mix#)
	fx = AddAudioEffect(0, 7)
	AudioEffectParam fx, 5, delay
	AudioEffectParam fx, 6, feedback
	AudioEffectParam fx, 1, mix
	Return fx
End Function

; Changes a parameter of an effect, fading over fade_ms.
Function JourneyEffectParam(fx, param, value#, fade_ms)
	If fx <> 0 Then AudioEffectParam fx, param, value, fade_ms
End Function

Function JourneyFreeEffect(fx)
	If fx <> 0 Then FreeAudioEffect fx
End Function

; A low-pass filter on one channel, for the absorption of high sounds by air over distance. Returns the effect.
Function JourneyChannelLowpass(channel)
	Return AddChannelEffect(channel, 1)
End Function

Function JourneyLowpassFrequency(fx, hz#)
	AudioEffectParam fx, 2, hz
End Function
