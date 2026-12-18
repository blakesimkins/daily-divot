import Foundation

/// The comic-book words and cheeky one-liners, by what just happened. One is picked at random each time.
/// Blake keeps the master list in the "Dimple shot messages" sheet (https://claude.ai/artifact/PD2UiQ5tg3BmtJNpDDmi68).
enum Quips {
    static let bigDrive = ["KA-POW! 💥", "MONSTER! 🦖", "BOOM! 🧨", "Dad strength 💪", "Somebody ate breakfast 🥞", "Call NASA 🚀",
                           "Vamos 💪", "That's deep 🚀", "Get outta here 💥"]
    static let solid = ["WHACK! 💥", "THWACK! 👊", "SMACK! ✋", "CRACK! ⚡", "THUMP! 🥁", "SWISH! 💨", "KER-THWAP! 💥", "Flushed it! ✨",
                        "TUF! 💥", "TUFF! 💥"]
    static let soft = ["THWOCK! 🏌️", "TOK! 🪵", "WHAP! 👋", "TAP! 👆", "PLINK! 🎵", "BOOP! 👉", "Nice and easy 😌", "Finesse! 🎩"]
    /// The ball bonks off something solid (furniture, barrels, rocks, walls). Trees don't stop the ball, so the tree-only lines wait.
    static let bonk = ["THUNK! 🌳", "Knock knock! 🚪", "Ouch 🤕"]
    static let water = ["SPLOOSH! 💦", "Fish say hi 🐟", "Glub glub 🫧", "Ball's gone swimming 🏊", "Hope it floats 🛟", "That's a donation 💸", "Oof 💦"]
    static let lava = ["SIZZLE! 🔥", "Extra crispy 🍗", "Toasty! 🍞", "Well done. Literally. 🥩", "Medium rare 🍖"]
    static let out = ["BYE BYE! 👋", "See ya! ✌️", "That's in another zip code 📮", "FORE! 📢", "Wrong course 🧭", "Ask the neighbors 🏡", "Oh s!@# 😬"]
    static let dust = ["Dusty! 🌫️", "Stuck in the dust 🌑", "Moonwalk out 🕺"]
    static let snow = ["Snow angel! 😇", "Brrr 🥶", "Dig it out ❄️"]
    static let bunker = ["Beach day! 🏖️", "Sandy… 🏜️", "Bring a shovel ⛏️", "Pack sunscreen 🧴", "Build a castle 🏰"]
    static let weak = ["Was that a practice swing? 🤔", "Is it windy? 🌬️", "Gentle… 🪶", "Did it move? 🔍", "Saving energy? 🔋", "Yikes 😬"]
    static let shortMiss = ["Nope. 🚫", "Oof. 😖", "My grandma makes that 👵", "We all saw that 👀", "Blame the putter 🫵", "Bold choice 🤨",
                            "Woof 🐶", "Mother 😩"]
    static let lipOut = ["SO CLOSE! 🤏", "Lipped out! 👄", "Rude. 😤", "Robbed! 🦹", "The hole said no 🙅", "Bull honky 🙄"]
    /// A putt or chip that still leaves a long putt.
    static let longLeft = ["A lot of meat on that bone!! 🍖", "Still some meat on the bone 🦴", "Plenty left on the plate 🍽️", "Leftovers! 🥡",
                           "Bring a doggy bag 🐶", "That's a full meal 🍔", "Second helping, coming up 🍝"]
    /// A putt still rolling close to the cup.
    static let rolling = ["Get it 🙏", "Get in there 🙌"]
    /// A tee shot that finishes on the fairway.
    static let fairway = ["Fairway! ✅", "Down the middle 📏", "Right down Main Street 🛣️", "Split it! ✂️", "Short grass, happy golfer 😊",
                          "Mom would be proud 🥹", "Piped it 🎯"]
    static let threePutt = ["Putt putt putt… 🚂", "Scenic route 🗺️", "Third time's the charm 🍀"]
    static let pickUp = ["Mercy rule! 🏳️", "Let's never speak of this 🤐"]
    static let nearPin = ["Darts! 🎯", "Stick it! 📌", "Dialed in! 📞", "Show-off 😎", "Okay, hotshot 🔥", "Nice shot 👏"]
    static let chipIn = ["GET IN THERE! 🙌", "Did you mean that? 🧐", "PLOP! 🕳️", "Totally meant that 😏", "Act natural 🙈"]
    static let pin = ["CLANK! 🚩", "Ding ding! 🔔"]
    static let ace = ["ACE!!! 🤯", "Call your mom! 📱", "Retire now 🏝️", "Nobody will believe you 😱"]

    /// Under the score on the hole card. `streak` is how many holes in a row (this one included) were under par.
    static func card(_ toPar: Int, hole: Int, streak: Int = 0) -> String? {
        let list: [String]
        switch toPar {
        case ...(-1) where streak >= 3: list = ["Hat trick! 🔥🔥🔥", "Somebody stop them 🚨"]
        case ...(-1) where streak == 2: list = ["Heating up 🔥", "Back-to-back birdies! 🐦🐦", "Someone call the tour 🏆", "On a roll 🎳"]
        case -1: list = ["Look at you 🤩", "Tweet tweet 🐦", "Somebody's been practicing 📈", "Nice bird! 🕊️", "Frame this one 🖼️"]
        case 0: list = ["Boring is good 😴", "Textbook 📘", "Right on schedule ⏰", "No notes 👌", "Steady hands 🧘"]
        case 1: list = ["Nice try 👍", "Close enough 🤷", "Bogey happens 🙃", "Character building 🧱", "Almost golf ⛳"]
        case 2: list = ["That was bad 😬", "We'll call that a par 😉", "Shake it off 🐕", "The snacks were good 🌭", "Mother father 😤"]
        case 3...: list = ["Delete the evidence 🗑️", "Have you tried tennis? 🎾", "That was bad 😵"]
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

    /// The words of a line without its emoji, for sizing the pop-up.
    static func words(_ line: String) -> String {
        String(line.filter { !$0.isEmojiArt }).trimmingCharacters(in: .whitespaces)
    }
}

extension Character {
    /// A picture emoji (not a digit or # that only can be one).
    var isEmojiArt: Bool {
        guard let s = unicodeScalars.first else { return false }
        return s.properties.isEmojiPresentation || (s.properties.isEmoji && unicodeScalars.count > 1 && s.value > 0x238C)
    }
}
