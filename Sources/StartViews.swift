import AppKit
import SwiftUI

struct WelcomeView: View {
    @ObservedObject var store: RunStore
    let openTools: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:18) {
                PageHeading(title:"开始一次协作", subtitle:"每轮都会记录实际改动和测试结果，你也可以随时停止任务。")
                    .padding(.bottom,5)
                sampleCard
                projectCard
                FirstRunGuide().padding(.top,4)
                if !store.history.isEmpty {
                    VStack(alignment:.leading,spacing:9) {
                        HStack {
                            Text("最近运行").font(.system(size:16,weight:.semibold))
                            Spacer()
                            Button("查看全部") { store.page = .history }
                                .buttonStyle(.plain).foregroundStyle(Ink.blue).font(.system(size:12,weight:.medium))
                        }
                        VStack(spacing:0) {
                            ForEach(Array(store.history.prefix(2))) { run in
                                HistoryRow(run:run) { store.selectHistory(run) }
                                if run.id != store.history.prefix(2).last?.id { Divider().padding(.horizontal,14) }
                            }
                        }.deskCard(12)
                    }.padding(.top,3)
                }
            }.frame(maxWidth:900).padding(.horizontal,30).padding(.top,29).padding(.bottom,27)
                .frame(maxWidth:.infinity,alignment:.top)
        }
    }

    private var sampleCard: some View {
        HStack(alignment:.center,spacing:18) {
            VStack(alignment:.leading,spacing:0) {
                Text("先试跑一个示例").font(.system(size:25,weight:.bold)).foregroundStyle(.white)
                Text("用当前账号，在独立文件夹里修改并校验一份文本。")
                    .font(.system(size:13)).foregroundStyle(.white.opacity(0.83))
                    .lineSpacing(3).fixedSize(horizontal:false,vertical:true).padding(.top,9)
                Group {
                    if store.running, let run=store.current {
                        Button { store.page = .record(run.id) } label: { Label("查看当前任务",systemImage:"arrow.right") }
                    } else if !store.toolsReady && !store.probing {
                        Button(action:openTools) { Label("检查工具连接",systemImage:"wrench.and.screwdriver") }
                    } else {
                        Button { store.example() } label: {
                            Label(store.probing ? "正在检测工具…" : "试跑示例",systemImage:"play.fill")
                        }.disabled(!store.toolsReady)
                    }
                }.buttonStyle(DeskAction(tone:.onDark)).padding(.top,18)
            }.frame(maxWidth:.infinity,alignment:.leading)
            SampleFile().frame(width:194).rotationEffect(.degrees(-3))
                .accessibilityElement(children:.ignore).accessibilityLabel("message.txt 的改动预览，从 DRAFT 改为 READY")
        }
        .padding(.horizontal,25).padding(.vertical,23).frame(maxWidth:.infinity,minHeight:175)
        .background {
            ZStack {
                LinearGradient(colors:[Color(red:0.15,green:0.14,blue:0.29),Color(red:0.22,green:0.21,blue:0.45),
                                      Color(red:0.30,green:0.28,blue:0.54)],startPoint:.leading,endPoint:.trailing)
                Canvas { context,size in
                    for offset in [CGFloat(-8), 11, 30] {
                        var p=Path()
                        p.move(to:CGPoint(x:size.width*0.53,y:size.height+35+offset))
                        p.addQuadCurve(to:CGPoint(x:size.width+12,y:12+offset),control:CGPoint(x:size.width*0.85,y:size.height*0.85+offset))
                        context.stroke(p,with:.color(.white.opacity(0.075)),lineWidth:1)
                    }
                }.allowsHitTesting(false)
            }.clipShape(RoundedRectangle(cornerRadius:17))
        }
    }

    private var projectCard: some View {
        HStack(spacing:13) {
            Image(systemName:"folder.fill").font(.system(size:21,weight:.medium)).foregroundStyle(Ink.blue)
                .frame(width:46,height:46).background(Ink.soft,in:RoundedRectangle(cornerRadius:12))
            VStack(alignment:.leading,spacing:5) {
                Text("用自己的项目").font(.system(size:17,weight:.bold))
                Text("选好文件夹，再写下希望完成的改动。").font(.system(size:12)).foregroundStyle(Ink.sub)
            }
            Spacer(minLength:4)
            Button { store.chooseProject(fresh:true) } label: {
                HStack(spacing:8) { Text("选择文件夹"); Image(systemName:"arrow.right") }
            }.buttonStyle(DeskAction(tone:.secondary)).disabled(store.running)
        }.padding(.horizontal,19).padding(.vertical,17).deskCard()
    }
}

