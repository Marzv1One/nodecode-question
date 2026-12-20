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

const dialog_padding: f32 = 14;
const choice_gap: f32 = 6;
const choice_min_height: f32 = 32;
const choice_pad_x: f32 = 10;
const choice_pad_y: f32 = 6;
const choice_scrollbar_reserve: f32 = 12;

fn wrappedChoiceHeight(c: *ui.Context, label: []const u8, width: f32) f32 {
    const style: ui.TextStyle = .{ .size = 14, .wrap = true };
    const lines = c.text.wrap(label, style, @max(1, width));
    const text_height = c.text.lineHeight(style) * @as(f32, @floatFromInt(lines.len));
    // Two points of slack cover device-pixel rounding in the real layout.
    return @max(choice_min_height, @ceil(text_height) + 2 * choice_pad_y + 2);
}

const State = struct {
    req: Request,
    choices: [][]const u8 = &.{},
    answer: ui.TextBuffer = .{},
    selected: usize = 0,
    scroll_selected: bool = false,
    other_mode: bool = false,
    outcome: ?Outcome = null,
    win: ?*nanoui.Window = null,

    fn choiceCount(s: *const State) usize {
        return s.choices.len + @as(usize, if (s.req.allow_other) 1 else 0);
    }

    fn choiceLabel(s: *const State, i: usize) []const u8 {
        if (s.req.allow_other and i == s.choices.len)
            return "Other\xe2\x80\xa6 (type your own)";
        return s.choices[i];
    }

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
        const col = ui.div(c).column().sizeFull().p(dialog_padding).gap(10);
        defer col.end();
        ui.text(c, reqQuestion(s.req), .{ .size = 15, .wrap = true, .color = th.text });
        if (!s.showText()) {
            const count = s.choiceCount();
            // Keep the scrollbar over its own strip, never over the label.
            const text_width = @max(1, c.size.w - 2 * dialog_padding -
                2 * choice_pad_x - choice_scrollbar_reserve);
            const list = ui.div(c).column().wFull().hFull().gap(choice_gap)
                .pr(choice_scrollbar_reserve).scrollY();
            if (s.scroll_selected) {
                var y: f32 = 0;
                for (0..s.selected) |i|
                    y += wrappedChoiceHeight(c, s.choiceLabel(i), text_width) + choice_gap;
                c.scroll.put(c.gpa, list.id(), y) catch {};
                s.scroll_selected = false;
            }
            for (0..count) |i| {
                ui.keyInt(c, @intCast(i));
                const is_other = s.req.allow_other and i == s.choices.len;
                const label = s.choiceLabel(i);
                const row_h = wrappedChoiceHeight(c, label, text_width);
                const row = ui.div(c).row().h(row_h).wFull()
                    .px(choice_pad_x).py(choice_pad_y).rounded(8)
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
                    .wrap = true,
                    .color = if (i == s.selected) th.accent_text else th.text,
                });
            }
            list.end();
            if (c.input.key) |k| switch (k) {
                .escape => s.finish(.cancelled),
                .enter => {
                    if (s.selected == s.choices.len and s.req.allow_other)
                        s.other_mode = true
                    else
                        s.finish(.answered);
                },
                .up => {
                    if (s.selected > 0) {
                        s.selected -= 1;
                        s.scroll_selected = true;
                    }
                },
                .down => {
                    if (s.selected + 1 < count) {
                        s.selected += 1;
                        s.scroll_selected = true;
                    }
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

fn textIndex(t: *ui.Tester, label: []const u8) ?u32 {
    for (t.ctx.nodes.items, 0..) |n, i| switch (n.content) {
        .text => |tx| {
            if (std.mem.eql(u8, tx.str, label)) return @intCast(i);
        },
        else => {},
    };
    return null;
}

test "long choices wrap in full and their rows contain every line" {
    const long = "A considerably longer choice whose complete explanation must remain readable instead of being cut off with an ellipsis";
    const short = "Short choice";
    var choice_storage = [_][]const u8{ long, short };
    const choices: [][]const u8 = &choice_storage;
    var state = State{
        .req = .{ .question = "Choose an answer", .choices = choices },
        .choices = choices,
    };
    defer state.answer.deinit();

    var t: ui.Tester = undefined;
    try t.init(std.testing.allocator, .init(&state, State.view), .{
        .width = 480,
        .height = 340,
    });
    defer t.deinit();
    t.frame();

    const long_index = textIndex(&t, long) orelse return error.LongChoiceMissing;
    const short_index = textIndex(&t, short) orelse return error.ShortChoiceMissing;
    const long_node = t.ctx.node(long_index);
    const short_node = t.ctx.node(short_index);
    const long_text = long_node.content.text;
    try std.testing.expectEqualStrings(long, long_text.str);
    try std.testing.expect(long_text.style.wrap);
    try std.testing.expect(long_text.style.truncate == .none);
    try std.testing.expect(long_text.lines.len > 1);

    const long_row = t.ctx.node(long_node.parent);
    const short_row = t.ctx.node(short_node.parent);
    const list = t.ctx.node(long_row.parent);
    try std.testing.expect(list.style.scroll);
    try std.testing.expect(long_row.rect.h > short_row.rect.h);
    try std.testing.expect(long_node.rect.y >= long_row.rect.y);
    try std.testing.expect(long_node.rect.y + long_node.rect.h <=
        long_row.rect.y + long_row.rect.h + 0.01);
    try std.testing.expect(long_node.rect.x >= long_row.rect.x);
    try std.testing.expect(long_node.rect.x + long_node.rect.w <=
        long_row.rect.x + long_row.rect.w + 0.01);
    try std.testing.expect(long_node.rect.y >= list.rect.y);
    try std.testing.expect(long_node.rect.y + long_node.rect.h <=
        list.rect.y + list.rect.h + 0.01);
    try std.testing.expect(long_node.rect.x >= list.rect.x);
    try std.testing.expect(long_node.rect.x + long_node.rect.w <=
        list.rect.x + list.rect.w + 0.01);
}

test "keyboard selection scrolls a variable-height choice fully into view" {
    var choice_storage = [_][]const u8{
        "First long choice with enough explanatory text to wrap onto more than one line",
        "Second long choice with enough explanatory text to wrap onto more than one line",
        "Third long choice with enough explanatory text to wrap onto more than one line",
        "Fourth long choice with enough explanatory text to wrap onto more than one line",
        "Fifth long choice with enough explanatory text to wrap onto more than one line",
    };
    const choices: [][]const u8 = &choice_storage;
    var state = State{
        .req = .{ .question = "Choose an answer", .choices = choices },
        .choices = choices,
    };
    defer state.answer.deinit();

    var t: ui.Tester = undefined;
    try t.init(std.testing.allocator, .init(&state, State.view), .{
        .width = 480,
        .height = 220,
    });
    defer t.deinit();

    for (1..choices.len) |_| {
        t.key(.down);
        t.ctx.input.key = null;
        t.frame();
    }
    try std.testing.expectEqual(choices.len - 1, state.selected);

    const last = choices[choices.len - 1];
    const last_index = textIndex(&t, last) orelse return error.LastChoiceMissing;
    const last_node = t.ctx.node(last_index);
    const last_row = t.ctx.node(last_node.parent);
    const list = t.ctx.node(last_row.parent);
    try std.testing.expect(last_node.rect.y >= list.rect.y);
    try std.testing.expect(last_node.rect.y + last_node.rect.h <=
        list.rect.y + list.rect.h + 0.01);
}
