# Third-party notices

`Spoke-Struo` (Apache License 2.0) carries code from the projects below under their respective permissive licenses.

## RoyalTerminal (MIT)

Source: https://github.com/royalapplications/RoyalTerminal, commit `c6e37fa` (v0.7.1), pure-managed VT and PTY slice
(`RoyalTerminal.Terminal`, `RoyalTerminal.Terminal.Vt.Managed`, `RoyalTerminal.Terminal.Vt.Default`,
`RoyalTerminal.Unicode`, `RoyalTerminal.Sixel`, `RoyalTerminal.Terminal.Pty.Windows`, `RoyalTerminal.Terminal.Pty.Unix`,
`RoyalTerminal.Terminal.Pty.Platform`, and `RoyalTerminal.Terminal.Transport.Pty`; none of RoyalTerminal's native
`libghostty-vt`, Avalonia, SkiaSharp, HarfBuzz, or `SSH.NET` dependencies are used).
Spoke-Struo builds it from [Spoke-Quadrum](https://github.com/Erlbon/Spoke-Quadrum): `src/Roda.TerminalCore/Upstream` there.

This slice also carries upstream algorithms and data noted in `THIRD-PARTY-NOTICES-terminal.txt` in the download:
- **Ghostty** (https://github.com/ghostty-org/ghostty, MIT, Copyright (c) 2024 Mitchell Hashimoto, Ghostty contributors)
  and **Zig 0.16.0** (https://github.com/ziglang/zig, MIT, Copyright (c) Zig contributors) — snapshot storage/hash/CRC32C
  algorithms and X11 color data.
- **Avalonia** (https://github.com/AvaloniaUI/Avalonia, MIT) — Unicode data accessor adaptation in `UnicodeData.cs`.
- **Unicode Character Database 18.0.0** (https://www.unicode.org/license.txt, Unicode License v3, Copyright © 2026
  Unicode, Inc.) — in `Unicode18Data.Generated.cs`.

```text
MIT License

Copyright (c) 2026 Royal Apps

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```
