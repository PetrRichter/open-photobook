#if CHECKS
import Darwin

/// GitHub's Macs write no report when the app crashes in a check, so the check build says itself where it was:
/// the functions the crashed thread was in, innermost first, before the crash goes its usual way.
enum CrashWords {
    /// A stack of its own for the words, since the crash may be a stack that ran full.
    private static let room = UnsafeMutableRawPointer.allocate(byteCount: 1 << 17, alignment: 16)
    fileprivate static let frames = UnsafeMutablePointer<UnsafeMutableRawPointer?>.allocate(capacity: 160)

    static func listen() {
        _ = frames
        var stack = stack_t(ss_sp: room, ss_size: 1 << 17, ss_flags: 0)
        sigaltstack(&stack, nil)
        var action = sigaction()
        action.__sigaction_u.__sa_handler = sayWhereItCrashed
        action.sa_flags = SA_ONSTACK
        for number in [SIGSEGV, SIGBUS, SIGILL, SIGTRAP, SIGABRT, SIGFPE] { sigaction(number, &action, nil) }
    }
}

private func sayWhereItCrashed(_ number: Int32) {
    let count = backtrace(CrashWords.frames, 160)
    backtrace_symbols_fd(CrashWords.frames, count, 2)
    signal(number, SIG_DFL)
    raise(number)
}
#endif
