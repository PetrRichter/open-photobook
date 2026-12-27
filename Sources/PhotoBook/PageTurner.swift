import BookCore
import QuartzCore

/// Turns pages in Book, and in Live while a page turns. The stage's own pages show whenever nothing turns, so a turner starts from
/// them and ends on them. `BookTurner` is the real one.
@MainActor protocol PageTurner: AnyObject {
    /// Lies over the stage while a page turns; nil when the stage can show it by itself.
    var layer: CALayer? { get }
    /// Turns by this many spreads, forward or back.
    func turn(to step: Int, on stage: Stage)
    /// A page follows the finger: 0 lies as before, 1 is turned. Ends with `drop`.
    /// False when it cannot: then `turn` still goes there.
    func follow(_ progress: Double, step: Int, on stage: Stage) -> Bool
    /// `turned` nil: how far the page is and how fast decide.
    func drop(turned: Bool?, on stage: Stage)
    /// The view is left: whatever turns is there at once.
    func stop()

    /// Moves on by `dt`, called by the stage before everything else moves; false when all is still.
    func step(_ dt: Double, on stage: Stage) -> Bool
}
extension PageTurner {
    func step(_ dt: Double, on stage: Stage) -> Bool { false }
}
