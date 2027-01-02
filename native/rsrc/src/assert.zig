const options = @import("lw_options");

/// DRAFT: Stops the program when `ok` is false. The check runs in every optimize mode and is never a fact
/// the optimizer may assume; building with `-Dassertions=false` removes every check.
pub fn assert(ok: bool) void {
    if (options.assertions and !ok) failed();
}

fn failed() noreturn {
    @branchHint(.cold);
    // zlinter-disable-next-line no_panic - a failed assertion stops the program
    @panic("lw.assert failed");
}

test assert {
    assert(1 + 1 == 2);
}
