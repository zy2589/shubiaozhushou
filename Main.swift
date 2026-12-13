import SwiftUI
import UniformTypeIdentifiers
@main struct Helper: App {
    @StateObject var engine = Engine()
    @AppStorage("smartDeleteKey") var smartDeleteKey = true
    @ObservedObject var pinned = pin
    @AppStorage("mappedKeyMethod") var method = "automatic"
    @AppStorage("allowKeyFallback") var keyFallback = true
    @Environment(\.openWindow) var open
    var body: some Scene {
        Window("鼠标助手",id:"main") {
            Root(e:engine).environment(\.locale, Locale(identifier:"zh-Hans")).frame(minWidth:740,minHeight:510)
                .onAppear { engine.connect() }
                .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)){ _ in engine.connect() }
        }.defaultSize(width:800,height:550)
        MenuBarExtra("鼠标助手",systemImage:engine.paused ? "pause.circle" : "cursorarrow.motionlines") {
            Button("全局动作…"){ open(id:"main"); NSApp.activate(ignoringOtherApps:true) }
            Button(engine.paused ? "继续手势" : "暂停手势"){ engine.paused.toggle() }
            Picker("映射键发送方式",selection:$method) {
                Text("按应用自动选择").tag("automatic")
                Text("主键附带修饰键").tag("compact")
                Text("完整按下和松开").tag("full")
            }.disabled(!keyFallback)
            Text(CGPreflightScreenCaptureAccess() ? "录屏权限已生效" : "录屏权限未生效")
            Toggle("访达 Delete 键移到废纸篓",isOn:$smartDeleteKey)
            Toggle("无菜单时使用映射键",isOn:$keyFallback)
            Button("截图并置顶"){ capture() }
            if pinned.pinned { Button("取消全部窗口置顶"){ pinned.clear() } }
            Divider()
            Button("退出鼠标助手"){ NSApp.terminate(nil) }
        }
    }
}
struct Root: View {
    @ObservedObject var e:Engine
    @StateObject var form = FormData()
    @AppStorage("smartDeleteKey") var smartDeleteKey = true
    @AppStorage("allowKeyFallback") var keyFallback = true
    var duplicate:Bool { e.actions.contains { $0.id != form.draft.id && elasticScore(recognitionSample($0.shape),recognitionSample(form.draft.shape)) < 0.16 } }
    func stop() {
        if let m = form.monitor { NSEvent.removeMonitor(m) }
        form.monitor = nil; form.recording = false
    }
    func listen() {
        stop(); form.recording = true
        form.monitor = NSEvent.addLocalMonitorForEvents(matching:.keyDown) { event in
            stop()
            if event.keyCode == 53 { return nil }
            let mods = event.modifierFlags.intersection([.command,.control,.option,.shift])
            form.draft.flags = UInt64(mods.rawValue); form.draft.key = event.keyCode
            let names:[UInt16:String] = [36:"回车",48:"制表",49:"空格",51:"删除",117:"向前删除",76:"小键盘回车",115:"行首",119:"行尾",116:"向上翻页",121:"向下翻页",123:"←",124:"→",125:"↓",126:"↑"]
            var s = ""
            if mods.contains(.control) { s += "⌃" }
            if mods.contains(.option) { s += "⌥" }
            if mods.contains(.shift) { s += "⇧" }
            if mods.contains(.command) { s += "⌘" }
            form.draft.label = s + (names[event.keyCode] ?? event.charactersIgnoringModifiers?.uppercased() ?? "按键 \(event.keyCode)")
            return nil
        }
    }
    func select(_ a:Action) { stop(); form.draft = a }
    var body:some View {
        VStack(spacing:0) {
            if !e.active {
                HStack {
                    Text("请在隐私与安全 → 设备控制和数据访问中授权")
                    Spacer()
                    Button("打开系统设置"){ _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt":true] as CFDictionary); NSWorkspace.shared.open(URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!) }
                    Button("重新检测"){ e.connect() }
                }.padding()
            }
            HStack(spacing:0) {
                VStack(alignment:.leading) {
                    Label("全局动作",systemImage:"globe").font(.headline).padding()
                    ScrollView {
                        if e.actions.isEmpty { Text("尚未设置手势").foregroundStyle(.secondary).padding() }
                        ForEach(e.actions) { a in
                            Button { select(a) } label:{
                                HStack {
                                    PreviewLine(points:a.shape).frame(width:54,height:32)
                                    VStack(alignment:.leading) {
                                        Text(a.name).bold()
                                        Text(a.enabled ? a.target : "已停用").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }.padding(9).background(form.draft.id == a.id ? Color.accentColor.opacity(0.17) : Color.clear,in:RoundedRectangle(cornerRadius:9))
                            }.buttonStyle(.plain)
                        }
                    }.padding(.horizontal,10)
                    Button { select(Action()) } label:{ Label("添加动作",systemImage:"plus") }.padding()
                }.frame(width:230).background(.quaternary.opacity(0.5))
                Divider()
                editor.padding(24)
            }
            Divider()
            HStack {
                Toggle("启用全局手势",isOn:Binding(get:{!e.paused},set:{e.paused = !$0})).toggleStyle(.switch)
                Spacer()
                Text(CGPreflightScreenCaptureAccess() ? "截图权限已生效" : "截图权限未生效")
                Toggle("访达 Delete 键移到废纸篓",isOn:$smartDeleteKey)
            Toggle("无菜单时使用映射键",isOn:$keyFallback).help("优先使用原生菜单和系统接口。关闭后，缺少可用菜单的快捷键将不会发送。").foregroundStyle(.secondary)
            }.padding(12)
        }.onAppear { select(e.actions.first ?? Action()) }.onDisappear { stop() }
        .onChange(of:form.draft.mode) { _,_ in
            stop()
            if form.draft.name.isEmpty && !form.draft.launch && form.draft.mode != 0 { form.draft.name = form.draft.target }
        }
    }
    var editor:some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Text("自定义动作").font(.title2.bold())
                Spacer()
                Toggle("启用",isOn:$form.draft.enabled)
            }
            TextField("动作名称",text:$form.draft.name).textFieldStyle(.roundedBorder)
            HStack {
                Text("鼠标手势").bold()
                Spacer()
                if let samples = form.draft.trainingSamples {
                    Text("录制 \(samples.count)/3 次").foregroundStyle(.secondary)
                } else { Text("画三次完成录制").foregroundStyle(.secondary) }
            }
            Pad(action:$form.draft,engine:e).frame(height:112)
            HStack {
                Text(duplicate ? "与已有手势过于相似，请改画明显不同的形状" : "按住左键或右键画一笔，圆点为起点").foregroundStyle(duplicate ? Color.orange : Color.secondary)
                Spacer()
                Button("清除"){ form.draft.path = ""; form.draft.line = nil; form.draft.recordedPoints = nil; form.draft.recordedCanvas = nil; form.draft.trainingSamples = nil; form.draft.trainingRaw = nil }
            }
            Picker("执行",selection:$form.draft.mode) {
                Text("快捷键").tag(0); Text("打开应用").tag(1); Text("最大化").tag(2); Text("置顶").tag(3); Text("截图").tag(4)
                Text(Action.arrangeTitle).tag(Action.arrangeMode)
                ForEach(groups.indices,id: \.self) { i in
                    Section(groups[i].0) {
                        ForEach(groups[i].1) { item in Text(item.title).tag(item.id) }
                    }
                }
            }.pickerStyle(.menu)
            if form.draft.mode == 0 {
                HStack {
                    Button(form.recording ? "请按快捷键，按退出键取消" : "录入快捷键"){ listen() }
                    Text(form.draft.label).font(.title3)
                }
            } else if form.draft.launch {
                HStack {
                    Button("选择应用…"){
                        let panel = NSOpenPanel()
                        panel.title = "选择要打开的应用"
                        panel.prompt = "选择"
                        panel.allowedContentTypes = [.applicationBundle]
                        panel.directoryURL = URL(fileURLWithPath:"/Applications")
                        if panel.runModal() == .OK, let url = panel.url {
                            form.draft.app = url.path
                            if form.draft.name.isEmpty { form.draft.name = url.deletingPathExtension().lastPathComponent }
                        }
                    }
                    Text(form.draft.target)
                }
            } else if form.draft.mode == Action.arrangeMode {
                Text("刷新当前访达文件夹，切换到图标视图，按名称整理一次并开启网格吸附。").fixedSize(horizontal:false,vertical:true)
            } else if form.draft.mode == 40 {
                Text("访达中将选中项目移到废纸篓，编辑文字时向前删除，其他应用发送 Delete 键。")
            } else if form.draft.mode >= 5 {
                Text(form.draft.mode == 5 ? "在访达中先选中文件或文件夹，触发手势后输入新名称。" : "对当前应用执行“" + form.draft.target + "”。")
            } else if form.draft.mode == 4 { Text("框选截图后自动置顶，双击缩放，右键关闭。") } else {
                Text(form.draft.mode == 3 ? "在目标窗口内起笔开启实时画面置顶。点击切回原窗口操作，右键取消。" : "将当前窗口放大到屏幕可用区域。").foregroundStyle(.secondary)
            }
            Spacer()
            HStack {
                if e.actions.contains(where:{$0.id == form.draft.id}) {
                    Button("删除动作",role:.destructive){ form.deleting = true }.alert("删除这个动作？",isPresented:$form.deleting){
                        Button("删除",role:.destructive){ e.actions.removeAll{$0.id == form.draft.id}; select(e.actions.first ?? Action()) }
                        Button("取消",role:.cancel){}
                    }
                }
                Spacer()
                if [3,6,8,9].contains(form.draft.mode) || (form.draft.mode == 0 && form.draft.flags == CGEventFlags.maskCommand.rawValue && [8,9].contains(form.draft.key ?? 0)) {
                    if form.draft.mode != 3 {
                        Menu("指定应用试用") {
                            ForEach(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }, id: \.processIdentifier) { app in
                                Button(app.localizedName ?? "应用") {
                                    let action = form.draft
                                    NSApp.hide(nil)
                                    app.activate(options:[])
                                    DispatchQueue.main.asyncAfter(deadline:.now()+0.6) {
                                        guard app.isActive else { notice("目标应用未在前台，已取消"); return }
                                        action.run()
                                    }
                                }
                            }
                        }.fixedSize().disabled(!e.active)
                    }
                    Button("在上一应用试用") {
                        let action = form.draft
                        NSApp.hide(nil)
                        DispatchQueue.main.asyncAfter(deadline:.now()+0.4) {
                            guard NSWorkspace.shared.frontmostApplication?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
                            action.run()
                        }
                    }.disabled(!e.active).help("隐藏鼠标助手后，在先前的应用执行当前动作")
                }
                Button("保存动作"){
                    if let i = e.actions.firstIndex(where:{$0.id == form.draft.id}) { e.actions[i] = form.draft } else { e.actions.append(form.draft) }
                }.buttonStyle(.borderedProminent).disabled(form.recording || (form.draft.trainingSamples != nil && form.draft.trainingSamples!.count < 3) || duplicate || form.draft.name.trimmingCharacters(in:.whitespaces).isEmpty || form.draft.shape.isEmpty || (form.draft.mode == 0 && form.draft.key == nil) || (form.draft.launch && form.draft.app.isEmpty) || e.actions.contains(where:{$0.id == form.draft.id && $0 == form.draft}))
            }
        }
    }
}
struct PreviewLine:View {
    var points:[CGPoint]
    var recordedCanvas:CGSize? = nil
    var body:some View {
        Canvas { ctx,size in
            guard let first = points.first else { return }
            let rect = points.reduce(CGRect.null) { $0.union(CGRect(origin:$1,size:.zero)) }
            func project(_ p:CGPoint)->CGPoint {
                if let canvas = recordedCanvas {
                    let factor = min(1,size.width/max(1,canvas.width),size.height/max(1,canvas.height))
                    return CGPoint(x:(size.width-canvas.width*factor)/2+p.x*factor,
                                   y:(size.height-canvas.height*factor)/2+p.y*factor)
                }
                let scale = min((size.width-12)/max(0.001,rect.width),(size.height-12)/max(0.001,rect.height))
                return CGPoint(x:size.width/2+(p.x-rect.midX)*scale,y:size.height/2+(p.y-rect.midY)*scale)
            }
            var path = Path()
            path.move(to:project(first))
            for p in points.dropFirst() { path.addLine(to:project(p)) }
            ctx.stroke(path,with:.color(.blue),style:StrokeStyle(lineWidth:2.7,lineCap:.round,lineJoin:.round))
            let a = project(first)
            ctx.fill(Path(ellipseIn:CGRect(x:a.x-3.7,y:a.y-3.7,width:7.4,height:7.4)),with:.color(.blue))
        }
    }
}
struct Pad:View {
    @Binding var action:Action
    var engine:Engine
    var body:some View {
        ZStack {
            RoundedRectangle(cornerRadius:12).fill(Color.accentColor.opacity(0.07))
            if action.shape.isEmpty { Text("在这里绘制手势").foregroundStyle(.secondary) }
            else {
                PreviewLine(points:action.recordedPoints ?? action.shape,recordedCanvas:action.recordedCanvas)
            }
            Surface(action:$action)
        }.onHover { engine.editing = $0 }.onDisappear { engine.editing = false }
    }
}
struct Surface:NSViewRepresentable {
    @Binding var action:Action
    func makeNSView(context:Context)->Draw { Draw() }
    func updateNSView(_ v:Draw,context:Context) {
        v.changed = { points,canvas in
            if action.trainingSamples?.count == 3 || action.trainingSamples == nil {
                action.trainingSamples = []
                action.trainingRaw = []
            }
            let normalized = recognitionSample(points)
            if let first = action.trainingSamples?.first,
               elasticScore(normalized,first) > 0.65 {
                notice("这次走向与前一次差别较大，请再画一次")
                return
            }
            action.trainingSamples?.append(normalized)
            action.trainingRaw?.append(points)
            let chosen = representativeSample(action.trainingSamples ?? [])
            action.line = action.trainingSamples?[chosen]
            action.path = ""
            action.recordedPoints = action.trainingRaw?[chosen]
            action.recordedCanvas = canvas
        }
    }
    class Draw:Ink {
        var changed:(([CGPoint],CGSize)->Void)?
        var stroke:Stroke?
        override func mouseDown(with e:NSEvent){ stroke = Stroke(origin:convert(e.locationInWindow,from:nil)) }
        override func mouseDragged(with e:NSEvent){ stroke?.add(convert(e.locationInWindow,from:nil)); points = stroke?.points ?? [] }
        override func mouseUp(with e:NSEvent){
            mouseDragged(with:e)
            if let s = stroke,s.valid { changed?(s.points,bounds.size) }
            points = []; stroke = nil
        }
        override func rightMouseDown(with e:NSEvent){ mouseDown(with:e) }
        override func rightMouseDragged(with e:NSEvent){ mouseDragged(with:e) }
        override func rightMouseUp(with e:NSEvent){ mouseUp(with:e) }
    }
}

final class FormData:ObservableObject {
    @Published var draft = Action()
    @Published var monitor:Any?
    @Published var recording = false
    @Published var drawing:Stroke?
    @Published var deleting = false
}
