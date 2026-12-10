import SwiftUI

/// Colours from the design canvas (lime = exercise, blue = rest).
enum Theme {
    static let work = Color(red: 0xC6 / 255, green: 0xF4 / 255, blue: 0x32 / 255)
    static let rest = Color(red: 0x5B / 255, green: 0x9B / 255, blue: 0xFF / 255)
    static let heart = Color(red: 0xFF / 255, green: 0x5A / 255, blue: 0x5F / 255)
    static let energy = Color(red: 0xFF / 255, green: 0x9F / 255, blue: 0x43 / 255)
    static let muted = Color(red: 0xA1 / 255, green: 0xA1 / 255, blue: 0xAA / 255)
    static let track = Color(red: 0x2A / 255, green: 0x2B / 255, blue: 0x2F / 255)
    static let surface = Color(red: 0x1A / 255, green: 0x1B / 255, blue: 0x1E / 255)
    /// Water: its own colour, so it never reads as work or rest.
    static let water = Color(red: 0x38 / 255, green: 0xD3 / 255, blue: 0xF0 / 255)
    static let waterTrack = Color(red: 0x12 / 255, green: 0x38 / 255, blue: 0x42 / 255)
    static let waterButton = Color(red: 0x0F / 255, green: 0x2A / 255, blue: 0x31 / 255)
    /// The water Undo toast: lighter than the list's cards and tinted, so it floats above them.
    static let toast = Color(red: 0x16 / 255, green: 0x3A / 255, blue: 0x44 / 255)
    static let onWater = Color(red: 0x04 / 255, green: 0x18 / 255, blue: 0x1D / 255)
    static let background = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0C / 255)
}
