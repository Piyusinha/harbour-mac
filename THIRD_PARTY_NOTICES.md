# Third-party notices

Harbor is licensed under the GNU General Public License v3.0 (see [LICENSE](LICENSE)).
It includes code adapted from the projects below. Their notices are reproduced here as
their licenses require.

---

## Stats

<https://github.com/exelban/stats>. SMC access and CPU usage sampling
(`Sources/HarborPlatform/Stats/`).

```
MIT License

Copyright (c) 2019 Serhiy Mytrovtsiy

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

## HotKey

<https://github.com/soffes/HotKey>. Global shortcut registration
(`Sources/HarborPlatform/System/CarbonHotKeyService.swift`).

```
MIT License

Copyright (c) 2017–2019 Sam Soffes, http://soff.es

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

## KeyboardShortcuts

<https://github.com/sindresorhus/KeyboardShortcuts>. Global shortcut handling
(`Sources/HarborPlatform/System/CarbonHotKeyService.swift`).

```
MIT License

Copyright (c) Sindre Sorhus <sindresorhus@gmail.com> (https://sindresorhus.com)

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
```


## Speak

<https://github.com/mugoosse/speak>. Microphone capture, the dictation shortcut (event tap,
modifier chords), clipboard paste, sound cues and the macOS 26 speech engine, adapted for
Harbor's Dictation extension (`Sources/HarborDictationPlugin/` and
`Sources/HarborCore/Features/Dictation/DictationShortcut.swift`). Each adapted file names
its origin and says what Harbor changed (modified 2026-12-06).

```
Copyright (C) 2026 Maxime Goossens.

Speak is free software: you can redistribute it and/or modify it under the terms of the
GNU Affero General Public License as published by the Free Software Foundation, version 3.
```

The full licence text is in [LICENSES/AGPL-3.0.txt](LICENSES/AGPL-3.0.txt). Harbor's own code
stays under the GPL-3.0; section 13 of each licence allows the two to be combined, and the
AGPL's network clause (section 13 of the AGPL) applies to the combined work. Harbor's
complete source, including these files, is published at
<https://github.com/Piyusinha/harbour-mac>.

---

Projects studied for ideas only (no code copied): DockDoor and alt-tab-macos (GPL-3.0),
mediaremote-adapter / media-control (BSD-3-Clause, used as an optional external tool),
SwiftBar, Raycast and VS Code (MIT), Claude Island, Notchi, Atoll and CodexBar.
