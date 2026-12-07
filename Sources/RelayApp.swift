import AppKit
import SwiftUI
import Darwin

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var store: RunStore?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if let url = Bundle.main.url(forResource:"RelayCA",withExtension:"icns"),
           let icon = NSImage(contentsOf:url) {
            NSApp.applicationIconImage = icon
        }
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { store?.willQuit() }
}

#if !RELAY_UI_TEST
@main
struct RelayApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var store = RunStore()
    init() { _ = signal(SIGPIPE, SIG_IGN) }
    var body: some Scene {
        Window("协作台", id: "main") {
            MainView(store: store)
                .onAppear { delegate.store = store; store.boot() }
        }
        .defaultSize(width: 1080, height: 735)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("新建任务") { store.clearForm() }.keyboardShortcut("n").disabled(store.running)
                Button("选择项目文件夹…") { store.chooseProject(fresh: true) }.keyboardShortcut("o").disabled(store.running)
            }
        }
    }
}
#endif

enum Ink {
    static let side = Color(red:0.083, green:0.089, blue:0.16)
    static let lavender = Color(red:0.72, green:0.74, blue:1)
    static let coral = Color(red:1, green:0.57, blue:0.49)
    static let blue = adaptive(0x444FC5, 0xA7ACFF)
    static let orange = adaptive(0xAA4B34, 0xFFAE97)
    static let mint = adaptive(0x16705C, 0x78DAB8)
    static let fg = adaptive(0x202237, 0xF2F1FA)
    static let sub = adaptive(0x575B72, 0xBCBDCF)
    static let quiet = adaptive(0x62677E, 0xA5A8BE)
    static let page = adaptive(0xF7F7FB, 0x191A29)
    static let paper = adaptive(0xFFFFFF, 0x222333)
    static let line = adaptive(0xDFE0EA, 0x424457)
    static let soft = adaptive(0xEDEDF9, 0x30314F)
    static let primary = Color(red:0.286,green:0.314,blue:0.78)

    private static func adaptive(_ light: Int, _ dark: Int) -> Color {
        Color(nsColor:NSColor(name:nil) { appearance in
            let v = appearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed:CGFloat((v >> 16) & 255)/255, green:CGFloat((v >> 8) & 255)/255,
                           blue:CGFloat(v & 255)/255, alpha:1)
        })
    }
}

struct CAIcon: View {
    let size: CGFloat
    private static let image = Bundle.main.url(forResource:"RelayMark",withExtension:"png").flatMap(NSImage.init(contentsOf:))
    var body: some View {
        Group {
            if let image = Self.image {
                Image(nsImage:image).resizable().interpolation(.high)
            } else {
                Image(nsImage:NSApp.applicationIconImage).resizable()
            }
        }
        .scaledToFit().frame(width:size,height:size).accessibilityHidden(true)
    }
}

enum ActionTone { case primary, secondary, onDark, stop }

struct DeskAction: ButtonStyle {
    var tone: ActionTone = .primary
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        let foreground: Color = !enabled ? Ink.quiet : tone == .primary ? .white : tone == .onDark ? Ink.side : tone == .stop ? Ink.orange : Ink.blue
        let background: Color = !enabled ? Ink.line : tone == .primary ? Ink.primary : tone == .onDark ? .white : Ink.paper
        return configuration.label.font(.system(size:13,weight:.semibold))
            .foregroundStyle(foreground).padding(.horizontal,15).frame(minHeight:37)
            .background(RoundedRectangle(cornerRadius:9).fill(background))
            .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(tone == .secondary || tone == .stop ? Ink.line : .clear).allowsHitTesting(false))
            .brightness(configuration.isPressed ? -0.07 : 0)
            .contentShape(RoundedRectangle(cornerRadius:9))
    }
}

extension View {
    func deskCard(_ radius: CGFloat = 14) -> some View {
        background(RoundedRectangle(cornerRadius:radius).fill(Ink.paper))
            .overlay(RoundedRectangle(cornerRadius:radius).strokeBorder(Ink.line).allowsHitTesting(false))
    }
}

struct MainView: View {
    @ObservedObject var store: RunStore
    @State private var showTools = false
    var body: some View {
        HStack(spacing:0) {
            sideBar.frame(width:198)
            Group {
                switch store.page {
                case .home: WelcomeView(store: store, openTools:{ showTools = true })
                case .compose: ComposerView(store: store, openTools:{ showTools = true })
                case .history: HistoryScreen(store: store)
                case .record(let id):
                    if let run = store.record(id) {
                        ResultScreen(store:store, run:run, openTools:{ showTools = true }).id(id)
                    } else { HistoryScreen(store: store) }
                }
            }
            .frame(maxWidth:.infinity,maxHeight:.infinity).background(Ink.page)
        }
        .frame(minWidth:850,minHeight:582)
        .foregroundStyle(Ink.fg).tint(Ink.blue).background(Ink.page)
        .alert("协作台", isPresented:Binding(get:{!store.info.isEmpty},set:{if !$0 {store.info=""}})) {
            Button("好") { store.info="" }
        } message: { Text(store.info) }
    }

