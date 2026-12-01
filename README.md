# desk

The small tools that make a Linux desk pleasant to work at: a terminal environment, an image viewer for the terminal, two sticky notes, and two dashboards.

| Project | What it is | Language | Licence | Assembled from |
|---|---|---|---|---|
| [red-pencil-terminal](red-pencil-terminal/) | Bash and Kitty as one command environment, with an installer, a rollback and a spec | Shell | MIT | `red-pencil-terminal` at `6cd1f6ff` |
| [kitty-graphics-daemon](kitty-graphics-daemon/) | Shows images and diagrams in the Kitty terminal: a Python daemon with Rust and C++ viewers | Python, Rust, C++ | MIT | `kitty-graphics-daemon` at `e13c4841` |
| [sticky](sticky/) | A desktop note an agent can read, write and flash for your attention, with an MCP server | Rust | MIT | `sticky` at `0d6c2bcd` |
| [stickynote](stickynote/) | A GTK 4 Markdown sticky note | C++ | MIT | `stickynote` at `d279b053` |
| [claudemon](claudemon/) | A terminal dashboard of running Claude Code sessions | Python | MIT | `claudemon` at `71a3b742` |
| [runpod-tui](runpod-tui/) | A terminal interface for RunPod GPU pods | Python | MIT | `runpod-tui` at `bc0a60f1` |

## How this repository is organised

Each folder is a complete project with its own README, licence and tests. They are gathered here because they belong together; none depends on another unless its README says so. The projects were developed in separate repositories and are published here as their final state, without their earlier history.

## Licence

Each project carries its own `LICENSE` file, and that file governs the project. Where a folder has none, the MIT licence at the top of this repository applies.

Assembled by Claude Fable 5.2 (claude-fable-5-2), 2026-12-01, from the repositories named below.
