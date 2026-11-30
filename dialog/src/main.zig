//! nodecode-question: ask-the-operator dialog, nanoui-native (this cell's own
//! binary; distinct from the subagent picker's nodecode-picker).
//! Protocol: one JSON request on stdin
//!   {"question":..., "title":..., "choices":[...], "timeout":N}
//! one JSON answer on stdout:
//!   exit 0 {"status":"answered","answer":...}   (choice, or free text)
//!   exit 3 {"status":"cancelled"}               (Esc / window close)
//!   exit 4 {"status":"timeout"}                 (timeout seconds elapsed)
//!   exit 2 {"status":"invalid","error":...}     (bad request)
const std = @import("std");
const nanoui = @import("nanoui");
const ui = nanoui.ui;

const Request = struct {
    question: ?[]const u8 = null,
    title: ?[]const u8 = null,
    choices: ?[][]const u8 = null,
    timeout: ?u64 = null,
    allow_other: bool = false,
};

fn reqQuestion(r: Request) []const u8 {
    return r.question orelse "";
}
fn reqTitle(r: Request) []const u8 {
    return r.title orelse "Question";
}
fn reqTimeout(r: Request) u64 {
    return r.timeout orelse 120;
}

const Outcome = enum { answered, cancelled, timeout };

const State = struct {
    req: Request,
    choices: [][]const u8 = &.{},
    answer: ui.TextBuffer = .{},
    selected: usize = 0,
    other_mode: bool = false,
    outcome: ?Outcome = null,
    win: ?*nanoui.Window = null,

    fn finish(s: *State, o: Outcome) void {
        if (s.outcome == null) {
            s.outcome = o;
            if (s.win) |w| w.close();
        }
    }

    fn showText(s: *const State) bool {
        return s.choices.len == 0 or s.other_mode;
    }

    fn answerText(s: *const State) []const u8 {
        if (!s.showText() and s.selected < s.choices.len)
            return s.choices[s.selected];
        return s.answer.text();
    }

    fn view(s: *State, c: *ui.Context) void {
        const th = c.theme;
        const col = ui.div(c).column().sizeFull().p(14).gap(10);
        defer col.end();
        ui.text(c, reqQuestion(s.req), .{ .size = 15, .wrap = true, .color = th.text });
        if (!s.showText()) {
            const row_h: f32 = 32;
            const gap: f32 = 6;
            const extra: usize = if (s.req.allow_other) 1 else 0;
            const count = s.choices.len + extra;
            var rows = ui.list(c, .{
                .count = count,
                .row_height = row_h,
                .gap = gap,
                .scroll_to = @as(f32, @floatFromInt(s.selected)) * (row_h + gap),
            });
            while (rows.next()) |i| {
                const is_other = i == s.choices.len and extra == 1;
                const label = if (is_other) "Other\xe2\x80\xa6 (type your own)" else s.choices[i];
                const row = ui.div(c).row().h(row_h).wFull().px(10).rounded(8)
                    .itemsCenter()
                    .bg(if (i == s.selected) th.accent else th.surface);
                defer row.end();
                if (row.clicked()) {
                    if (is_other) {
                        s.other_mode = true;
                    } else {
                        s.selected = i;
                        s.finish(.answered);
                    }
                }
                ui.text(c, label, .{
                    .size = 14,
                    .color = if (i == s.selected) th.accent_text else th.text,
                    .truncate = .ellipsis,
                });
            }
            rows.end();
            if (c.input.key) |k| switch (k) {
                .escape => s.finish(.cancelled),
                .enter => {
                    if (s.selected == s.choices.len and extra == 1)
                        s.other_mode = true
                    else
                        s.finish(.answered);
                },
                .up => s.selected -|= 1,
                .down => {
                    if (s.selected + 1 < count) s.selected += 1;
                },
                else => {},
            };
        } else {
            const tf = ui.textField(c, &s.answer, .{
                .placeholder = if (s.other_mode) "Type your own answer" else "Your answer",
                .width = .fill,
            });
            if (tf.submitted) {
                if (s.answer.text().len > 0) s.finish(.answered) else s.finish(.cancelled);
            }
            const row = ui.div(c).row().wFull().justifyEnd().gap(8);
            defer row.end();
            if (ui.button(c, "OK", .{ .variant = .primary }).clicked) {
                if (s.answer.text().len > 0) s.finish(.answered) else s.finish(.cancelled);
            }
            if (c.input.key) |k| switch (k) {
                .escape => s.finish(.cancelled),
                else => {},
            };
        }
    }
};