private struct FirstRunGuide: View {
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("一次协作怎样完成").font(.system(size:16,weight:.semibold))
            HStack(alignment:.top,spacing:0) {
                step("A","Gemini 派单","把需求拆成任务和验收条件。",Ink.orange)
                separator
                step("C","Codex 执行","改文件、跑检查，交回结果。",Ink.blue)
                separator
                step("A","Gemini 复核","通过就停止，有遗漏再派一轮。",Ink.orange)
            }.padding(.horizontal,15).padding(.vertical,14).deskCard(12)
        }
    }
    private var separator: some View { Image(systemName:"chevron.right").font(.system(size:9,weight:.semibold)).foregroundStyle(Ink.quiet).padding(.horizontal,5).padding(.top,7) }
    private func step(_ letter:String,_ title:String,_ detail:String,_ color:Color) -> some View {
        VStack(alignment:.leading,spacing:6) {
            HStack(spacing:6) {
                Text(letter).font(.system(size:12,weight:.bold,design:.rounded)).foregroundStyle(color)
                    .frame(width:23,height:23).background(color.opacity(0.10),in:RoundedRectangle(cornerRadius:6)).accessibilityHidden(true)
                Text(title).font(.system(size:12,weight:.semibold))
            }
            Text(detail).font(.system(size:11)).foregroundStyle(Ink.sub).fixedSize(horizontal:false,vertical:true)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
}

private struct SampleFile: View {
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:6) {
                Image(systemName:"doc.plaintext")
                Text("message.txt").font(.system(size:11,weight:.medium,design:.monospaced))
                Spacer()
            }.font(.system(size:11)).foregroundStyle(.white.opacity(0.85)).padding(.horizontal,12).frame(height:29)
            Rectangle().fill(.white.opacity(0.16)).frame(height:1)
            line("改前","DRAFT", color:Color(red:0.99,green:0.69,blue:0.64), add:false)
            line("改后","READY", color:Color(red:0.62,green:0.90,blue:0.79), add:true)
        }.padding(.bottom,5)
            .background(Color(red:0.11,green:0.12,blue:0.23),in:RoundedRectangle(cornerRadius:10))
            .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(.white.opacity(0.27)))
            .shadow(color:.black.opacity(0.17),radius:8,y:5)
    }
    private func line(_ label:String,_ text:String,color:Color,add:Bool)->some View {
        HStack(spacing:8) {
            Text(label).font(.system(size:10)).foregroundStyle(.white.opacity(0.70))
            Image(systemName:add ? "plus" : "minus").font(.system(size:9,weight:.bold))
            Text(text).font(.system(size:15,weight:.semibold,design:.monospaced))
        }.foregroundStyle(color).padding(.horizontal,12).frame(height:30)
    }
}

struct ComposerView: View {
    @ObservedObject var store: RunStore
    let openTools: () -> Void
    @State private var advanced = false
    @FocusState private var editing: Bool
    private var chatName: String {
        guard !store.selectedThread.isEmpty else { return "新建聊天" }
        return store.chats.first(where:{$0.id == store.selectedThread})?.name ?? "继续已有聊天"
    }
    private var promptHelp: String {
        if store.project.isEmpty { return "先选一个项目文件夹。" }
        if store.goal.count > 16000 { return "任务需求需要控制在 16000 字以内。" }
        if store.goal.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty { return "写下需求后即可开始。" }
        return "验收通过或达到轮数上限时自动停止。"
    }