    private var historySelected: Bool {
        switch store.page {
        case .history: return true
        case .record(let id): return !store.running || store.current?.id != id
        default: return false
        }
    }

    private var sideBar: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:8) {
                CAIcon(size:48)
                VStack(alignment:.leading,spacing:3) {
                    Text("协作台").font(.system(size:20,weight:.bold)).foregroundStyle(.white)
                    Text("Codex × Antigravity").font(.system(size:10,weight:.medium)).foregroundStyle(Color.white.opacity(0.68))
                }
            }.padding(.leading,11).padding(.top,22).padding(.bottom,26)
            VStack(spacing:4) {
                nav("首页","house",active:store.page == .home) { store.page = .home }
                nav("新建任务","square.and.pencil",active:store.page == .compose) { store.page = .compose }
                    .disabled(store.running)
                nav("运行记录","clock.arrow.circlepath",active:historySelected) { store.page = .history }
                if store.running, let job=store.current {
                    nav("当前任务","waveform.path.ecg",active:store.page == .record(job.id)) { store.page = .record(job.id) }
                }
            }.padding(.horizontal,12)
            Spacer(minLength:24)
            Rectangle().fill(Color.white.opacity(0.10)).frame(height:1).padding(.horizontal,17)
            Button { showTools.toggle() } label: {
                HStack(spacing:8) {
                    Circle().fill(store.probing ? Ink.lavender : store.toolsReady ? Color(red:0.43,green:0.84,blue:0.68) : Ink.coral).frame(width:8,height:8)
                    VStack(alignment:.leading,spacing:3) {
                        Text("工具连接").font(.system(size:12,weight:.semibold)).foregroundStyle(.white)
                        Text(store.probing ? "正在检测…" : store.toolsReady ? "已检测到两个工具" : "检查本机工具")
                            .font(.system(size:10)).foregroundStyle(Color.white.opacity(0.68))
                    }
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.white.opacity(0.65))
                }.padding(.horizontal,19).frame(height:61).contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityLabel("工具连接")
            .popover(isPresented:$showTools,arrowEdge:.trailing) { ToolsView(store:store) }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).background(Ink.side)
    }

    private func nav(_ title:String, _ symbol:String, active:Bool, action:@escaping ()->Void) -> some View {
        Button(action:action) {
            HStack(spacing:11) {
                Image(systemName:symbol).font(.system(size:15,weight:.medium)).frame(width:20)
                Text(title).font(.system(size:13,weight:active ? .semibold : .medium))
                Spacer()
            }.padding(.horizontal,11).frame(height:38)
                .foregroundStyle(active ? Color.white : Color.white.opacity(0.78))
                .background(active ? Color(red:0.24,green:0.25,blue:0.43) : .clear,in:RoundedRectangle(cornerRadius:8))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title).accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct ToolsView: View {
    @ObservedObject var store: RunStore
    var body: some View {
        VStack(alignment:.leading,spacing:15) {
            HStack {
                Text("本机工具连接").font(.headline)
                Spacer()
                Button("重新检测") { store.probe() }.disabled(store.probing)
            }
            tool("Codex",store.codex)
            Divider()
            tool("Antigravity · Gemini",store.gemini)
            if !store.toolIssue.isEmpty {
                Text(store.toolIssue).font(.caption).foregroundStyle(Ink.orange).textSelection(.enabled)
            }
            Text("任务使用两个工具各自的本机账号。运行时会将需求和本轮执行记录交给对应模型。")
                .font(.caption).foregroundStyle(.secondary)
        }.padding(18).frame(width:355)
    }
    private func tool(_ name:String,_ value:ToolInfo)->some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Text(name).font(.subheadline.bold()); Spacer()
                Text(store.probing ? "检测中" : value.ok ? "已检测" : "未就绪")
                    .font(.caption).foregroundStyle(value.ok ? Ink.mint : Ink.orange)
            }
            if !value.version.isEmpty { Text(value.version).font(.caption).foregroundStyle(.secondary) }
            if !value.path.isEmpty { Text(value.path).font(.system(size:10,design:.monospaced)).textSelection(.enabled) }
        }
    }
}

struct PageHeading: View {
    let title: String
    var subtitle: String = ""
    var body: some View {
        VStack(alignment:.leading,spacing:8) {
            Text(title).font(.system(size:30,weight:.bold)).foregroundStyle(Ink.fg).accessibilityAddTraits(.isHeader)
            if !subtitle.isEmpty {
                Text(subtitle).font(.system(size:13)).foregroundStyle(Ink.sub).fixedSize(horizontal:false,vertical:true)
            }
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}
