import AppKit

/// The app has no Edit or Window menu, so its windows handle those shortcuts themselves.
class DialogWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard event.type == .keyDown, modifiers == .command else { return super.performKeyEquivalent(with: event) }
        switch event.charactersIgnoringModifiers {
        case "w" where styleMask.contains(.closable) && attachedSheet == nil: performClose(nil)
        case "v": return firstResponder?.tryToPerform(#selector(NSText.paste), with: self) ?? false
        case "c": return firstResponder?.tryToPerform(#selector(NSText.copy(_:)), with: self) ?? false
        case "x": return firstResponder?.tryToPerform(#selector(NSText.cut), with: self) ?? false
        case "a": return firstResponder?.tryToPerform(#selector(NSText.selectAll), with: self) ?? false
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}
