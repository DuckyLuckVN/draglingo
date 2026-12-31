import AppKit

enum SystemSettings: String {
    case screenRecording = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
    case languages = "x-apple.systempreferences:com.apple.Localization-Settings.extension"
    case loginItems = "x-apple.systempreferences:com.apple.LoginItems-Settings.extension"

    func open() { NSWorkspace.shared.open(URL(string: rawValue)!) }
}
