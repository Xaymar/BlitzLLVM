; CameraEffects without CameraDither and CameraAntiAlias (the original Blitz3D, or a BlitzLLVM before them): does nothing, and returns 0.
Function CameraEffects%(camera%, dither_mode%, aa_mode%)
	Return 0
End Function
