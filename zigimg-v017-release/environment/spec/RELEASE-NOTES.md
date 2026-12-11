# zigimg for Zig 0.17.0 (from the Zig 0.16.0 release): what changed

This is the release list for the zigimg release made for Zig 0.17.0, with pull request numbers and authors removed. It says what changed, not how. The library is built with the installed Zig 0.17.0 (`zig`); the old Zig 0.16.0 compiler is at `/opt/zig-0.16.0/zig` for comparison. Image fixtures for the tests are in `/workspace/test-suite`.

- Release to be compatible with Zig 0.17.0 (migrate the library to the Zig 0.17 standard library and language changes).
- tests: skip fixture-dependent cases without test-suite checkout.
- Replace leftover `**` operator usage with splat.
- Remove some deprecated things.
- Fix creating images from 16 bit grayscale pixels.
- JPEG: add an overflow guard (crafted DC coefficient and IDCT overflow fixtures are rejected as unsupported).
- GIF: guard the LZW decoder against `next_code` overflow.
- Fix JPEG restart counting for 4:2:0 scans.
- Allow a special-purpose block between a GIF graphic control and its image.
- Skip a zero byte between GIF blocks.
- Read skipped GIF bytes with `takeByte`.
- Keep finished GIF frames when the file ends early.
- Treat every single-component JPEG scan as non-interleaved.
- Fix SGI 64-bit RGBA reading alpha from the wrong buffer.
- Fix a typo.
