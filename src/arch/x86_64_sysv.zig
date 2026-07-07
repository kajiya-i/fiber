pub const Context = extern struct { rsp: usize = 0 };

fn fiberSwapNaked() callconv(.naked) void {
    asm volatile (
        \\  pushq %%rbp
        \\  pushq %%rbx
        \\  pushq %%r12
        \\  pushq %%r13
        \\  pushq %%r14
        \\  pushq %%r15
        \\  movq %%rsp, (%%rdi)
        \\  movq (%%rsi), %%rsp
        \\  popq %%r15
        \\  popq %%r14
        \\  popq %%r13
        \\  popq %%r12
        \\  popq %%rbx
        \\  popq %%rbp
        \\  ret
    );
}

pub fn fiberSwap(from: *Context, to: *Context) callconv(.c) void {
    const f: *const fn (*Context, *Context) callconv(.c) void = @ptrCast(&fiberSwapNaked);
    f(from, to);
}
