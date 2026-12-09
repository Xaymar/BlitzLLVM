; BlitzLLVM side of the see_through benchmark, next to bench_llvm.bi: what only this benchmark needs.

; BENCH_SORT 1 sorts the see-through triangles on the GPU (GraphicsOrderIndependentTransparency 6, #957), 0 draws them by entity as before.
Function BenchSortTriangles(on)
	If on Then
		GraphicsOrderIndependentTransparency 6
	Else
		GraphicsOrderIndependentTransparency 0
	EndIf
End Function
