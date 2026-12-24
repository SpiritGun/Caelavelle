import Foundation

/// The six places a night can end. The number is the seed of its artwork.
enum World: Int, CaseIterable {
    case cozyBed = -1, moonCradle = 0, cloudNine = 1, treeOfStillness = 7, dreamBubble = 8, skyLantern = 12

    var name: String {
        switch self {
        case .cozyBed: "Cozy Bed"
        case .dreamBubble: "Dream Bubble"
        case .skyLantern: "Sky Lantern"
        case .treeOfStillness: "Tree of Stillness"
        case .cloudNine: "Cloud Nine"
        case .moonCradle: "Moon Cradle"
        }
    }

    /// Where the lamp stands, in the world's own units.
    var lamp: (x: Double, y: Double) {
        switch self {
        case .cozyBed: (-264, 34)
        case .dreamBubble: (139, 56)
        case .skyLantern: (186, 67)
        case .treeOfStillness: (-165, 59)
        case .cloudNine: (178, 68)
        case .moonCradle: (159, 68)
        }
    }

    /// Any world except the last one visited.
    static func random(after last: World?) -> World {
        allCases.filter { $0 != last }.randomElement() ?? .cozyBed
    }

    /// Chooses the next world and remembers it for the following night.
    static func next(in defaults: UserDefaults = .standard) -> World {
        let key = "lastWorld"
        let world = random(after: (defaults.object(forKey: key) as? Int).flatMap(World.init(rawValue:)))
        defaults.set(world.rawValue, forKey: key)
        return world
    }
}