fn onTimeout(ctx: ?*anyopaque) callconv(.c) void {
    const s: *State = @ptrCast(@alignCast(ctx));
    s.finish(.timeout);
}

fn jsonEscape(w: *std.Io.Writer, s: []const u8) void {
    for (s) |ch| switch (ch) {
        '"' => w.writeAll("\\\"") catch {},
        '\\' => w.writeAll("\\\\") catch {},
        '\n' => w.writeAll("\\n") catch {},
        '\r' => w.writeAll("\\r") catch {},
        '\t' => w.writeAll("\\t") catch {},
        else => w.writeByte(ch) catch {},
    };
}

fn emit(w: *std.Io.Writer, status: []const u8, key: ?[]const u8, value: ?[]const u8) void {
    w.writeAll("{\"status\":\"") catch {};
    w.writeAll(status) catch {};
    w.writeAll("\"") catch {};
    if (key) |k| {
        if (value) |v| {
            w.writeAll(",\"") catch {};
            w.writeAll(k) catch {};
            w.writeAll("\":\"") catch {};
            jsonEscape(w, v);
            w.writeAll("\"") catch {};
        }
    }
    w.writeAll("}") catch {};
    w.flush() catch {};
}

pub fn main(init: std.process.Init) !void {
    const gpa = init.gpa;
    var out_buf: [64 * 1024]u8 = undefined;
    var stdout = std.Io.File.stdout().writer(init.io, &out_buf);
    const w = &stdout.interface;

    var stdin_buf: [1 << 20]u8 = undefined;
    var stdin_r = std.Io.File.stdin().reader(init.io, &stdin_buf);
    const text = stdin_r.interface.readAllocShort(gpa, 1 << 20) catch {
        emit(w, "invalid", "error", "could not read the request on stdin");
        std.process.exit(2);
    };
    var parsed = std.json.parseFromSlice(Request, gpa, text, .{}) catch {
        emit(w, "invalid", "error", "request is not the expected JSON object");
        std.process.exit(2);
    };
    defer parsed.deinit();
    const req = parsed.value;
    const choices: [][]const u8 = req.choices orelse @as([][]const u8, &.{});

    // headless smoke test of the stdin/stdout JSON path: no window
    if (init.environ_map.get("NODECODE_QUESTION_SELFTEST")) |v| {
        if (v.len == 0) {} else {
        const a = if (choices.len > 0) choices[0] else "selftest-answer";
        emit(w, "answered", "answer", a);
        std.process.exit(0);
        }
    }

    var state = State{ .req = req, .choices = choices };
    defer state.answer.deinit();

    const app = try nanoui.App.create(init, .{ .name = "nodecode-question" });
    defer app.destroy();
    const height: f64 = if (choices.len == 0) 180 else if (req.allow_other) 400 else 340;
    const win = try app.newWindow(.{
        .title = reqTitle(req),
        .width = 480,
        .height = height,
        .resizable = false,
        .always_on_top = true,
        .skip_taskbar = true,
        .content = .{ .view = .init(&state, State.view) },
    });
    state.win = win;
    const tmo = reqTimeout(req);
    if (tmo > 0 and tmo <= 9223372036)
        nanoui.App.after(tmo * 1000, &state, onTimeout);
    try app.run();
    if (state.outcome == null) state.outcome = .cancelled;

    switch (state.outcome.?) {
        .answered => {
            emit(w, "answered", "answer", state.answerText());
            std.process.exit(0);
        },
        .cancelled => {
            emit(w, "cancelled", null, null);
            std.process.exit(3);
        },
        .timeout => {
            emit(w, "timeout", null, null);
            std.process.exit(4);
        },
    }
}
