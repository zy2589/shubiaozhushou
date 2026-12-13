import Cocoa

let textDeletionRoles:Set<String> = ["AXTextField","AXTextArea","AXComboBox","AXSearchField"]
func finderDeletionContext(_ pid:pid_t)->Bool? {
    let app = AXUIElementCreateApplication(pid)
    guard let focus = element(app,"AXFocusedUIElement") else { return nil }
    var node:AXUIElement? = focus
    for _ in 0..<10 {
        guard let current = node,let role = attr(current,"AXRole") as? String else { break }
        if textDeletionRoles.contains(role) { return false }
        if ["AXCollection","AXList","AXGrid","AXOutline","AXTable","AXBrowser"].contains(role) { return true }
        if attr(current,"AXIdentifier") as? String == "IconView" { return true }
        if role == "AXWindow" || role == "AXApplication" { break }
        node = element(current,"AXParent")
    }
    // Unknown controls must retain their physical key behavior.
    return nil
}
func moveFinderSelectionToTrash(_ pid:pid_t) {
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }
    let result = pressMenu(AXUIElementCreateApplication(pid),30,pid:pid)
    if result == .unavailable {
        postShortcut(51,.maskCommand,pid)
    } else if result == .uncertain { notice("应用未确认删除结果，未重复执行") }
}

func browserDeleteKey(bundle:String?)->UInt16? {
    guard let bundle else { return nil }
    return ["com.google.Chrome","com.google.Chrome.beta","com.google.Chrome.dev",
            "com.apple.Safari","com.microsoft.edgemac","org.mozilla.firefox",
            "com.brave.Browser"].contains(bundle) ? 51 : nil
}
