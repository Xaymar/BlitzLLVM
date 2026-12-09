; CameraEffects for a BlitzLLVM that has CameraDither and CameraAntiAlias: gives the camera those modes, and returns 1.
Function CameraEffects%(camera%, dither_mode%, aa_mode%)
	CameraDither camera, dither_mode
	CameraAntiAlias camera, aa_mode
	Return 1
End Function
