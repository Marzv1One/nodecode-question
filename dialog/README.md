# dialog

The floating ask-the-operator dialog for the `marzv1one-question` cell, as a
single native binary written in Zig with
[nanoui](https://github.com/justrach/nanoui) (v0.14.12, pinned in
`build.zig.zon`). On Windows it draws with Direct3D 11 — no WebView2, no
runtime beside the exe.

Build (Zig 0.17.x):

    cd ~/.nodecode/cells/marzv1one-question/dialog
    zig build -Doptimize=ReleaseFast

Run the headless layout regression tests:

    zig build test

Protocol — one JSON request on stdin
`{"question":..., "title":..., "choices":[...], "timeout":N, "allow_other":bool}`
(null fields are tolerated), one JSON answer on stdout: exit 0
`{"status":"answered","answer":...}`, exit 3 `{"status":"cancelled"}` (Esc /
window close), exit 4 `{"status":"timeout"}`, exit 2
`{"status":"invalid","error":...}`.

UI: always-on-top, skip-taskbar window. With `choices`, a scrollable list of
rows (click, or Up/Down + Enter); long labels wrap in full and each row grows
to fit its lines instead of truncating with an ellipsis. Without choices, a
free-text field and an OK button appear (Enter submits). With `allow_other`
and choices, an extra "Other…" row switches the dialog to the free-text field. Esc cancels. The `timeout` seconds are
enforced with a timer that closes the dialog.

Headless smoke test of the stdin/stdout JSON path (no window):

    NODECODE_QUESTION_SELFTEST=1 zig-out/bin/nodecode-question.exe < request.json
