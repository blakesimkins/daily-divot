import Foundation

/// The comic-book words and cheeky one-liners, by what just happened. One is picked at random each time.
enum Quips {
    static let bigDrive = ["KA-POW!", "MONSTER!", "BOOM!", "Dad strength", "Somebody ate breakfast", "Call NASA"]
    static let solid = ["WHACK!", "THWACK!", "SMACK!"]
    static let soft = ["THWOCK!", "TOK!", "WHAP!"]
    static let water = ["SPLOOSH!", "Fish say hi", "Glub glub", "Ball's gone swimming", "Hope it floats", "That's a donation"]
    static let lava = ["SIZZLE!", "Extra crispy", "Toasty!", "Well done. Literally.", "Medium rare"]
    static let out = ["BYE BYE!", "See ya!", "That's in another zip code", "FORE!", "Wrong course", "Ask the neighbors"]
    static let dust = ["Dusty!", "Stuck in the dust", "Moonwalk out"]
    static let snow = ["Snow angel!", "Brrr", "Dig it out"]
    static let bunker = ["Beach day!", "Sandy…", "Bring a shovel", "Pack sunscreen", "Build a castle"]
    static let weak = ["Was that a practice swing?", "Is it windy?", "Gentle…", "Did it move?", "Saving energy?"]
    static let shortMiss = ["Nope.", "Oof.", "My grandma makes that", "We all saw that", "Blame the putter", "Bold choice"]
    static let lipOut = ["SO CLOSE!", "Lipped out!", "Rude.", "Robbed!", "The hole said no"]
    static let threePutt = ["Putt putt putt…", "Scenic route", "Third time's the charm"]
    static let pickUp = ["Mercy rule!", "Let's never speak of this"]
    static let nearPin = ["Darts!", "Stick it!", "Dialed in!", "Show-off", "Okay, hotshot"]
    static let chipIn = ["GET IN THERE!", "Did you mean that?", "PLOP!", "Totally meant that", "Act natural"]
    static let pin = ["CLANK!", "Ding ding!"]
    static let ace = ["ACE!!!", "Call your mom!", "Retire now", "Nobody will believe you"]

    /// Under the score on the hole card.
    static func card(_ toPar: Int, hole: Int) -> String? {
        let list: [String]
        switch toPar {
        case 1: list = ["Nice try", "Close enough", "Bogey happens", "Character building", "Almost golf"]
        case 2: list = ["That was bad", "We'll call that a par", "Shake it off", "The snacks were good"]
        case 3...: list = ["Delete the evidence", "Have you tried tennis?", "That was bad"]
        default: return nil
        }
        return list[hole % list.count]
    }

    static let colors = ["#ff4f6e", "#ff9f1c", "#3a86ff", "#c39bff", "#4fc3f7", "#78db6a"]

    private static var last = ""
    /// A random line, never the same one twice in a row.
    static func pick(_ list: [String]) -> String {
        let choices = list.count > 1 ? list.filter { $0 != last } : list
        last = choices.randomElement() ?? ""
        return last
    }
}
