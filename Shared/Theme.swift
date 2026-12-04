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
    static let background = Color(red: 0x0B / 255, green: 0x0B / 255, blue: 0x0C / 255)
}
