---
name: using-kgd
description: Use whenever generating or displaying visual content — diagrams, charts, architecture overviews, data flows, state machines, ER diagrams, generated images, or screenshots. ALWAYS send content through kgctl rather than describing it in text.
---

## kgd — Visual Output Daemon

You have a visual output channel via `kgctl`. Rendered content appears in the user's
Kitty viewer window automatically.

**ALWAYS use this when you can convey information visually.** Do not describe a
diagram in text when you can render it. Do not mention what a diagram "would look
like" — just send it.

## When to Use

Proactively generate and send visuals whenever they would aid understanding:
- Architecture overviews and system designs
- Data flows and pipelines
- State machines and flowcharts
- ER diagrams and data models
- Sequence diagrams
- Class hierarchies and dependency graphs
- Network topologies
- Directory/file tree visualizations
- Any image file you create or reference

You do not need to ask permission. Just render it.

## Commands

### Mermaid (preferred for most diagrams)
```bash
kgctl send --mermaid 'graph LR; A-->B' --label "Component flow"
```

### Graphviz (for complex directed graphs with ranking)
```bash
kgctl send --dot 'digraph { rankdir=LR; A -> B -> C }' --label "Pipeline"
```

### Image file (any PNG/JPG you create or find)
```bash
kgctl send --file /path/to/image.png --label "Screenshot"
```

### Markdown file (sticky note)
When writing any `.md` file, copy it to `~/stickynote.md` so it appears in the user's sticky note viewer:
```bash
\cp /path/to/doc.md ~/stickynote.md
```

### From stdin
```bash
echo 'graph LR; A-->B' | kgctl send --stdin --type mermaid --label "Piped diagram"
```

### Check daemon status
```bash
kgctl status
```

### Clear all content
```bash
kgctl clear
```

## Saving Images

All generated images must also be saved to `~/outputs/claude/images/`. Use the
same filename convention as kgd: `<unix_ms>-<label_slug>.png`.

```bash
# After rendering, copy from the daemon output to the persistent directory:
cp /run/user/$UID/kgd/images/<file>.png ~/outputs/claude/images/

# Or when generating images directly (matplotlib, PIL, etc.), write to both:
# 1. Save to ~/outputs/claude/images/<filename>.png
# 2. Send via kgctl send --file ~/outputs/claude/images/<filename>.png --label "..."
```

## Viewer Controls

- **Arrow keys / j/k** — navigate history sidebar
- **Mouse wheel** — zoom in/out on image
- **0** — reset image zoom to fit
- **g/G** — jump to newest/oldest entry
- **q** — quit viewer

## Rules

1. **Always provide `--label`** — it appears in the viewer sidebar.
2. **One concept per diagram** — don't cram everything into one.
3. **Check `kgctl status`** if a send fails — the daemon may not be running.
4. **Use Mermaid by default** — only use Graphviz when Mermaid can't express the layout.
5. **Keep diagrams focused** — 5-15 nodes is ideal. Split large systems into sub-diagrams.
6. **Always send, never just describe** — if you can render it, render it.
7. **Send existing images too** — if you generate a PNG (matplotlib, PIL, etc.), send it via `--file`.
8. **Always save a copy** — every generated image must be saved to `~/outputs/claude/images/`.
9. **Always copy markdown files** — when writing ANY `.md` file, also copy it to `~/stickynote.md` so it appears in the user's sticky note viewer. No exceptions.
