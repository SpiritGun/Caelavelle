import Foundation

/// Launch arguments for checking exact moments. They do nothing in a release build.
///
///     -entranceTime 5    hold the entrance light at 5 seconds
///     -journeyTime 48    start inside the descent, 48 seconds after the countdown began
///     -freshStart        ignore thoughts saved earlier, and save none
enum LaunchOptions {
    #if DEBUG || QA
    static let entranceTime = number(after: "-entranceTime")
    static let journeyTime = number(after: "-journeyTime")
    static let isFreshStart = ProcessInfo.processInfo.arguments.contains("-freshStart")

    private static func number(after flag: String) -> Double? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: flag), arguments.indices.contains(index + 1) else { return nil }
        return Double(arguments[index + 1])
    }
    #else
    static let entranceTime: Double? = nil
    #endif
}
