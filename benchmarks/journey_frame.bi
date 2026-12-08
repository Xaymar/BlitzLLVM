; The frame of the journey benchmarks (rpg.bb, space.bb): scripted playthroughs of a game, made of segments that are timed one by one.
; A journey defines JOURNEY_SEGMENTS and, for every segment number, these functions, which this file calls:
;
;   SegmentName$(segment)              its name, which goes in front of its values in the RESULT line (hut_ms_avg, ...)
;   SegmentCreate(segment)             makes it (camera, world, sounds) behind a loading screen (JourneyLoading); timed as load_ms
;   SegmentUpdate(segment, frame, u#)  one frame of its own work (script, AI, simulation, UI); timed, part of ms/frame and update_ms.
;                                      u goes from 0 at the first warmup frame to 1 at the last timed frame; the script follows u, so
;                                      the whole segment is played whatever the number of frames
;   SegmentRender(segment)             draws the frame (RenderWorld, and passes before it)
;   SegmentResult$(segment)            its own values, as " name=value" without its name
;   SegmentFree(segment)               frees what ClearWorld does not (types, banks, sounds)
;
; A seamless journey (JourneySeamless = True, set before JourneyRun) has no loading screens between its segments: one world that
; streams what it needs in and out while the frames are timed. Only the first segment that runs gets a loading screen (its SegmentCreate
; makes the world, timed as load_ms) and warmup frames; a segment that follows the one before it starts right away, and SegmentCreate
; and SegmentFree only change the script. The world is freed once, after the last segment. A segment that runs without the one
; before it gets warmup frames, in which the streaming fills in what is around it.
;
; Every segment is made, drawn for BENCH_WARMUP frames that are not timed, drawn for BENCH_FRAMES frames that are timed, and freed again
; before the next one. Every step is one frame, not a time, the random numbers come from BenchRnd with a seed of their own for every
; segment, and the camera follows a fixed script: a run with the same compiler and settings draws the same frames every time, whichever
; segments are left out. The counts in the result show whether two runs drew the same.
;
; Environment variables:
;   BENCH_SEGMENTS  the segments to run, by name, separated by commas (default: all, in order)
;   BENCH_SCALE     multiplies the number of objects of every segment (default 1.0; the runners' --quick uses 0.1)
;   BENCH_AUDIO     1 (the default) plays the sounds, 0 leaves them out
;   BENCH_SHOTS     when set, a picture of every segment is saved as <this><segment>.webp (lossless) after its timed frames
;   BENCH_SHOT_EVERY  with BENCH_SHOTS, also a picture every this many frames (<this><segment>_<frame>.webp), to look at a script;
;                     the saving is part of the frame times, so it is not for measuring
;   and the ones of every benchmark (frames and warmup per segment, seed, window, depth, GPU, files), see bench_begin.bi.
;
; The RESULT line has, for every segment that ran, its values with its name in front (see JourneyRunSegment$), and for the whole
; journey segments, score_ms (the geometric mean of the ms_avg of the segments, the one number for the charts), score_fps, load_ms (all
; loading screens together) and total_s. BENCH_FRAMETIMES gets the time of every timed frame, segment after segment.

Global JourneySegments$ = Lower$(Replace$(Env$("BENCH_SEGMENTS", ""), " ", ""))
Global JourneyScale# = Float(Env$("BENCH_SCALE", "1.0"))
If JourneyScale <= 0 Then JourneyScale = 1
; Scale multiplies what costs the CPU every frame (walkers, animals, guards, particles, physics), detail what costs the GPU and nothing
; on the CPU per frame (static models, plants, clutter, more polygons). Each segment has its own factors on top, so that scale 1 and
; detail 1 come to about 8 ms of CPU and 8 ms of GPU per frame on a fast desktop (RTX 4080 Super, Ryzen 7 9800X3D).
Global JourneyDetail# = Float(Env$("BENCH_DETAIL", "1.0"))
If JourneyDetail <= 0 Then JourneyDetail = 1
Global JourneyAudio = Int(Env$("BENCH_AUDIO", "1"))
Global JourneyShots$ = GetEnv$("BENCH_SHOTS")
Global JourneyShotEvery = Int(Env$("BENCH_SHOT_EVERY", "0"))
Dim JourneyTimes#(BenchFrames - 1)
Dim JourneySorted#(BenchFrames - 1)
; Per timed frame, for the slowest frames: the game code, RenderWorld on the CPU, the wait for the GPU and the GPU's time (the last
; three with profiling), the triangles and draws.
Dim JourneyUpd#(BenchFrames - 1), JourneyRw#(BenchFrames - 1), JourneyWait#(BenchFrames - 1), JourneyGpu#(BenchFrames - 1)
Dim JourneyTris#(BenchFrames - 1), JourneyDraws(BenchFrames - 1)
; With profiling, what can hold up the GPU per frame: drains, memory blocks taken and given back, pipelines built, vkQueuePresentKHR (ms).
Dim JourneyVram#(BenchFrames - 1), JourneySubmit#(BenchFrames - 1), JourneyIdle#(BenchFrames - 1)
Dim JourneyDrains(BenchFrames - 1), JourneyBlocks(BenchFrames - 1), JourneyFreed(BenchFrames - 1), JourneyPipes(BenchFrames - 1), JourneyPresent#(BenchFrames - 1)
Global JourneyFrameFile = 0
Global JourneyScoreLog# = 0
Global JourneyScoreCount = 0
Global JourneyLoadTotal# = 0
Global JourneySeamless = False
Global JourneyLastRun = -1

; Whether segment is in BENCH_SEGMENTS.
Function JourneyWanted(segment)
	If JourneySegments$ = "" Then Return True
	Return Instr("," + JourneySegments$ + ",", "," + SegmentName$(segment) + ",") > 0
End Function

; The loading screen: a dark picture with a bar, shown while a segment is made. SegmentCreate calls it a few times with how far it is
; (0 to 1); the time is part of load_ms, as the loading screens of games are.
Function JourneyLoading(text$, progress#)
	SetBuffer BackBuffer()
	ClsColor 8, 8, 12
	Cls
	w = GraphicsWidth() : h = GraphicsHeight()
	Color 200, 190, 160
	Text w / 2, h / 2 - 40, text$, True, True
	Color 60, 55, 50
	Rect w / 4, h / 2, w / 2, 16, False
	Color 200, 170, 90
	Rect w / 4 + 2, h / 2 + 2, Int((w / 2 - 4) * progress), 12, True
	ClsColor 0, 0, 0
	BenchFlip()
End Function

; Prefixes every " name=value" of values$ with the segment's name: " forest_name=value".
Function JourneyPrefix$(values$, segment$)
	out$ = ""
	rest$ = values$
	While rest$ <> ""
		p = Instr(rest$, " ", 2)
		If p = 0 Then
			part$ = rest$ : rest$ = ""
		Else
			part$ = Left$(rest$, p - 1) : rest$ = Mid$(rest$, p)
		EndIf
		out$ = out$ + " " + segment$ + "_" + Mid$(part$, 2)
	Wend
	Return out$
End Function

; The value at fraction q of the sorted times (0 = fastest, 1 = slowest) in ms.
Function JourneyQuantile#(q#)
	i = Int(BenchFrames * q)
	If i > BenchFrames - 1 Then i = BenchFrames - 1
	Return JourneySorted(i) / 1000
End Function

; The average of the slowest fraction q of the frames in ms (the "1% low" of games is this with q = 0.01, given as a frame time).
Function JourneyLow#(q#)
	n = Int(BenchFrames * q)
	If n < 1 Then n = 1
	sum# = 0
	For i = BenchFrames - n To BenchFrames - 1
		sum = sum + JourneySorted(i)
	Next
	Return sum / n / 1000
End Function

; Makes, draws, times and frees one segment and returns its part of the RESULT line.
Function JourneyRunSegment$(segment)
	name$ = SegmentName$(segment)
	BenchSeedRnd BenchSeed * 1009 + segment * 7919
	; A seamless segment that follows the one before it: no loading screen, no warmup.
	follows = JourneySeamless And JourneyLastRun = segment - 1 And JourneyLastRun > 0
	fresh = JourneySeamless = False Or JourneyLastRun < 0
	If JourneySeamless Then JourneySoundsPlayed = 0 Else JourneyResetCommon()
	warmup = BenchWarmup
	If follows Then warmup = 0
	created = BenchMicros()
	If fresh Then JourneyLoading "Loading " + SegmentName$(segment) + "...", 0
	SegmentCreate segment
	If fresh Then JourneyLoading "Loading " + SegmentName$(segment) + "...", 1
	create_ms# = (BenchMicros() - created) / 1000.0
	JourneyLoadTotal = JourneyLoadTotal + create_ms

	; The GPU times of bench_begin.bi count from the first frame of this segment.
	BenchGpuSeen = 0 : BenchGpuLag = -1 : BenchGpuFrames = 0
	BenchGpuScene = 0 : BenchGpu2D = 0 : BenchGpuCopy = 0 : BenchGpuPresent = 0 : BenchGpuFrame = 0

	total# = 0 : updates# = 0 : tris# = 0 : draws# = 0 : renderworld# = 0 : waiting# = 0
	final = warmup + BenchFrames - 1
	For frame = 0 To final
		u# = Float(frame) / Float(final + (final = 0))
		start = BenchMicros()
		SegmentUpdate segment, frame, u
		updated# = BenchMicros() - start
		SegmentRender segment
		If JourneyShotEvery > 0 Then
			If frame Mod JourneyShotEvery = 0 Then SaveBuffer BackBuffer(), JourneyShots$ + name$ + "_" + Right$("0000" + frame, 5) + ".webp", "lossless=1"
		EndIf
		BenchFlip()
		elapsed# = BenchMicros() - start
		If frame >= warmup Then
			JourneyTimes(frame - warmup) = elapsed
			total = total + elapsed
			updates = updates + updated
			JourneyUpd(frame - warmup) = updated : JourneyRw(frame - warmup) = 0 : JourneyGpu(frame - warmup) = -1
			JourneyTris(frame - warmup) = JourneyTrisRendered() : JourneyDraws(frame - warmup) = BenchDraws()
			tris = tris + JourneyTris(frame - warmup)
			draws = draws + JourneyDraws(frame - warmup)
			If BenchProfiling() Then
				JourneyRw(frame - warmup) = BenchProfile("RenderWorld")
				renderworld = renderworld + JourneyRw(frame - warmup)
				JourneyWait(frame - warmup) = BenchProfile("waiting for the GPU")
				JourneyDrains(frame - warmup) = BenchProfile("gpu drains") : JourneyBlocks(frame - warmup) = BenchProfile("memory blocks")
				JourneyFreed(frame - warmup) = BenchProfile("memory freed") : JourneyPipes(frame - warmup) = BenchProfile("pipelines built")
				JourneyPresent(frame - warmup) = BenchProfile("vkQueuePresentKHR")
				JourneyVram(frame - warmup) = Float(AvailVidMem64()) / 1048576.0
				JourneySubmit(frame - warmup) = BenchProfile("vkQueueSubmit")
				waiting = waiting + JourneyWait(frame - warmup)
			EndIf
		EndIf
		seen = BenchGpuSeen
		BenchGpuSample frame
		If BenchGpuSeen > seen And seen >= warmup And seen < warmup + BenchFrames Then JourneyGpu(seen - warmup) = BenchProfile("gpu frame") : JourneyIdle(seen - warmup) = BenchProfile("gpu idle")
	Next

	; With profiling the final picture is drawn again (untimed) until the GPU times of all timed frames are back, at most 10 seconds.
	If BenchProfiling() Then
		drain_start = BenchMicros()
		drain = 0
		While BenchGpuSeen < warmup + BenchFrames And BenchMicros() - drain_start < 10000000
			SegmentRender segment
			BenchFlip()
			BenchGpuSample final + 1 + drain
			drain = drain + 1
		Wend
	EndIf

	; A picture of the segment (BENCH_JOURNEY_SHOTS), drawn once more after the timed frames.
	If JourneyShots$ <> "" Then
		SegmentRender segment
		SaveBuffer BackBuffer(), JourneyShots$ + name$ + ".webp", "lossless=1"
		BenchFlip()
	EndIf

	; The segment's own values before it is freed.
	own$ = SegmentResult$(segment)

	If JourneyFrameFile <> 0 Then
		For i = 0 To BenchFrames - 1
			WriteLine JourneyFrameFile, Int(JourneyTimes(i))
		Next
	EndIf

	; Sorting the times (a Shell sort) gives the quantiles and the slowest frames.
	For i = 0 To BenchFrames - 1
		JourneySorted(i) = JourneyTimes(i)
	Next
	gap = BenchFrames / 2
	While gap > 0
		For i = gap To BenchFrames - 1
			v# = JourneySorted(i)
			j = i
			; And does not skip the second test, so the index is checked first.
			While j >= gap
				If JourneySorted(j - gap) <= v Then Exit
				JourneySorted(j) = JourneySorted(j - gap)
				j = j - gap
			Wend
			JourneySorted(j) = v
		Next
		gap = gap / 2
	Wend

	avg# = total / BenchFrames / 1000
	JourneyScoreLog = JourneyScoreLog + Log(avg)
	JourneyScoreCount = JourneyScoreCount + 1
	r$ = " load_ms=" + create_ms + " update_ms=" + (updates / BenchFrames / 1000)
	r$ = r$ + " ms_avg=" + avg + " ms_min=" + (JourneySorted(0) / 1000) + " ms_median=" + JourneyQuantile(0.5) + " ms_p95=" + JourneyQuantile(0.95)
	r$ = r$ + " ms_p99=" + JourneyQuantile(0.99) + " ms_p999=" + JourneyQuantile(0.999) + " ms_low1=" + JourneyLow(0.01) + " ms_low01=" + JourneyLow(0.001)
	r$ = r$ + " ms_max=" + (JourneySorted(BenchFrames - 1) / 1000) + " fps=" + (1000 / avg)
	r$ = r$ + " tris=" + Int(tris / BenchFrames) + " draws=" + Int(draws / BenchFrames)
	If BenchProfiling() Then
		cpu# = avg - waiting / BenchFrames
		r$ = r$ + " renderworld_ms=" + (renderworld / BenchFrames) + " gpu_wait_ms=" + (waiting / BenchFrames) + " cpu_ms=" + cpu
		If BenchGpuFrames > 0 Then
			gpu# = BenchGpuFrame / BenchGpuFrames
			r$ = r$ + " gpu_frames=" + BenchGpuFrames + " gpu_scene_ms=" + (BenchGpuScene / BenchGpuFrames) + " gpu_frame_ms=" + gpu
			r$ = r$ + " gpu_bound=" + (gpu > cpu)
		EndIf
	EndIf
	; The four slowest frames and where in the segment they were (per cent of its frames), to find hitches.
	For k = 1 To 4
		worst = -1
		For i = 0 To BenchFrames - 1
			If JourneyTimes(i) >= 0 Then
				If worst < 0 Then
					worst = i
				ElseIf JourneyTimes(i) > JourneyTimes(worst) Then
					worst = i
				EndIf
			EndIf
		Next
		If worst >= 0 Then
			r$ = r$ + " slow" + k + "_ms=" + (JourneyTimes(worst) / 1000) + " slow" + k + "_at=" + Int(100.0 * worst / BenchFrames)
			r$ = r$ + " slow" + k + "_update=" + (JourneyUpd(worst) / 1000) + " slow" + k + "_tris=" + JourneyTris(worst) + " slow" + k + "_draws=" + JourneyDraws(worst)
			If BenchProfiling() Then r$ = r$ + " slow" + k + "_rw=" + JourneyRw(worst) + " slow" + k + "_wait=" + JourneyWait(worst) + " slow" + k + "_gpu=" + JourneyGpu(worst)
			If BenchProfiling() Then
				prev = worst - 1
				If prev < 0 Then prev = worst
				r$ = r$ + " slow" + k + "_drainsb=" + JourneyDrains(prev) + " slow" + k + "_drains=" + JourneyDrains(worst) + " slow" + k + "_blocksb=" + JourneyBlocks(prev) + " slow" + k + "_blocks=" + JourneyBlocks(worst)
				r$ = r$ + " slow" + k + "_freedb=" + JourneyFreed(prev) + " slow" + k + "_freed=" + JourneyFreed(worst) + " slow" + k + "_pipesb=" + JourneyPipes(prev) + " slow" + k + "_pipes=" + JourneyPipes(worst)
				r$ = r$ + " slow" + k + "_presentb=" + JourneyPresent(prev) + " slow" + k + "_present=" + JourneyPresent(worst)
				r$ = r$ + " slow" + k + "_vramb=" + JourneyVram(prev) + " slow" + k + "_vram=" + JourneyVram(worst)
				r$ = r$ + " slow" + k + "_submitb=" + JourneySubmit(prev) + " slow" + k + "_submit=" + JourneySubmit(worst)
				r$ = r$ + " slow" + k + "_idleb=" + JourneyIdle(prev) + " slow" + k + "_idle=" + JourneyIdle(worst)
			EndIf
			JourneyTimes(worst) = -1 - JourneyTimes(worst)
		EndIf
	Next
	For i = 0 To BenchFrames - 1
		If JourneyTimes(i) < 0 Then JourneyTimes(i) = -1 - JourneyTimes(i)
	Next
	r$ = r$ + own$

	r$ = r$ + " warmup=" + warmup
	SegmentFree segment
	JourneyLastRun = segment
	; A seamless world goes with the last segment, or before a segment that does not follow on from this one.
	is_last = True
	If segment < JOURNEY_SEGMENTS Then
		If JourneyWanted(segment + 1) Then is_last = False
	EndIf
	If JourneySeamless = False Or is_last Then
		JourneyFreeWorld()
		JourneyLastRun = -1
	EndIf
	Return JourneyPrefix$(r$, name$)
End Function

; Frees the world of a segment (of the whole journey, when it is seamless).
Function JourneyFreeWorld()
	JourneyFreeCommon()
	ClearCollisions
	ClearWorld True, True, True
End Function

; Runs the journey: every wanted segment in order, then the RESULT line.
Function JourneyRun(journey$)
	JourneyMakeAssets()
	BenchEndCreation
	frame_file$ = GetEnv$("BENCH_FRAMETIMES")
	If frame_file$ <> "" Then JourneyFrameFile = WriteFile(frame_file$)
	started = BenchMicros()
	result$ = ""
	For segment = 1 To JOURNEY_SEGMENTS
		If JourneyWanted(segment) Then result$ = result$ + JourneyRunSegment$(segment)
	Next
	total# = (BenchMicros() - started) / 1000000.0
	If JourneyFrameFile <> 0 Then CloseFile JourneyFrameFile
	JourneyCleanupFiles()
	If JourneyScoreCount = 0 Then
		BenchWriteResult "ERROR no segment of " + journey$ + " matches BENCH_SEGMENTS=" + JourneySegments$
		Return
	EndIf
	score# = Exp(JourneyScoreLog / JourneyScoreCount)
	line$ = "RESULT frames=" + BenchFrames + " warmup=" + BenchWarmup + " seed=" + BenchSeed + " width=" + GraphicsWidth() + " height=" + GraphicsHeight()
	line$ = line$ + " depth=" + GraphicsDepth() + " scale=" + JourneyScale + " detail=" + JourneyDetail + " audio=" + JourneyAudio + " segments=" + JourneyScoreCount
	line$ = line$ + " assets_ms=" + BenchCreateMs + " load_ms=" + JourneyLoadTotal + " total_s=" + total + " score_ms=" + score + " score_fps=" + (1000 / score)
	BenchWriteResult line$ + result$
End Function
