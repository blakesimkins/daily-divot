import Foundation

/// The comic-book words and cheeky one-liners, by what just happened. One is picked at random each time.
enum Quips {
    static let bigDrive = ["KA-POW!", "MONSTER!", "BOOM!", "Dad strength"]
    static let solid = ["WHACK!", "THWACK!", "SMACK!"]
    static let soft = ["THWOCK!", "TOK!", "WHAP!"]
    static let water = ["SPLOOSH!", "Fish say hi", "Glub glub"]
    static let lava = ["SIZZLE!", "Extra crispy", "Toasty!"]
    static let out = ["BYE BYE!", "See ya!", "That's in another zip code"]
    static let bunker = ["Beach day!", "Sandy…", "Bring a shovel"]
    static let weak = ["Was that a practice swing?", "Is it windy?", "Gentle…"]
    static let shortMiss = ["Nope.", "Oof.", "My grandma makes that"]
    static let lipOut = ["SO CLOSE!", "Lipped out!", "Rude."]
    static let threePutt = ["Putt putt putt…"]
    static let pickUp = ["Mercy rule!", "Let's never speak of this"]
    static let nearPin = ["Darts!", "Stick it!", "Dialed in!"]
    static let chipIn = ["GET IN THERE!", "Did you mean that?", "PLOP!"]
    static let pin = ["CLANK!", "Ding ding!"]
    static let ace = ["ACE!!!", "Call your mom!"]

    /// Under the score on the hole card.
    static func card(_ toPar: Int, hole: Int) -> String? {
        let list: [String]
        switch toPar {
        case 1: list = ["Nice try", "Close enough", "Bogey happens"]
        case 2...: list = ["That was bad", "We'll call that a par", "Shake it off"]
        default: return nil
        }
        return list[hole % list.count]
    }

    static let colors = ["#ff4f6e", "#ff9f1c", "#3a86ff", "#c39bff", "#4fc3f7", "#78db6a"]

    static func pick(_ list: [String]) -> String { list.randomElement() ?? "" }
}
