import Cocoa
struct Stroke {
    var points:[CGPoint]
    init(origin:CGPoint) { points = [origin] }
    mutating func add(_ p:CGPoint) {
        if distance(p,points.last!) >= 2 { points.append(p) }
    }
    var valid:Bool { points.contains { distance(points[0],$0) >= 16 } }
}
func distance(_ a:CGPoint,_ b:CGPoint)->CGFloat { hypot(a.x-b.x,a.y-b.y) }
func sample(_ p:[CGPoint])->[CGPoint] {
    guard p.count > 1 else { return [] }
    var lengths:[CGFloat] = [0]
    for i in 1..<p.count { lengths.append(lengths.last! + distance(p[i],p[i-1])) }
    guard let total = lengths.last,total > 0 else { return [] }
    var j = 1
    var result = [CGPoint]()
    for i in 0...47 {
        let t = total * CGFloat(i)/47
        while j < p.count-1 && lengths[j] < t { j += 1 }
        let f = (t-lengths[j-1])/max(0.0001,lengths[j]-lengths[j-1])
        let a = p[j-1], b = p[j]
        result.append(CGPoint(x:a.x+(b.x-a.x)*f,y:a.y+(b.y-a.y)*f))
    }
    let center = CGPoint(x:result.map(\.x).reduce(0,+)/48,y:result.map(\.y).reduce(0,+)/48)
    let size = sqrt(result.map { pow(distance(center,$0),2) }.reduce(0,+)/48)
    guard size > 0 else { return [] }
    return result.map { CGPoint(x:($0.x-center.x)/size,y:($0.y-center.y)/size) }
}
func score(_ a:[CGPoint],_ b:[CGPoint])->CGFloat {
    guard a.count == 48 && b.count == 48 else { return 10 }
    var error:CGFloat = 0
    for i in a.indices {
        let d = distance(a[i],b[i])
        error += d
        if i >= 5 {
            let v = CGPoint(x:a[i].x-a[i-5].x,y:a[i].y-a[i-5].y)
            let w = CGPoint(x:b[i].x-b[i-5].x,y:b[i].y-b[i-5].y)
            error += 0.55 * distance(v,w)
        }
    }
    return error/48
}
extension Action {
    var shape:[CGPoint] {
        if let line { return line }
        var pts:[CGPoint] = [.zero]
        for c in path {
            guard let i = Array("→↘↓↙←↖↑↗").firstIndex(of:c) else { continue }
            let angle = CGFloat(i) * .pi/4
            let p = pts.last!
            pts.append(CGPoint(x:p.x+cos(angle),y:p.y+sin(angle)))
        }
        return sample(pts)
    }
    static func match(_ points:[CGPoint],in actions:[Action])->Action? {
        let input = recognitionSample(points)
        let choices = actions.filter(\.enabled).map { ($0,$0.recognitionDistance(input)) }.sorted { $0.1 < $1.1 }
        guard let best = choices.first,best.1 < (best.0.mode == 40 ? 0.27 : 0.48) else { return nil }
        if choices.count > 1 && choices[1].1-best.1 < max(0.035,best.1*0.20) { return nil }
        return best.0
    }
}
class Ink:NSView {
    override var isFlipped:Bool { true }
    var points:[CGPoint] = [] { didSet { needsDisplay = true } }
    override func draw(_ rect:NSRect) {
        guard let first = points.first else { return }
        let path = NSBezierPath()
        path.move(to:first)
        for p in points.dropFirst() { path.line(to:p) }
        path.lineCapStyle = .round; path.lineJoinStyle = .round
        NSColor.white.withAlphaComponent(0.8).setStroke(); path.lineWidth = 6; path.stroke()
        NSColor.systemBlue.setStroke(); path.lineWidth = 3.5; path.stroke()
        NSColor.systemBlue.setFill()
        NSBezierPath(ovalIn:NSRect(x:first.x-4,y:first.y-4,width:8,height:8)).fill()
    }
}
final class Trail {
    var panel:NSPanel?
    var ink:Ink?
    func update(_ points:[CGPoint]) {
        let r = NSScreen.screens.reduce(NSRect.null) { $0.union($1.frame) }
        if panel?.frame != r {
            panel?.orderOut(nil)
            let p = NSPanel(contentRect:r,styleMask:[.nonactivatingPanel,.borderless],backing:.buffered,defer:false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = false
            p.level = .popUpMenu; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces,.fullScreenAuxiliary]
            let v = Ink(frame:NSRect(origin:.zero,size:r.size))
            p.contentView = v; panel = p; ink = v
        }
        let dy = r.maxY - (NSScreen.screens.first?.frame.maxY ?? 0)
        ink?.points = points.map { CGPoint(x:$0.x-r.minX,y:$0.y+dy) }
        if panel?.isVisible != true { panel?.orderFrontRegardless() }
    }
    func hide(){ panel?.orderOut(nil); ink?.points = [] }
}
private var lastNotice:NSPanel?
func notice(_ text:String) {
    lastNotice?.orderOut(nil)
    let label = NSTextField(labelWithString:text)
    label.font = .systemFont(ofSize:16,weight:.medium); label.sizeToFit()
    let p = NSPanel(contentRect:NSRect(x:0,y:0,width:label.frame.width+36,height:46),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
    p.level = .popUpMenu; p.ignoresMouseEvents = true; p.hidesOnDeactivate = false
    label.setFrameOrigin(NSPoint(x:18,y:13)); p.contentView?.addSubview(label)
    if let r = NSScreen.screens.first(where:{$0.frame.contains(NSEvent.mouseLocation)})?.visibleFrame {
        p.setFrameOrigin(NSPoint(x:r.midX-p.frame.width/2,y:r.minY+75))
    }
    lastNotice = p; p.orderFrontRegardless()
    DispatchQueue.main.asyncAfter(deadline:.now()+1.2) { p.orderOut(nil) }
}
