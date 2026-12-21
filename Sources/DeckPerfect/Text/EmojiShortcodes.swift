import Foundation

/// Slack-style emoji names (`:smile:`, `:+1:`).
///
/// It is a subset: the most used names, not the full catalogue. A name that does
/// not appear here stays in the text exactly as it was written.
public enum EmojiShortcodes {
    /// The longest accepted name: it bounds the scan in the parser.
    public static let maximumNameLength = 24

    public static func emoji(for name: String) -> String? {
        table[name]
    }

    /// The characters allowed in a name. A `:` followed by anything else never
    /// opens an emoji.
    public static func isNameCharacter(_ character: Character) -> Bool {
        character.isLowercase && character.isLetter
            || character.isNumber
            || character == "_" || character == "-" || character == "+"
    }

    static let table: [String: String] = [
        // Gestures and people
        "+1": "👍", "thumbsup": "👍", "-1": "👎", "thumbsdown": "👎",
        "ok_hand": "👌", "clap": "👏", "wave": "👋", "pray": "🙏",
        "muscle": "💪", "point_up": "☝️", "point_down": "👇",
        "point_left": "👈", "point_right": "👉", "raised_hands": "🙌",
        "handshake": "🤝", "writing_hand": "✍️", "eyes": "👀", "brain": "🧠",
        "person_shrugging": "🤷", "shrug": "🤷", "facepalm": "🤦",
        "man": "👨", "woman": "👩", "baby": "👶", "ghost": "👻",
        "alien": "👽", "robot": "🤖", "skull": "💀",

        // Faces
        "smile": "😄", "smiley": "😃", "grin": "😁", "grinning": "😀",
        "laughing": "😆", "joy": "😂", "rofl": "🤣", "sweat_smile": "😅",
        "wink": "😉", "blush": "😊", "slightly_smiling_face": "🙂",
        "upside_down_face": "🙃", "relaxed": "☺️", "heart_eyes": "😍",
        "kissing_heart": "😘", "yum": "😋", "sunglasses": "😎",
        "nerd_face": "🤓", "thinking_face": "🤔", "thinking": "🤔",
        "neutral_face": "😐", "expressionless": "😑", "no_mouth": "😶",
        "smirk": "😏", "unamused": "😒", "roll_eyes": "🙄", "grimacing": "😬",
        "relieved": "😌", "pensive": "😔", "sleepy": "😪", "sleeping": "😴",
        "mask": "😷", "dizzy_face": "😵", "exploding_head": "🤯",
        "cold_sweat": "😰", "sweat": "😓", "cry": "😢", "sob": "😭",
        "scream": "😱", "fearful": "😨", "confused": "😕", "worried": "😟",
        "frowning": "😦", "anguished": "😧", "astonished": "😲",
        "open_mouth": "😮", "hushed": "😯", "flushed": "😳",
        "angry": "😠", "rage": "😡", "triumph": "😤", "zipper_mouth_face": "🤐",
        "partying_face": "🥳", "star_struck": "🤩", "heart_eyes_cat": "😻",

        // Hearts and affection
        "heart": "❤️", "orange_heart": "🧡", "yellow_heart": "💛",
        "green_heart": "💚", "blue_heart": "💙", "purple_heart": "💜",
        "black_heart": "🖤", "white_heart": "🤍", "broken_heart": "💔",
        "two_hearts": "💕", "sparkling_heart": "💖", "heartpulse": "💗",
        "kiss": "💋", "100": "💯",

        // Animals
        "cat": "🐱", "dog": "🐶", "mouse": "🐭", "hamster": "🐹",
        "rabbit": "🐰", "fox_face": "🦊", "bear": "🐻", "panda_face": "🐼",
        "koala": "🐨", "tiger": "🐯", "lion": "🦁", "cow": "🐮",
        "pig": "🐷", "frog": "🐸", "monkey_face": "🐵", "see_no_evil": "🙈",
        "hear_no_evil": "🙉", "speak_no_evil": "🙊", "chicken": "🐔",
        "penguin": "🐧", "bird": "🐦", "duck": "🦆", "owl": "🦉",
        "bee": "🐝", "bug": "🐛", "butterfly": "🦋", "snail": "🐌",
        "beetle": "🪲", "ant": "🐜", "spider": "🕷️", "turtle": "🐢",
        "snake": "🐍", "dragon": "🐉", "whale": "🐳", "dolphin": "🐬",
        "fish": "🐟", "octopus": "🐙", "shell": "🐚", "crab": "🦀",
        "horse": "🐴", "unicorn": "🦄", "sheep": "🐑", "elephant": "🐘",

        // Nature and weather
        "sunny": "☀️", "sun_with_face": "🌞", "partly_sunny": "⛅️",
        "cloud": "☁️", "rain_cloud": "🌧️", "umbrella": "☔️",
        "snowflake": "❄️", "snowman": "⛄️", "zap": "⚡️", "fire": "🔥",
        "rainbow": "🌈", "ocean": "🌊", "droplet": "💧", "sweat_drops": "💦",
        "star": "⭐️", "star2": "🌟", "sparkles": "✨", "dizzy": "💫",
        "boom": "💥", "moon": "🌙", "crescent_moon": "🌙",
        "full_moon": "🌕", "new_moon": "🌑", "earth_africa": "🌍",
        "earth_americas": "🌎", "earth_asia": "🌏", "volcano": "🌋",
        "mountain": "⛰️", "deciduous_tree": "🌳", "evergreen_tree": "🌲",
        "palm_tree": "🌴", "cactus": "🌵", "seedling": "🌱",
        "herb": "🌿", "four_leaf_clover": "🍀", "maple_leaf": "🍁",
        "fallen_leaf": "🍂", "leaves": "🍃", "mushroom": "🍄",
        "sunflower": "🌻", "rose": "🌹", "tulip": "🌷", "cherry_blossom": "🌸",
        "bouquet": "💐", "blossom": "🌼",

        // Food
        "apple": "🍎", "green_apple": "🍏", "banana": "🍌", "grapes": "🍇",
        "strawberry": "🍓", "watermelon": "🍉", "lemon": "🍋",
        "peach": "🍑", "cherries": "🍒", "pineapple": "🍍",
        "avocado": "🥑", "tomato": "🍅", "carrot": "🥕", "corn": "🌽",
        "bread": "🍞", "cheese": "🧀", "pizza": "🍕", "hamburger": "🍔",
        "fries": "🍟", "hotdog": "🌭", "taco": "🌮", "spaghetti": "🍝",
        "ramen": "🍜", "sushi": "🍣", "rice": "🍚", "egg": "🥚",
        "popcorn": "🍿", "doughnut": "🍩", "cookie": "🍪", "cake": "🍰",
        "birthday": "🎂", "chocolate_bar": "🍫", "candy": "🍬",
        "ice_cream": "🍨", "honey_pot": "🍯", "coffee": "☕️", "tea": "🍵",
        "beer": "🍺", "beers": "🍻", "wine_glass": "🍷",
        "cocktail": "🍸", "champagne": "🍾", "tumbler_glass": "🥃",

        // Objects and work
        "computer": "💻", "desktop_computer": "🖥️", "keyboard": "⌨️",
        "iphone": "📱", "telephone": "☎️", "printer": "🖨️",
        "floppy_disk": "💾", "cd": "💿", "battery": "🔋",
        "electric_plug": "🔌", "bulb": "💡", "flashlight": "🔦",
        "camera": "📷", "video_camera": "📹", "movie_camera": "🎥",
        "tv": "📺", "radio": "📻", "microphone": "🎤", "headphones": "🎧",
        "musical_note": "🎵", "notes": "🎶", "guitar": "🎸", "drum": "🥁",
        "book": "📖", "books": "📚", "notebook": "📓", "page_facing_up": "📄",
        "newspaper": "📰", "bookmark": "🔖", "label": "🏷️",
        "pencil2": "✏️", "pen": "🖊️", "paperclip": "📎", "scissors": "✂️",
        "straight_ruler": "📏", "triangular_ruler": "📐",
        "wastebasket": "🗑️", "file_folder": "📁", "open_file_folder": "📂",
        "card_index_dividers": "🗂️", "clipboard": "📋", "calendar": "📅",
        "date": "📆", "chart_with_upwards_trend": "📈",
        "chart_with_downwards_trend": "📉", "bar_chart": "📊",
        "mag": "🔍", "mag_right": "🔎", "lock": "🔒", "unlock": "🔓",
        "key": "🔑", "hammer": "🔨", "wrench": "🔧",
        "hammer_and_wrench": "🛠️", "gear": "⚙️", "nut_and_bolt": "🔩",
        "link": "🔗", "chains": "⛓️", "package": "📦", "mailbox": "📫",
        "envelope": "✉️", "email": "📧", "inbox_tray": "📥",
        "outbox_tray": "📤", "satellite": "📡", "moneybag": "💰",
        "dollar": "💵", "credit_card": "💳", "gem": "💎", "crown": "👑",
        "gift": "🎁", "balloon": "🎈", "tada": "🎉", "confetti_ball": "🎊",
        "trophy": "🏆", "medal": "🏅", "dart": "🎯", "game_die": "🎲",
        "video_game": "🎮", "jigsaw": "🧩", "test_tube": "🧪",
        "microscope": "🔬", "telescope": "🔭", "dna": "🧬", "pill": "💊",
        "syringe": "💉", "bed": "🛏️", "door": "🚪", "toilet": "🚽",
        "shower": "🚿", "bath": "🛁", "soap": "🧼", "broom": "🧹",

        // Transport and places
        "rocket": "🚀", "airplane": "✈️", "helicopter": "🚁",
        "car": "🚗", "taxi": "🚕", "bus": "🚌", "truck": "🚚",
        "tractor": "🚜", "bike": "🚲", "scooter": "🛴", "train": "🚆",
        "metro": "🚇", "ship": "🚢", "sailboat": "⛵️", "anchor": "⚓️",
        "house": "🏠", "office": "🏢", "school": "🏫", "hospital": "🏥",
        "bank": "🏦", "hotel": "🏨", "church": "⛪️", "factory": "🏭",
        "construction": "🚧", "statue_of_liberty": "🗽",
        "tokyo_tower": "🗼", "european_castle": "🏰", "tent": "⛺️",
        "beach_with_umbrella": "🏖️", "desert_island": "🏝️",
        "world_map": "🗺️", "compass": "🧭", "round_pushpin": "📍",
        "pushpin": "📌", "triangular_flag_on_post": "🚩",
        "checkered_flag": "🏁", "crossed_flags": "🎌", "white_flag": "🏳️",

        // Signs, arrows and punctuation
        "white_check_mark": "✅", "heavy_check_mark": "✔️",
        "ballot_box_with_check": "☑️", "x": "❌", "negative_squared_cross_mark": "❎",
        "heavy_multiplication_x": "✖️", "heavy_plus_sign": "➕",
        "heavy_minus_sign": "➖", "heavy_division_sign": "➗",
        "warning": "⚠️", "no_entry": "⛔️", "no_entry_sign": "🚫",
        "exclamation": "❗️", "question": "❓", "grey_question": "❔",
        "bangbang": "‼️", "interrobang": "⁉️", "information_source": "ℹ️",
        "recycle": "♻️", "infinity": "♾️", "copyright": "©️",
        "registered": "®️", "tm": "™️", "arrow_right": "➡️",
        "arrow_left": "⬅️", "arrow_up": "⬆️", "arrow_down": "⬇️",
        "arrow_upper_right": "↗️", "arrow_lower_right": "↘️",
        "arrows_counterclockwise": "🔄", "arrow_forward": "▶️",
        "arrow_backward": "◀️", "fast_forward": "⏩", "rewind": "⏪",
        "small_blue_diamond": "🔹", "small_orange_diamond": "🔸",
        "red_circle": "🔴", "large_blue_circle": "🔵",
        "white_circle": "⚪️", "black_circle": "⚫️",
        "green_circle": "🟢", "yellow_circle": "🟡", "orange_circle": "🟠",
        "purple_circle": "🟣", "black_square_button": "🔲",
        "white_square_button": "🔳", "speech_balloon": "💬",
        "thought_balloon": "💭", "zzz": "💤", "hourglass": "⌛️",
        "hourglass_flowing_sand": "⏳", "watch": "⌚️",
        "alarm_clock": "⏰", "stopwatch": "⏱️", "bell": "🔔",
        "no_bell": "🔕", "loudspeaker": "📢", "mega": "📣",
        "bomb": "💣", "poop": "💩", "wrench_and_screwdriver": "🛠️",
        "construction_worker": "👷", "detective": "🕵️",
        "mortar_board": "🎓", "briefcase": "💼", "chart": "💹",
        "scales": "⚖️", "shield": "🛡️", "crystal_ball": "🔮",
    ]
}
