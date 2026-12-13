import Cocoa

// Window Server coordinates and AX coordinates both use a top-left origin.
struct WindowInfo {
    let id: CGWindowID
    let pid: pid_t
    let rect: CGRect
    let layer: Int
    static func visible() -> [WindowInfo] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
        return list.compactMap { item in
            guard let id = item[kCGWindowNumber as String] as? UInt32,
                  let pid = item[kCGWindowOwnerPID as String] as? Int32,
                  let layer = item[kCGWindowLayer as String] as? Int,
                  let b = item[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation:b),
                  rect.width > 1,rect.height > 1,
                  (item[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { return nil }
            return WindowInfo(id:id,pid:pid,rect:rect,layer:layer)
        }
    }
    func covered(in list:[WindowInfo]) -> Bool {
        for other in list {
            if other.id == id { return false }
            if other.layer == 0 && other.rect.intersects(rect) { return true }
        }
        return false
    }
}
func frameOf(_ win:AXUIElement)->CGRect? {
    guard let a = attr(win,"AXPosition"),let b = attr(win,"AXSize"),
          CFGetTypeID(a) == AXValueGetTypeID(), CFGetTypeID(b) == AXValueGetTypeID() else { return nil }
    var origin = CGPoint.zero, size = CGSize.zero
    guard AXValueGetValue(a as! AXValue,.cgPoint,&origin),AXValueGetValue(b as! AXValue,.cgSize,&size) else { return nil }
    return CGRect(origin:origin,size:size)
}
func sameFrame(_ a:CGRect,_ b:CGRect)->Bool {
    abs(a.minX-b.minX)<3 && abs(a.minY-b.minY)<3 && abs(a.width-b.width)<4 && abs(a.height-b.height)<4
}
func nativePinItem(_ app:AXUIElement,_ win:AXUIElement)->AXUIElement? {
    guard let focused = element(app,"AXFocusedWindow"),CFEqual(win,focused),
          let bar = element(app,"AXMenuBar"), let menus = attr(bar,"AXChildren") as? [AXUIElement] else { return nil }
    let labels = ["始终置顶","保持在最前面","浮动在最前面","浮于顶层","Float on Top","Always on Top","Keep on Top","Stay on Top","Always On Top","取消置顶","Stop Floating on Top"]
    for menu in menus where ["窗口","視窗","Window","显示","显示方式","View"].contains(attr(menu,"AXTitle") as? String ?? "") {
        guard let sub = (attr(menu,"AXChildren") as? [AXUIElement])?.first,let items = attr(sub,"AXChildren") as? [AXUIElement] else { continue }
        if let item = items.first(where:{ labels.contains(attr($0,"AXTitle") as? String ?? "") && attr($0,"AXEnabled") as? Bool == true }) { return item }
    }
    return nil
}
