const std = @import("std");
const context = @import("arch/context.zig");
const Context = context.Context;

pub const State = enum { ready, running, suspended, done };

threadlocal var current: ?*Fiber = null;
threadlocal var root_context: Context = .{};

pub const Fiber = struct {
    context: Context = .{},
    stack: []u8,
    entry: *const fn (*Fiber) void,
    state: State = .ready,
    caller: *Context = undefined,
    allocator: std.mem.Allocator,

    const default_stack_size = 64 * 1024; // 64 KiB

    pub fn create(allocator: std.mem.Allocator, entry: *const fn (*Fiber) void) !*Fiber {
        const self = try allocator.create(Fiber);
        errdefer allocator.destroy(self);

        const stack = try allocator.alloc(u8, default_stack_size);
        errdefer allocator.free(stack);

        self.* = .{
            .stack = stack,
            .entry = entry,
            .allocator = allocator,
        };
        self.setupStack();
        return self;
    }

    pub fn destroy(self: *Fiber) void {
        const allocator = self.allocator;
        allocator.free(self.stack);
        allocator.destroy(self);
    }

    pub fn setupStack(self: *Fiber) void {
        const top = @intFromPtr(self.stack.ptr) + self.stack.len;
        var sp = top & ~@as(usize, 0xF); // Align stack pointer to 16 bytes

        sp -= @sizeOf(usize);
        @as(*usize, @ptrFromInt(sp)).* = @intFromPtr(&trampolineTrap);

        sp -= @sizeOf(usize);
        @as(*usize, @ptrFromInt(sp)).* = @intFromPtr(&trampoline);

        var i: usize = 0;
        while (i < 6) : (i += 1) {
            sp -= @sizeOf(usize);
            @as(*usize, @ptrFromInt(sp)).* = 0;
        }

        self.context.rsp = sp;
    }

    pub fn resumeFiber(self: *Fiber) void {
        std.debug.assert(self.state == .ready or self.state == .suspended);

        const caller = if (current) |c| &c.context else &root_context;
        const prev = current;

        self.caller = caller;
        current = self;
        self.state = .running;

        context.swap(caller, &self.context);

        current = prev;
    }

    pub fn yield() void {
        const self =current orelse @panic("yield() called outside of a fiber");
        self.state = .suspended;
        context.swap(&self.context, self.caller);
    }
};

fn trampoline() callconv(.c) void {
    const self = current.?;
    self.entry(self);
    self.state = .done;
    context.swap(&self.context, self.caller);
    unreachable;
}

fn trampolineTrap() callconv(.c) void {
    @panic("fiber trampoline returned unexpectedly");
}

test "fiber runs, yields, and completes" {
    const allocator = std.testing.allocator;

    const S = struct {
        var ticks: usize = 0;
        fn work(_: *Fiber) void {
            var i: usize = 0;
            while (i < 3) : (i += 1) {
                ticks += 1;
                Fiber.yield();
            }
        }
    };
    S.ticks = 0;

    const f = try Fiber.create(allocator, &S.work);
    defer f.destroy();

    var resumes: usize = 0;
    while (f.state != .done) {
        f.resumeFiber();
        resumes += 1;
    }

    try std.testing.expectEqual(@as(usize, 3), S.ticks);
    try std.testing.expectEqual(State.done, f.state);
}