    var body: some View {
        VStack(spacing:0) {
            ScrollView {
                VStack(alignment:.leading,spacing:18) {
                    PageHeading(title:"新建任务",subtitle:"选好项目，告诉 Codex 需要改什么，以及怎样算完成。")
                    VStack(alignment:.leading,spacing:10) {
                        Text("项目文件夹").font(.system(size:14,weight:.semibold))
                        Button { store.chooseProject() } label: {
                            HStack(spacing:10) {
                                Image(systemName:"folder").font(.system(size:17)).foregroundStyle(Ink.blue)
                                VStack(alignment:.leading,spacing:4) {
                                    Text(store.project.isEmpty ? "选择本地文件夹" : URL(fileURLWithPath:store.project).lastPathComponent)
                                        .font(.system(size:13,weight:.semibold)).lineLimit(1)
                                    if !store.project.isEmpty {
                                        Text(store.project).font(.system(size:10)).foregroundStyle(Ink.quiet).lineLimit(1).truncationMode(.middle)
                                    }
                                }
                                Spacer()
                                Text(store.project.isEmpty ? "选择…" : "更换…").font(.system(size:12,weight:.medium)).foregroundStyle(Ink.blue)
                            }.padding(.horizontal,13).frame(minHeight:49).contentShape(Rectangle())
                        }.buttonStyle(.plain).deskCard(10).help(store.project.isEmpty ? "选择项目文件夹" : store.project)
                    }
                    VStack(alignment:.leading,spacing:9) {
                        Text("你希望完成什么？").font(.system(size:16,weight:.semibold))
                        ZStack(alignment:.topLeading) {
                            TextEditor(text:$store.goal).font(.system(size:14)).scrollContentBackground(.hidden)
                                .padding(8).focused($editing).accessibilityLabel("任务需求")
                            if store.goal.isEmpty {
                                Text("例如：给设置页加一个静音开关，切换后播放声音验证。")
                                    .font(.system(size:13)).foregroundStyle(Ink.quiet).padding(.horizontal,14).padding(.vertical,11)
                                    .allowsHitTesting(false)
                            }
                        }.frame(height:126).deskCard(10)
                        .overlay(RoundedRectangle(cornerRadius:10).strokeBorder(editing ? Ink.blue.opacity(0.7) : .clear,lineWidth:1.4)
                            .allowsHitTesting(false))
                    }
                    VStack(alignment:.leading,spacing:0) {
                        Button { advanced.toggle() } label: {
                            HStack(spacing:9) {
                                Image(systemName:"slider.horizontal.3").foregroundStyle(Ink.sub)
                                Text("聊天与轮数").font(.system(size:13,weight:.semibold))
                                Spacer()
                                Text("\(chatName) · 最多 \(store.limit) 轮").font(.system(size:11)).foregroundStyle(Ink.sub)
                                    .lineLimit(1).truncationMode(.middle)
                                Image(systemName:advanced ? "chevron.up" : "chevron.down").font(.caption2).foregroundStyle(Ink.sub)
                            }.padding(.horizontal,13).frame(minHeight:40).contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityLabel("聊天与轮数")
                        if advanced {
                            Divider().padding(.horizontal,13)
                            VStack(alignment:.leading,spacing:10) {
                                HStack {
                                    Text("Codex 聊天").font(.subheadline)
                                    Spacer()
                                    Picker("Codex 聊天",selection:$store.selectedThread) {
                                        Text("新建项目聊天").tag("")
                                        ForEach(store.chats) { Text($0.name).tag($0.id) }
                                        if !store.selectedThread.isEmpty && !store.chats.contains(where:{$0.id==store.selectedThread}) {
                                            Text("已有聊天 · "+store.selectedThread.suffix(8)).tag(store.selectedThread)
                                        }
                                    }.labelsHidden().frame(maxWidth:265,alignment:.trailing).disabled(store.project.isEmpty)
                                    if store.listing { ProgressView().controlSize(.mini) }
                                    else {
                                        Button { store.reloadChats() } label: { Image(systemName:"arrow.clockwise") }
                                            .buttonStyle(.plain).disabled(store.project.isEmpty).accessibilityLabel("刷新聊天")
                                    }
                                }
                                if !store.chatIssue.isEmpty {
                                    Text(store.chatIssue).font(.caption).foregroundStyle(Ink.orange).textSelection(.enabled)
                                }
                                HStack {
                                    Text("最多运行").font(.subheadline)
                                    Spacer()
                                    Stepper(value:$store.limit,in:1...8) { Text("\(store.limit) 轮").monospacedDigit() }
                                        .fixedSize().accessibilityLabel("最多运行轮数")
                                }
                            }.padding(13)
                        }
                    }.deskCard(10)
                }.frame(maxWidth:850).padding(.horizontal,30).padding(.top,29).padding(.bottom,19)
                    .frame(maxWidth:.infinity,alignment:.top)
            }
            Rectangle().fill(Ink.line).frame(height:1)
            HStack(spacing:12) {
                if !store.toolsReady && !store.probing {
                    Button("检查工具连接",action:openTools).buttonStyle(.plain).foregroundStyle(Ink.blue)
                } else {
                    Text(promptHelp).font(.system(size:12)).foregroundStyle(Ink.sub)
                }
                Spacer()
                Button { store.start() } label: { Label("开始协作",systemImage:"play.fill") }
                    .buttonStyle(DeskAction()).keyboardShortcut(.return,modifiers:.command).disabled(!store.canStart)
            }.padding(.horizontal,30).frame(height:63).background(Ink.paper)
        }
        .onAppear { if !store.project.isEmpty { editing = true } }
        .onChange(of:store.project) { path in editing = !path.isEmpty }
    }
}
