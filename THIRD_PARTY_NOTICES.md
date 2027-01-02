# Third-party notices for Reverie

The [game license](LICENSE) covers Reverie's proprietary content. The components below retain their own terms. This inventory follows [build.zig.zon](build.zig.zon), [build.zig](build.zig) and the Windows build with Zig 0.14.1. Source links point to the pinned copies where available.

When distributing the game, include this file and both font notices in a form users can read. Keep upstream notices with any redistributed source. The Zig install target installs the executable only. The [playtest packager](tools/playtest.py) includes the game license, this file and both font notices. Relative links to source files refer to the checkout.

## Fonts

### Balthazar Regular

[Source](https://github.com/google/fonts/blob/main/ofl/balthazar/Balthazar-Regular.ttf) · `src/assets/Balthazar-Regular.ttf` · SIL Open Font License (OFL) 1.1 · [src/assets/Balthazar-OFL.txt](src/assets/Balthazar-OFL.txt)

```text
Copyright (c) 2011, Dario Manuel Muhafara (http://www.tipo.net.ar),
with Reserved Font Name "Balthazar".
```

### Source Sans 3 Regular

[Source](https://github.com/adobe-fonts/source-sans/blob/release/TTF/SourceSans3-Regular.ttf) · `src/assets/SourceSans3-Regular.ttf` · SIL Open Font License (OFL) 1.1 · [src/assets/SourceSans3-OFL.txt](src/assets/SourceSans3-OFL.txt)

```text
Copyright 2010-2024 Adobe (http://www.adobe.com/), with Reserved Font Name 'Source'. All Rights Reserved. Source is a trademark of Adobe in the United States and/or other countries.
```

Both fonts may be bundled and sold with software under the OFL. Keep the copyright and license with each copy. The fonts may not be sold by themselves. The reserved font names carry restrictions on modified versions.

## Artwork and shaders

- [DawnBringer 16 (DB16)](https://pixeljoint.com/forum/printer_friendly_posts.asp?TID=12795) supplies 16 RGB values in [src/retro.frag](src/retro.frag). DawnBringer, 2011. The author explicitly permits free use in games. No formal license or copyright line was posted. The four other swatches reproduce high-intensity CGA colors.
- The HUD borders come from [zig-roguelike-scratch](https://github.com/blinkbat/zig-roguelike-scratch/tree/HEAD/assets/ui). Its [art records](https://github.com/blinkbat/zig-roguelike-scratch/blob/HEAD/docs/ART_PROVENANCE.md) identify the original border, corner and rails as owner-painted. Reverie adapts the small border. See [panel previews](docs/VERIFY.md#panel-previews).
- No third-party shader source, sprite library or model pack was identified in the project files. Raylib audio is disabled. Reverie uses miniaudio directly for recording, playback and WAV input. The default bitmap font and built-in shaders come with raylib. Raygui embeds its own icon set.

## Sounds

`src/assets/sounds.bank` contains edited recordings from these packs. Each is dedicated to the public domain under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) and needs no credit. Recordings from the other CC0 packs in the [sound library](docs/SOUNDS.md#sound-packs) may join them on the same terms.

| Pack | Author |
| --- | --- |
| [Impact Sounds](https://kenney.nl/assets/impact-sounds) and [RPG Audio](https://kenney.nl/assets/rpg-audio) | Kenney |
| Medieval [weapon impacts](https://opengameart.org/node/146863) and [weapon textures](https://opengameart.org/content/medieval-sound-effects-weapon-textures) | Ben Jaszczak and Brian Nelson, Still North Media |
| [80 CC0 RPG SFX](https://opengameart.org/content/80-cc0-rpg-sfx) and [25 CC0 bang / firework SFX](https://opengameart.org/content/25-cc0-bang-firework-sfx) | rubberduck |

## Items to verify before distribution

No reviewed license expressly prohibits commercial distribution with the game. The items below have incomplete source or permission records. A repository location only identifies where the item was found.

| Item | Source record | What remains unknown |
| --- | --- | --- |
| `src/assets/hero-paper.png` | [Initial artwork](https://github.com/blinkbat/zig-arpg/blob/63ae9ae107fb2a20dd901e2d4443dca7c0f82848/src/assets/hero-paper.png) | Embedded texture. Original creator, copyright and reuse terms unverified. |
| `src/assets/hud-items.png` | [HUD artwork](https://github.com/blinkbat/zig-arpg/blob/fc61fef042da7dfff0912e55b205b35cc3e00d83/src/assets/hud-items.png) | Historical artwork, absent from the current source tree. Original creator, copyright and reuse terms unverified. |
| `concept-art/the-traveler.png` and `concept-art/tree.png` | [Concept art](https://github.com/blinkbat/zig-arpg/tree/63ae9ae107fb2a20dd901e2d4443dca7c0f82848/concept-art) | Reference images outside the game build. Original creators, copyright and reuse terms unverified. |
| DB16 | [Author's permission](https://pixeljoint.com/forum/printer_friendly_posts.asp?TID=12795) | The author allows game use without specifying terms for separate redistribution of the palette. |
| Code adapted from sibling projects | [Development notes](README.md#development) and [zig-soulslike](https://github.com/blinkbat/zig-soulslike) | The build, loop, camera and XInput loader come from `zig-lttp` (local source, no remote recorded). Hero motion comes from `zig-soulslike`. The histories credit David Bennett and blinkbat respectively. No separate license or copyright statement was found for these portions. Confirm ownership or permission for any outside contributions. |

## Dependencies

Zig fetches raylib-zig, which [pins raylib and raygui](https://github.com/raylib-zig/raylib-zig/blob/731884848a1c5480ee58f38d5b787c501925cbe2/build.zig.zon). Its build adds raygui to the raylib library. These sources live in Zig's package cache. This inventory covers the libraries before the linker discards unused routines.

| Component and source | License | Copyright |
| --- | --- | --- |
| [raylib-zig 5.6.0-dev](https://github.com/raylib-zig/raylib-zig/tree/731884848a1c5480ee58f38d5b787c501925cbe2) | MIT | Copyright (c) 2020 Nikolas Wipper |
| [raylib 5.5.0](https://github.com/raysan5/raylib/tree/bdda18656b301303b711785db48ac311655bb3d9) | zlib/libpng | Copyright (c) 2013-2025 Ramon Santamaria (@raysan5) |
| [raygui](https://github.com/raysan5/raygui/tree/1536ae35c7b42d863135f4181fd2a225e531f68b) | zlib/libpng | Copyright (c) 2014-2025 Ramon Santamaria (@raysan5) |
| [Zig 0.14.1 standard library and runtime](https://github.com/ziglang/zig/tree/0.14.1/lib) | MIT | Copyright (c) Zig contributors |
| [MinGW-w64 runtime supplied by Zig](https://github.com/ziglang/zig/tree/0.14.1/lib/libc/mingw) | ZPL 2.1 with file-specific terms reproduced below | Copyright (c) 2009 - 2013 by the mingw-w64 project |

### Components in raylib

Raylib's zlib/libpng license also covers these modules with their own copyright lines.

| Module and source | Copyright |
| --- | --- |
| [raymath](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/raymath.h) | Copyright (c) 2015-2025 Ramon Santamaria (@raysan5) |
| [rlgl](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/rlgl.h) and [rgestures](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/rgestures.h) | Copyright (c) 2014-2025 Ramon Santamaria (@raysan5) |
| [rcamera](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/rcamera.h) | Copyright (c) 2022-2025 Christoph Wagner (@Crydsch) & Ramon Santamaria (@raysan5) |
| [rglfw](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/rglfw.c) | Copyright (c) 2017-2025 Ramon Santamaria (@raysan5) |

Links in this table identify the copies under [raylib's external sources](https://github.com/raysan5/raylib/tree/bdda18656b301303b711785db48ac311655bb3d9/src/external). Dual-licensed components use the MIT option here.

| Component and source | License | Copyright or authorship |
| --- | --- | --- |
| [miniaudio 0.11.22](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/miniaudio.h) | MIT No Attribution | Copyright 2025 David Reid |
| [GLFW 3.4](https://github.com/raysan5/raylib/tree/bdda18656b301303b711785db48ac311655bb3d9/src/external/glfw) | zlib/libpng | Copyright (c) 2002-2006 Marcus Geelnard and Copyright (c) 2006-2019 Camilla Löwy |
| [SDL_GameControllerDB mappings in GLFW](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/glfw/src/mappings.h) | zlib | Copyright (C) 1997-2013 Sam Lantinga <slouken@libsdl.org> |
| [glad generated OpenGL loader](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/glad.h) | [CC0 option for generated code](https://github.com/Dav1dde/glad#license) | Generated by glad 2.0.0-beta. Generator copyright (c) 2013-2022 David Herberth |
| [Khronos platform header in glad](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/glad.h#L2043) | MIT-style | Copyright (c) 2008-2018 The Khronos Group Inc. |
| [stb_image](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/stb_image.h), [stb_image_write](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/stb_image_write.h), [stb_image_resize2](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/stb_image_resize2.h), [stb_perlin](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/stb_perlin.h), [stb_rect_pack](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/stb_rect_pack.h), [stb_truetype](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/stb_truetype.h) | MIT or public domain | Copyright (c) 2017 Sean Barrett |
| [msf_gif](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/msf_gif.h) | MIT or public domain | Copyright (c) 2021 Miles Fogle |
| [sdefl](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/sdefl.h) and [sinfl](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/sinfl.h) | MIT or public domain | Copyright (c) 2020-2023 Micha Mettke |
| [QOI](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/qoi.h) | MIT | Copyright (c) 2021, Dominic Szablewski - https://phoboslab.org |
| [rl_gputex](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/rl_gputex.h) | zlib/libpng | Copyright (c) 2013-2022 Ramon Santamaria (@raysan5) |
| [rprand](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/rprand.h) | zlib/libpng | Copyright (c) 2023 Ramon Santamaria (@raysan5) |
| [xoshiro128\*\*](https://prng.di.unimi.it/xoshiro128starstar.c) and [SplitMix64](https://prng.di.unimi.it/splitmix64.c) in rprand | CC0 1.0 | David Blackman and Sebastiano Vigna (2018), Sebastiano Vigna (2015) |
| [tinyobj_loader_c](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/tinyobj_loader_c.h) | MIT | Copyright (c) 2016 - 2019 Syoyo Fujita and many contributors. |
| [cgltf](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/cgltf.h) | MIT | Copyright (c) 2018-2021 Johannes Kuhlmann |
| [jsmn in cgltf](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/cgltf.h#L6722) | MIT | Copyright (c) 2010 Serge A. Zaitsev |
| [vox_loader](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/vox_loader.h) | MIT | Copyright (c) 2021 Johann Nadalutti. |
| [Model 3D SDK](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/m3d.h) | MIT with public-domain stb portions | Copyright (C) 2020 bzt (bztsrc@gitlab) |
| [par_shapes](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/par_shapes.h) | MIT | Copyright (c) 2019 Philip Rideout |
| [Win32 clipboard helper](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/win32_clipboard.h) | raylib zlib/libpng | [Contributed to raylib by Everton Jr.](https://github.com/raysan5/raylib/pull/4459) No separate copyright line. |
| [Win32 dirent fallback](https://github.com/raysan5/raylib/blob/bdda18656b301303b711785db48ac311655bb3d9/src/external/dirent.h) for MSVC or Tiny C | Kevlin Henney permissive notice | Copyright Kevlin Henney, 1997, 2003. All rights reserved. |

### Windows runtime

The [MinGW-w64 sources](https://github.com/ziglang/zig/tree/0.14.1/lib/libc/mingw) also include winpthreads, BSD string and option routines, gdtoa and printf formatting. Their file-specific notices follow the runtime license below. The public-domain math wrappers credit the [Cephes library](https://netlib.org/cephes/) for portions of `hypotl.c` (Copyright 1984, 1987, 1989 by Stephen L. Moshier) and `erfl.c` (Copyright 1984, 1995 by Stephen L. Moshier).

### Build services and system libraries

For macOS builds, [build.zig](build.zig) also requests the pinned [xcode-frameworks](https://github.com/Corendos/xcode-frameworks/tree/9a45f3ac977fd25dff77e58c6de1870b6808c4a7) dependency for framework, include and library search paths. The Windows build skips it.

The [CI workflow](.github/workflows/check.yml) uses [actions/checkout](https://github.com/actions/checkout/blob/3d3c42e5aac5ba805825da76410c181273ba90b1/LICENSE) and [actions/cache](https://github.com/actions/cache/blob/55cc8345863c7cc4c66a329aec7e433d2d1c52a9/LICENSE). Both use the MIT license, Copyright (c) 2018 GitHub, Inc. and contributors. They run on the build host only. The workflow also uses [actions/upload-artifact](https://github.com/actions/upload-artifact/tree/cf430e030ddbb5b0abf93d22962f4752f3646cd9) to publish playtest archives.

Windows supplies the system libraries, including [XInput](https://learn.microsoft.com/en-us/windows/win32/xinput/xinput-versions), under Microsoft's platform terms. No system DLLs are bundled. Raylib's optional Apple and Emscripten toolchains, alternative window backends, audio libraries and example assets are outside this build.

## License texts

The two complete OFL texts are linked in [Fonts](#fonts). The following notices come from the pinned dependencies and toolchain.

### raylib-zig

```text
MIT License

Copyright (c) 2020 Nikolas Wipper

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

### raylib

```text
Copyright (c) 2013-2025 Ramon Santamaria (@raysan5)

This software is provided "as-is", without any express or implied warranty. In no event
will the authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial
applications, and to alter it and redistribute it freely, subject to the following restrictions:

  1. The origin of this software must not be misrepresented; you must not claim that you
  wrote the original software. If you use this software in a product, an acknowledgment
  in the product documentation would be appreciated but is not required.

  2. Altered source versions must be plainly marked as such, and must not be misrepresented
  as being the original software.

  3. This notice may not be removed or altered from any source distribution.
```

### raygui

```text
zlib License

Copyright (c) 2014-2025 Ramon Santamaria (@raysan5)

This software is provided "as-is", without any express or implied warranty. In no event
will the authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial
applications, and to alter it and redistribute it freely, subject to the following restrictions:

  1. The origin of this software must not be misrepresented; you must not claim that you
  wrote the original software. If you use this software in a product, an acknowledgment
  in the product documentation would be appreciated but is not required.

  2. Altered source versions must be plainly marked as such, and must not be misrepresented
  as being the original software.

  3. This notice may not be removed or altered from any source distribution.
```

### GLFW

```text
Copyright (c) 2002-2006 Marcus Geelnard

Copyright (c) 2006-2019 Camilla Löwy

This software is provided 'as-is', without any express or implied
warranty. In no event will the authors be held liable for any damages
arising from the use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not
   claim that you wrote the original software. If you use this software
   in a product, an acknowledgment in the product documentation would
   be appreciated but is not required.

2. Altered source versions must be plainly marked as such, and must not
   be misrepresented as being the original software.

3. This notice may not be removed or altered from any source
   distribution.
```

### SDL_GameControllerDB

```text
Simple DirectMedia Layer
Copyright (C) 1997-2013 Sam Lantinga <slouken@libsdl.org>

This software is provided 'as-is', without any express or implied warranty.
In no event will the authors be held liable for any damages arising from the
use of this software.

Permission is granted to anyone to use this software for any purpose,
including commercial applications, and to alter it and redistribute it
freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not
   claim that you wrote the original software. If you use this software
   in a product, an acknowledgment in the product documentation would
   be appreciated but is not required.

2. Altered source versions must be plainly marked as such, and must not be
   misrepresented as being the original software.

3. This notice may not be removed or altered from any source distribution.
```

### Khronos platform header

```text
Copyright (c) 2008-2018 The Khronos Group Inc.

Permission is hereby granted, free of charge, to any person obtaining a
copy of this software and/or associated documentation files (the
"Materials"), to deal in the Materials without restriction, including
without limitation the rights to use, copy, modify, merge, publish,
distribute, sublicense, and/or sell copies of the Materials, and to
permit persons to whom the Materials are furnished to do so, subject to
the following conditions:

The above copyright notice and this permission notice shall be included
in all copies or substantial portions of the Materials.

THE MATERIALS ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT.
IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY
CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT,
TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE
MATERIALS OR THE USE OR OTHER DEALINGS IN THE MATERIALS.
```

### stb libraries

```text
Copyright (c) 2017 Sean Barrett
Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:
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

### msf_gif

```text
Copyright (c) 2021 Miles Fogle
Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:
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

### sdefl and sinfl

```text
Copyright (c) 2020-2023 Micha Mettke
Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is furnished to do
so, subject to the following conditions:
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

### QOI

```text
Copyright (c) 2021, Dominic Szablewski - https://phoboslab.org
SPDX-License-Identifier: MIT

MIT License

Copyright (c) 2022 Dominic Szablewski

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

### rl_gputex

```text
Copyright (c) 2013-2022 Ramon Santamaria (@raysan5)

This software is provided "as-is", without any express or implied warranty. In no event
will the authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial
applications, and to alter it and redistribute it freely, subject to the following restrictions:

  1. The origin of this software must not be misrepresented; you must not claim that you
  wrote the original software. If you use this software in a product, an acknowledgment
  in the product documentation would be appreciated but is not required.

  2. Altered source versions must be plainly marked as such, and must not be misrepresented
  as being the original software.

  3. This notice may not be removed or altered from any source distribution.
```

### rprand

```text
Copyright (c) 2023 Ramon Santamaria (@raysan5)

This software is provided "as-is", without any express or implied warranty. In no event
will the authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial
applications, and to alter it and redistribute it freely, subject to the following restrictions:

  1. The origin of this software must not be misrepresented; you must not claim that you
  wrote the original software. If you use this software in a product, an acknowledgment
  in the product documentation would be appreciated but is not required.

  2. Altered source versions must be plainly marked as such, and must not be misrepresented
  as being the original software.

  3. This notice may not be removed or altered from any source distribution.
```

### xoshiro128 and SplitMix64

```text
Written in 2018 by David Blackman and Sebastiano Vigna (vigna@acm.org)

To the extent possible under law, the author has dedicated all copyright
and related and neighboring rights to this software to the public domain
worldwide. This software is distributed without any warranty.

See <http://creativecommons.org/publicdomain/zero/1.0/>.

Written in 2015 by Sebastiano Vigna (vigna@acm.org)

To the extent possible under law, the author has dedicated all copyright
and related and neighboring rights to this software to the public domain
worldwide. This software is distributed without any warranty.

See <http://creativecommons.org/publicdomain/zero/1.0/>.
```

### tinyobj_loader_c

```text
The MIT License (MIT)

Copyright (c) 2016 - 2019 Syoyo Fujita and many contributors.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

### cgltf

```text
Copyright (c) 2018-2021 Johannes Kuhlmann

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

### jsmn

```text
Copyright (c) 2010 Serge A. Zaitsev

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

### vox_loader

```text
The MIT License (MIT)

Copyright (c) 2021 Johann Nadalutti.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

### Model 3D SDK

```text
Copyright (C) 2020 bzt (bztsrc@gitlab)

Permission is hereby granted, free of charge, to any person
obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use, copy,
modify, merge, publish, distribute, sublicense, and/or sell copies
of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
DEALINGS IN THE SOFTWARE.
```

### par_shapes

```text
Copyright (c) 2019 Philip Rideout

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

### Win32 dirent fallback

```text
Copyright Kevlin Henney, 1997, 2003. All rights reserved.

Permission to use, copy, modify, and distribute this software and its
documentation for any purpose is hereby granted without fee, provided
that this copyright and permissions notice appear in all copies and
derivatives.

This software is supplied "as is" without express or implied warranty.

But that said, if there are any problems please get in touch.
```

### Zig

```text
The MIT License (Expat)

Copyright (c) Zig contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.
```

### MinGW-w64

```text
With exception of certain parts that are prominently marked as being
in the Public Domain, BSD, or LGPL this Software is provided under the
Zope Public License (ZPL) Version 2.1.

Copyright (c) 2009 - 2013 by the mingw-w64 project

See the AUTHORS file for the list of contributors to the mingw-w64 project.

This license has been certified as open source. It has also been designated
as GPL compatible by the Free Software Foundation (FSF).

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

   1. Redistributions in source code must retain the accompanying copyright
      notice, this list of conditions, and the following disclaimer.
   2. Redistributions in binary form must reproduce the accompanying
      copyright notice, this list of conditions, and the following disclaimer
      in the documentation and/or other materials provided with the
      distribution.
   3. Names of the copyright holders must not be used to endorse or promote
      products derived from this software without prior written permission
      from the copyright holders.
   4. The right to distribute this software or to use it for any purpose does
      not give you the right to use Servicemarks (sm) or Trademarks (tm) of
      the copyright holders.  Use of them is covered by separate agreement
      with the copyright holders.
   5. If any files are modified, you must cause the modified files to carry
      prominent notices stating that you changed the files and the date of
      any change.

Disclaimer

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS ``AS IS'' AND ANY EXPRESSED
OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES
OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO
EVENT SHALL THE COPYRIGHT HOLDERS BE LIABLE FOR ANY DIRECT, INDIRECT,
INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT
LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA,
OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE,
EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### MinGW-w64 winpthreads (MIT)

```text
Copyright (c) 2011-2016  mingw-w64 project
Copyright (c) 2013 mingw-w64 project
Copyright (c) 2011, 2014 mingw-w64 project
Copyright (c) 2015 Intel Corporation

Permission is hereby granted, free of charge, to any person obtaining a
copy of this software and associated documentation files (the "Software"),
to deal in the Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, sublicense,
and/or sell copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER
DEALINGS IN THE SOFTWARE.
```

### MinGW-w64 strtok_r (BSD 3-Clause)

```text
Copyright (c) 1998 Softweyr LLC.  All rights reserved.

strtok_r, from Berkeley strtok
Oct 13, 1998 by Wes Peters <wes@softweyr.com>

Copyright (c) 1988, 1993
    The Regents of the University of California.  All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notices, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notices, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.
3. Neither the name of the University nor the names of its contributors
   may be used to endorse or promote products derived from this software
   without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY SOFTWEYR LLC, THE REGENTS AND CONTRIBUTORS
``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A
PARTICULAR PURPOSE ARE DISCLAIMED.  IN NO EVENT SHALL SOFTWEYR LLC, THE
REGENTS, OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED
TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR
PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF
LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING
NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```

### MinGW-w64 getopt (ISC and BSD)

```text
Copyright (c) 2002 Todd C. Miller <Todd.Miller@courtesan.com>

Permission to use, copy, modify, and distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

Sponsored in part by the Defense Advanced Research Projects
Agency (DARPA) and Air Force Research Laboratory, Air Force
Materiel Command, USAF, under agreement number F39502-99-1-0512.

Copyright (c) 2000 The NetBSD Foundation, Inc.
All rights reserved.

This code is derived from software contributed to The NetBSD Foundation
by Dieter Baron and Thomas Klausner.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE NETBSD FOUNDATION, INC. AND CONTRIBUTORS
``AS IS'' AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED
TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR
PURPOSE ARE DISCLAIMED.  IN NO EVENT SHALL THE FOUNDATION OR CONTRIBUTORS
BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR
CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF
SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS
INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```

### MinGW-w64 gdtoa (Lucent permissive license)

```text
Copyright (C) 1997, 1998 Lucent Technologies
Copyright (C) 1998 by Lucent Technologies
Copyright (C) 1998, 1999 by Lucent Technologies
Copyright (C) 2000 by Lucent Technologies
Copyright (C) 1998-2001 by Lucent Technologies
Copyright (C) 1998, 2000 by Lucent Technologies
All Rights Reserved

Permission to use, copy, modify, and distribute this software and
its documentation for any purpose and without fee is hereby
granted, provided that the above copyright notice appear in all
copies and that both that the copyright notice and this
permission notice and warranty disclaimer appear in supporting
documentation, and that the name of Lucent or any of its entities
not be used in advertising or publicity pertaining to
distribution of the software without specific, written prior
permission.

LUCENT DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE,
INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS.
IN NO EVENT SHALL LUCENT OR ANY OF ITS ENTITIES BE LIABLE FOR ANY
SPECIAL, INDIRECT OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER
IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF
THIS SOFTWARE.
```

### MinGW-w64 gdtoa (David M. Gay permissive notices)

```text
The author of this software is David M. Gay.

Copyright (C) 2004 by David M. Gay.
All Rights Reserved
Based on material in the rest of /netlib/fp/gdota.tar.gz,
which is copyright (C) 1998, 2000 by Lucent Technologies.

Permission to use, copy, modify, and distribute this software and
its documentation for any purpose and without fee is hereby
granted, provided that the above copyright notice appear in all
copies and that both that the copyright notice and this
permission notice and warranty disclaimer appear in supporting
documentation, and that the name of Lucent or any of its entities
not be used in advertising or publicity pertaining to
distribution of the software without specific, written prior
permission.

LUCENT DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE,
INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS.
IN NO EVENT SHALL LUCENT OR ANY OF ITS ENTITIES BE LIABLE FOR ANY
SPECIAL, INDIRECT OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER
IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF
THIS SOFTWARE.

The author of this software is David M. Gay.

Copyright (C) 2005 by David M. Gay
All Rights Reserved

Permission to use, copy, modify, and distribute this software and its
documentation for any purpose and without fee is hereby granted,
provided that the above copyright notice appear in all copies and that
both that the copyright notice and this permission notice and warranty
disclaimer appear in supporting documentation, and that the name of
the author or any of his current or former employers not be used in
advertising or publicity pertaining to distribution of the software
without specific, written prior permission.

THE AUTHOR DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE,
INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS.  IN
NO EVENT SHALL THE AUTHOR OR ANY OF HIS CURRENT OR FORMER EMPLOYERS BE
LIABLE FOR ANY SPECIAL, INDIRECT OR CONSEQUENTIAL DAMAGES OR ANY
DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS
SOFTWARE.
```

### MinGW-w64 printf formatting (Keith Marshall and Lucent permissive notices)

```text
Written by Keith Marshall <keithmarshall@users.sourceforge.net>

This is free software.  You may redistribute and/or modify it as you
see fit, without restriction of copyright.

This software is provided "as is", in the hope that it may be useful,
but WITHOUT WARRANTY OF ANY KIND, not even any implied warranty of
MERCHANTABILITY, nor of FITNESS FOR ANY PARTICULAR PURPOSE.  At no
time will the author accept any form of liability for any damages,
however caused, resulting from the use of this software.

The elements of this implementation which deal with the formatting
of floating point numbers, (i.e. the `%e', `%E', `%f', `%F', `%g'
and `%G' format specifiers, but excluding the hexadecimal floating
point `%a' and `%A' specifiers), make use of the `__gdtoa' function
written by David M. Gay, and are modelled on his sample code, which
has been deployed under its accompanying terms of use:--
Copyright (C) 1997, 1999, 2001 Lucent Technologies
All Rights Reserved

Permission to use, copy, modify, and distribute this software and
its documentation for any purpose and without fee is hereby
granted, provided that the above copyright notice appear in all
copies and that both that the copyright notice and this
permission notice and warranty disclaimer appear in supporting
documentation, and that the name of Lucent or any of its entities
not be used in advertising or publicity pertaining to
distribution of the software without specific, written prior
permission.

LUCENT DISCLAIMS ALL WARRANTIES WITH REGARD TO THIS SOFTWARE,
INCLUDING ALL IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS.
IN NO EVENT SHALL LUCENT OR ANY OF ITS ENTITIES BE LIABLE FOR ANY
SPECIAL, INDIRECT OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER
IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF
THIS SOFTWARE.
```
