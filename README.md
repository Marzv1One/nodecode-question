# question

Ask the operator a question with a floating dialog on their own screen: the `question` tool the model calls, and `/question Prompt? | yes,no` to drive it by hand. With choices, the dialog lists them (click or Up/Down + Enter), wrapping long labels in full and growing each row to fit; without, it shows a free-text field and OK. The tool's `allow_other=yes` adds an "Other…" row to choice dialogs that switches to a free-text field — that is the mixed mode: fixed choices plus a typed answer. Agents reading the tool schema are told to use it whenever the choices are not exhaustive (`question` tool, `allow_other` field doc). Esc cancels; the dialog closes itself after the section's `timeout` (default 120 s).

The dialog is a single native binary, `dialog/zig-out/bin/nodecode-question[.exe]`, built from the Zig/nanoui app in `dialog/` and **committed in this cell** — no other cell and no Zig needed at runtime. To rebuild after changing `dialog/src/main.zig`:

    cd ~/.nodecode/cells/marzv1one-question/dialog
    zig build -Doptimize=ReleaseFast   # Zig 0.17; see dialog/README.md

If the exe is missing, choice questions fall back to the fzf terminal picker (`ui-pick`); free-text questions report how to rebuild.

A nodecode cell: `cell.lisp` is the package `marzv1one-question`, `question.lisp` its code, loaded from source at every boot in the order `marzv1one-question.asd` lists them.
