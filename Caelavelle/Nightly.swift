import Foundation

/// The three thoughts that are already floating when the viewer arrives.
/// They change every night and none comes back until the whole list has been seen.
struct Nightly: Codable, Equatable {
    static let count = 3

    /// What is left of the shuffled list.
    private(set) var pool: [String] = []
    private(set) var hand: [String] = []
    private(set) var night = ""

    private enum Kind: CaseIterable { case question, word, phrase }

    private static func kind(of thought: String) -> Kind {
        thought.hasSuffix("?") ? .question : thought.contains(" ") ? .phrase : .word
    }

    /// Tonight's thoughts: a question, a single word and a short phrase whenever the list allows it.
    mutating func deal(for night: String, using random: inout some RandomNumberGenerator) -> [String] {
        guard night != self.night || hand.count != Self.count else { return hand }
        let last = hand
        var dealt: [String] = []
        for kind in Kind.allCases.shuffled(using: &random) {
            if pool.isEmpty { pool = Self.thoughts.shuffled(using: &random) }
            let isNew = { (thought: String) in !dealt.contains(thought) && !last.contains(thought) }
            let index = pool.firstIndex { isNew($0) && Self.kind(of: $0) == kind }
                ?? pool.firstIndex(where: isNew)
                ?? pool.firstIndex { !dealt.contains($0) } ?? 0
            dealt.append(pool.remove(at: index))
        }
        hand = dealt
        self.night = night
        return dealt
    }

    /// A night lasts until five in the morning, so waking at three finds the same thoughts.
    static func night(of date: Date, calendar: Calendar = .current) -> String {
        Morning.day(of: calendar.date(byAdding: .hour, value: -5, to: date) ?? date, calendar: calendar)
    }

    static func tonight(in defaults: UserDefaults = .standard) -> [String] {
        let key = "nightly"
        var nightly = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(Nightly.self, from: $0) } ?? Nightly()
        var random = SystemRandomNumberGenerator()
        let hand = nightly.deal(for: night(of: Date()), using: &random)
        defaults.set(try? JSONEncoder().encode(nightly), forKey: key)
        return hand
    }

    static let thoughts = [
        "Tomorrow", "Can I?", "What if?", "What now?", "How to?", "Enough?", "Maybe", "Later", "What’s next?",
        "Someday", "Should I?", "Still thinking", "Where to?", "Unfinished", "When?", "How soon?", "Why not?",
        "What else?", "Could I?", "Now or later?", "What first?", "Which one?", "Is it time?", "What then?",
        "Do I want to?", "Ready?", "Worth it?", "One more?", "Almost there?", "Which way?", "Can it wait?",
        "Start here?", "What matters?", "How long?", "Is that all?", "Something else?", "Do I need to?",
        "Where was I?", "What changed?", "What stayed?", "What works?", "What helps?", "What feels right?",
        "What did I miss?", "How did it go?", "What did I learn?", "What was it?", "Could we?", "Shall we?",
        "Can we try?", "Another way?", "A little longer?", "Try again?", "Where to begin?", "Keep going?",
        "Wait and see?", "Leave it there?", "Today", "Yesterday", "Tonight", "Soon", "Eventually", "Perhaps",
        "Possibly", "Almost", "Sometimes", "Meanwhile", "The future", "The past", "The present", "Next time",
        "One day", "A little time", "More time", "Less time", "Time to think", "The right time", "A few moments",
        "Before tomorrow", "Earlier today", "A new day", "Choices", "Options", "Decisions", "Possibilities",
        "Priorities", "Direction", "Plans", "Timing", "Details", "Changes", "Ideas", "The next step",
        "The first step", "A small step", "Another option", "A fresh start", "One thing", "The big picture",
        "A different way", "My own pace", "My next move", "My thoughts", "My question", "My answer", "My choice",
        "My reasons", "My hopes", "My dreams", "My time", "My perspective", "My part", "The main thing",
        "A little space", "Room to grow", "Something new", "Something different", "Something familiar",
        "Something simple", "A second look", "A different pace", "A small change", "Bit by bit", "One at a time",
        "For now", "In time", "At some point", "Either way", "On second thought", "Just in case", "If there’s time",
        "When I’m ready", "I wonder…", "I remember…", "I might…", "I could…", "I’d like to…", "Maybe tomorrow",
        "Maybe next time", "Maybe later", "How about now?", "What do I need?", "What do I want?",
        "What do I think?", "What do I know?", "What can change?", "What can stay?", "What could be?",
        "What would help?", "Is there another way?", "Can I decide later?", "What’s possible?",
        "How about tomorrow?", "Which comes first?", "Am I ready?", "Where do I start?", "Can I try?",
        "Could it work?", "Is it worth a try?", "How will it go?", "Does it matter?", "Will I know?",
        "How about that?", "What about this?", "A moment to think", "A thought for later", "One more thought",
        "One more question", "A passing thought", "A little reminder", "Something to consider", "Looking back",
        "Looking ahead", "Thinking aloud", "Reflecting", "Remembering", "Wondering", "Imagining", "Considering",
        "Noticing", "Exploring", "Curiosity", "Perspective", "Balance", "Patience", "Potential", "Progress",
        "Clarity", "Possibility", "Uncertainty", "Understanding", "Wonder", "Thoughts", "Questions", "Answers",
        "Memories", "Hopes", "Dreams", "Feelings", "A feeling", "That moment", "That thought",
        "What was I thinking?", "What stays with me?", "What can wait?", "What can I leave?", "Do I have time?",
        "A little more", "A little less", "The way forward", "There’s time", "Perhaps someday", "Just a moment",
        "A pause", "A moment here", "Here and now", "Right now", "As it comes", "Until tomorrow", "For another day"
    ]
}
