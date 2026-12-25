import Foundation

/// Launch arguments for checking exact moments. They do nothing in a release build.
///
///     -entranceTime 5    hold the moon at 5 seconds
///     -journeyTime 48    start inside the descent, 48 seconds after the countdown began
///                        (negative for the title before it, -21 shows its letters)
///     -world 8           the world to end in, by its number in `World`
///     -freshStart        ignore thoughts saved earlier, save none, and always deal the same three
enum LaunchOptions {
    #if DEBUG
    static let entranceTime = number(after: "-entranceTime")
    static let journeyTime = number(after: "-journeyTime")
    static let world = number(after: "-world").flatMap { World(rawValue: Int($0)) }
    static let isFreshStart = ProcessInfo.processInfo.arguments.contains("-freshStart")

    private static func number(after flag: String) -> Double? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return Double(arguments[index + 1])
    }
    #else
    static let entranceTime: Double? = nil
    static let isFreshStart = false
    #endif
}
