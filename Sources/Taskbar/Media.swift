import AppKit

enum Media {
    static let apps: Set<String> = [
        "com.spotify.client", "com.apple.Music", "com.apple.podcasts", "com.apple.TV",
        "org.videolan.vlc", "com.colliderli.iina", "com.apple.QuickTimePlayerX",
    ]

    // NX_KEYTYPE_* from IOKit's ev_keymap.h
    static let playPause: Int32 = 16
    static let next: Int32 = 17
    static let previous: Int32 = 18

    static func isMediaApp(_ bundleID: String?) -> Bool {
        bundleID.map(apps.contains) ?? false
    }

    // Same events as the keyboard's media keys, so they reach the app that is currently playing.
    static func send(_ key: Int32) {
        for down in [true, false] {
            let state: Int32 = down ? 0xA : 0xB
            let event = NSEvent.otherEvent(with: .systemDefined, location: .zero,
                                           modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state) << 8),
                                           timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                                           data1: Int((key << 16) | (state << 8)), data2: -1)
            event?.cgEvent?.post(tap: .cghidEventTap)
        }
    }
}
