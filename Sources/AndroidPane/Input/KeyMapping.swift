import AppKit
import Foundation

enum KeyMapping {
    static func w3cKey(for event: NSEvent) -> String? {
        switch event.keyCode {
        case 36, 76: return "Enter"
        case 48: return "Tab"
        case 49: return " "
        case 51: return "Backspace"
        case 53: return "Escape"
        case 117: return "Delete"
        case 123: return "ArrowLeft"
        case 124: return "ArrowRight"
        case 125: return "ArrowDown"
        case 126: return "ArrowUp"
        case 115: return "Home"
        case 119: return "End"
        case 116: return "PageUp"
        case 121: return "PageDown"
        case 122: return "F1"
        default:
            break
        }

        if let chars = event.charactersIgnoringModifiers, chars.count == 1 {
            let scalar = chars.unicodeScalars.first!
            if scalar.isASCII && scalar.value >= 32 && scalar.value < 127 {
                return chars
            }
        }
        if let chars = event.characters, !chars.isEmpty {
            return chars
        }
        return nil
    }

    static let back = "GoBack"
    static let home = "GoHome"
    static let recents = "AppSwitch"
}
