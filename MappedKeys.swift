import Cocoa

enum KeyMethod:String {
    case automatic, compact, full
    func resolved(bundle:String?,flags:CGEventFlags)->KeyMethod {
        guard self == .automatic else { return self }
        if bundle?.lowercased().hasPrefix("com.blackmagic-design.davinciresolve") == true || flags.contains(.maskShift) { return .full }
        return .compact
    }
}

// Build the entire chord before posting. Never leave a half-created modifier down.
func mappedEvents(_ key: UInt16, _ flags: CGEventFlags,method:KeyMethod = .full) -> [CGEvent] {
    let compact = method == .compact
    guard let source = CGEventSource(stateID:compact ? .hidSystemState : .privateState) else { return [] }
    let modifiers: [(UInt16,CGEventFlags)] = [
        (59,.maskControl),(58,.maskAlternate),(56,.maskShift),(55,.maskCommand)
    ].filter { flags.contains($0.1) }
    var active = compact ? flags : CGEventFlags()
    var events:[CGEvent] = []
    func append(_ code: UInt16, _ down: Bool, modifier: Bool = false) -> Bool {
        guard let event = CGEvent(keyboardEventSource:source,virtualKey:code,keyDown:down) else { return false }
        if modifier { event.type = .flagsChanged }
        event.flags = active
        event.setIntegerValueField(.eventSourceUserData,value:719421)
        events.append(event)
        return true
    }
    if compact {
        guard append(key,true),append(key,false) else { return [] }
        return events
    }
    for (code,flag) in modifiers {
        active.insert(flag)
        guard append(code,true,modifier:true) else { return [] }
    }
    guard append(key,true), append(key,false) else { return [] }
    for (code,flag) in modifiers.reversed() {
        active.remove(flag)
        guard append(code,false,modifier:true) else { return [] }
    }
    return events
}

@discardableResult
func postShortcut(_ key:UInt16,_ flags:CGEventFlags,_ pid:pid_t) -> Bool {
    let bundle = NSRunningApplication(processIdentifier:pid)?.bundleIdentifier
    let requested = KeyMethod(rawValue:UserDefaults.standard.string(forKey:"mappedKeyMethod") ?? "") ?? .automatic
    let method = requested.resolved(bundle:bundle,flags:flags)
    let events = mappedEvents(key,flags,method:method)
    guard !events.isEmpty, CGPreflightPostEventAccess() else {
        notice("无法发送按键，请检查设备控制权限"); return false
    }
    guard NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else {
        notice("前台应用已切换，已取消按键"); return false
    }
    let physical = CGEventSource.flagsState(.hidSystemState)
    if !physical.intersection([.maskShift,.maskCommand,.maskAlternate,.maskControl]).isEmpty {
        notice("请松开修饰键再画手势"); return false
    }
    for event in events {
        event.timestamp = DispatchTime.now().uptimeNanoseconds
        event.post(tap:.cghidEventTap)
    }
    return true
}
