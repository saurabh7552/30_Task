# Names and behaviours the checking code uses

- `Image.dupe(self: Image, allocator: std.mem.Allocator) !Image` returns an independent deep copy: same size and pixel format, newly allocated pixel storage with equal contents, and a copy of the animation (loop count and every frame with its own pixel storage; a frame that shares the image's pixel storage in the original gets the copy's pixel storage).
- Colors convert with `value.to.color(color.Colorf32)`; this works for the grayscale-with-alpha colors (`Grayscale8Alpha`, `Grayscale16Alpha`) as well, keeping their alpha. The old `toColorf32()` helper is one of the deprecated things that was removed.
- `PixelFormatConverter.convert` can convert `grayscale2` and `indexed2` pixels to `sega_bgr222` and `sega_bgr444`.
- `Image.detectFormatFromFilePath(io, path, buffer)` keeps its signature.
- The test fixtures are read from `../test-suite/fixtures/` relative to the repository root.
