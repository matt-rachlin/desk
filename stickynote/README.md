# stickynote

A yellow sticky note for the Linux desktop. One window, one note, written in Markdown: the line you are editing shows its raw Markdown and every other line is rendered. The note saves itself as you type.

GTK 4 and C++17, with cmark for Markdown.

## Build

You need CMake 3.20 or later, a C++17 compiler, and the GTK 4 and cmark development packages.

```bash
git clone https://github.com/matt-rachlin/desk
cd desk/stickynote
cmake -B build
cmake --build build
./build/stickynote
```

## Layout

| File | What it does |
|---|---|
| `src/main.cpp` | The window, the styling and cursor tracking |
| `src/markdown.cpp` | Renders Markdown in the text buffer, leaving the current line raw |
| `src/autosave.cpp` | Saves the note as it changes |

## Licence

MIT. See [LICENSE](LICENSE).
