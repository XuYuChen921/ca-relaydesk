import AppKit
import SwiftUI

extension RunRecord {
    var projectName: String { URL(fileURLWithPath:project).lastPathComponent }
    var taskName: String {
        let dir = URL(fileURLWithPath:project)
        if dir.deletingLastPathComponent().lastPathComponent == "试用项目" && projectName.hasPrefix("接力试用-") &&
            goal.hasPrefix("把 message.txt 的内容从 DRAFT 改为 READY") { return "示例 · 把 DRAFT 改为 READY" }
        return goal
    }
    var stateColor: Color {
        switch status {
        case "success": return Ink.mint
        case "failed","limit","needsUser": return Ink.orange
        case "running","stopping": return Ink.blue
        default: return Ink.quiet
        }
    }
    var stateIcon: String {
        switch status {
        case "success": return "checkmark.circle.fill"
        case "failed": return "exclamationmark.triangle.fill"
        case "limit","needsUser": return "pause.circle.fill"
        case "running","stopping": return "waveform.path.ecg"
        default: return "stop.circle"
        }
    }
    var activeStage: Int? {
        if status == "success" { return 2 }
        if role == "codex" { return 1 }
        if role == "gemini" {
            let executed = items.contains { $0.round == round && $0.role == "codex" }
            return executed || title.contains("复核") ? 2 : 0
        }
        return nil
    }
}

struct HistoryRow: View {
    let run: RunRecord
    let action: () -> Void
    var body: some View {
        Button(action:action) {
            HStack(spacing:11) {
                Image(systemName:run.stateIcon).font(.system(size:15)).foregroundStyle(run.stateColor)
                    .frame(width:30,height:30).background(run.stateColor.opacity(0.10),in:RoundedRectangle(cornerRadius:8))
                VStack(alignment:.leading,spacing:3) {
                    Text(run.taskName).lineLimit(1).font(.system(size:13,weight:.semibold))
                    Text(run.projectName).lineLimit(1).truncationMode(.middle).font(.system(size:10)).foregroundStyle(Ink.quiet)
                }
                Spacer(minLength:8)
                Text(run.title).foregroundStyle(run.stateColor).font(.system(size:11,weight:.medium)).lineLimit(1)
                Text(run.date,format:.dateTime.month().day().hour().minute()).font(.system(size:10)).foregroundStyle(Ink.quiet)
                Image(systemName:"chevron.right").foregroundStyle(Ink.quiet).font(.caption2)
            }.padding(.horizontal,13).padding(.vertical,10).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
}

struct HistoryScreen: View {
    @ObservedObject var store: RunStore
    var body: some View {
        ScrollView {
            VStack(alignment:.leading,spacing:21) {
                PageHeading(title:"运行记录",subtitle:"打开一项任务，查看文件改动、执行命令和验收结论。")
                if store.history.isEmpty {
                    VStack(spacing:11) {
                        Image(systemName:"clock.arrow.circlepath").foregroundStyle(Ink.blue).font(.system(size:29))
                        Text("还没有运行记录").font(.headline)
                        Button("返回首页") { store.page = .home }.buttonStyle(DeskAction(tone:.secondary))
                    }.frame(maxWidth:.infinity).padding(.vertical,36).deskCard()
                } else {
                    VStack(spacing:0) {
                        ForEach(store.history) { run in
                            HistoryRow(run:run) { store.selectHistory(run) }
                            if run.id != store.history.last?.id { Divider().padding(.horizontal,14) }
                        }
                    }.deskCard()
                }
            }.frame(maxWidth:900).padding(.horizontal,30).padding(.vertical,29)
                .frame(maxWidth:.infinity,alignment:.top)
        }
    }
}

struct ResultScreen: View {
    @ObservedObject var store: RunStore
    let run: RunRecord
    let openTools: () -> Void
    @State private var fullText = false
    @State private var fullGoal = false
    private var isActive: Bool { store.running && store.current?.id == run.id }
    private var inFlight: Bool { run.status == "running" || run.status == "stopping" }
    private var rounds: [Int] { Array(Set(run.items.map(\.round))).sorted(by:>) }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                VStack(alignment:.leading,spacing:6) {
                    Text(inFlight ? "任务进度" : "任务结果").font(.system(size:27,weight:.bold)).accessibilityAddTraits(.isHeader)
                    Button { store.showFolder(run.project) } label: {
                        HStack(spacing:6) {
                            Image(systemName:"folder")
                            Text(run.projectName).lineLimit(1).truncationMode(.middle)
                            Text("打开文件夹").foregroundStyle(Ink.blue)
                        }.font(.system(size:12)).foregroundStyle(Ink.sub)
                    }.buttonStyle(.plain).help("打开项目文件夹")
                }
                Spacer(minLength:3)
                if isActive {
                    Button { store.stop() } label: { Label(store.stopping ? "正在停止…" : "停止任务",systemImage:"stop.fill") }
                        .buttonStyle(DeskAction(tone:.stop)).disabled(store.stopping || !inFlight)
                } else if !store.running {
                    Button { store.continueFrom(run) } label: {
                        Label(run.status == "success" && !run.thread.isEmpty ? "继续这个聊天" : "编辑后继续",systemImage:"arrow.turn.down.right")
                    }.buttonStyle(DeskAction(tone:.secondary))
                }
                Menu {
                    Button("打开项目文件夹") { store.showFolder(run.project) }
                    if !run.thread.isEmpty { Button("复制 Codex 聊天 ID") { store.copy(run.thread) } }
                    Button("复制运行记录") {
                        store.copy(([run.goal,run.title,run.detail]+run.items.map{$0.title+"\n"+$0.body}).joined(separator:"\n\n"))
                    }
                } label: { Image(systemName:"ellipsis.circle").font(.system(size:19)) }
                    .menuStyle(.borderlessButton).fixedSize().accessibilityLabel("更多运行操作")
            }.padding(.horizontal,28).padding(.top,23).padding(.bottom,16)
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    VStack(alignment:.leading,spacing:14) {
                        HStack(spacing:10) {
                            if isActive && inFlight { ProgressView().controlSize(.small) }
                            else { Image(systemName:run.stateIcon).font(.system(size:19)).foregroundStyle(run.stateColor) }
                            Text(run.title).font(.system(size:18,weight:.bold))
                            Spacer()
                            if run.round > 0 {
                                Text("第 \(run.round) / \(run.limit) 轮").font(.system(size:11,weight:.medium)).foregroundStyle(Ink.sub)
                            }
                        }
                        Text(run.taskName).font(.system(size:13)).foregroundStyle(Ink.sub)
                            .lineLimit(fullGoal ? nil : 3).textSelection(.enabled)
                        if run.taskName.count > 90 || run.taskName.components(separatedBy:"\n").count > 3 {
                            Button(fullGoal ? "收起需求" : "查看完整需求") { fullGoal.toggle() }
                                .buttonStyle(.plain).font(.caption).foregroundStyle(Ink.blue)
                        }
                        Rectangle().fill(Ink.line).frame(height:1)
                        StageStrip(run:run)
                        if isActive && inFlight && !store.activity.isEmpty {
                            Text(store.activity).font(.system(size:11)).foregroundStyle(Ink.blue)
                        }
                        if !run.detail.isEmpty {
                            VStack(alignment:.leading,spacing:6) {
                                Text(markdown(run.detail)).font(.system(size:12)).foregroundStyle(Ink.sub)
                                    .lineSpacing(2).lineLimit(fullText ? nil : 3).textSelection(.enabled)
                                if run.detail.count > 85 {
                                    Button(fullText ? "收起结论" : "展开结论") { fullText.toggle() }
                                        .buttonStyle(.plain).font(.caption).foregroundStyle(Ink.blue)
                                }
                                if run.status == "failed" { Button("查看工具连接",action:openTools).buttonStyle(.plain).foregroundStyle(Ink.blue) }
                            }
                        }
                    }.padding(17).deskCard()
                    if let note = run.items.last(where:{$0.role=="evidence" && $0.title=="文件改动"}) {
                        ChangePreview(note:note).id(note.id)
                    }
                    if !rounds.isEmpty {
                        VStack(alignment:.leading,spacing:8) {
                            Text("逐轮记录").font(.system(size:16,weight:.semibold))
                            ForEach(rounds,id:\.self) { n in
                                RoundSection(number:n, notes:run.items.filter{$0.round==n}, initiallyOpen:n == rounds.first)
                            }
                        }
                    }
                }.frame(maxWidth:900).padding(.horizontal,28).padding(.bottom,23).frame(maxWidth:.infinity,alignment:.top)
            }
        }
    }
}

private struct StageStrip: View {
    let run: RunRecord
    var body: some View {
        HStack(spacing:9) {
            stage(0,"Gemini","派发任务")
            connector(0)
            stage(1,"Codex","执行修改")
            connector(1)
            stage(2,"Gemini","复核结果")
        }
        .accessibilityElement(children:.contain)
    }
    private func connector(_ n:Int) -> some View {
        Rectangle().fill((run.activeStage ?? -1) > n ? Ink.blue.opacity(0.43) : Ink.line)
            .frame(maxWidth:.infinity).frame(height:1).accessibilityHidden(true)
    }
    private func stage(_ n:Int,_ name:String,_ action:String)->some View {
        let idx = run.activeStage ?? -1
        let done = n < idx || run.status=="success"
        let active = n == idx && !done
        let shade = done ? Ink.mint : active ? run.stateColor : Ink.quiet
        let icon = done ? "checkmark" : active ? (run.status=="running" ? "play.fill" : "pause.fill") : "circle"
        return HStack(spacing:6) {
            Image(systemName:icon).font(.system(size:9,weight:.bold)).foregroundStyle(shade)
                .frame(width:21,height:21).background(shade.opacity(0.11),in:Circle())
            VStack(alignment:.leading,spacing:2) {
                Text(action).font(.system(size:12,weight:.semibold)).foregroundStyle(done || active ? Ink.fg : Ink.quiet)
                Text(name).font(.system(size:10)).foregroundStyle(Ink.quiet)
            }
        }.fixedSize().accessibilityElement(children:.ignore)
            .accessibilityLabel(name+" "+action+"，"+(done ? "已完成" : active ? run.title : "待执行"))
    }
}

private struct ChangePreview: View {
    let note: RecordItem
    @State private var expanded = false
    private var lines: [String] { note.body.components(separatedBy:"\n") }
    private var preview: [String] {
        let content = lines
        guard let start=content.firstIndex(where:{$0.hasPrefix("@@")}) else { return Array(content.prefix(5)) }
        var end=start+1
        while end<content.count && end<=start+6 {
            let line=content[end]
            if line.hasPrefix("@@") || line.hasPrefix("diff --git ") || line.hasPrefix("变更  ") || line.hasPrefix("新增  ") || line.hasPrefix("删除  ") { break }
            end+=1
        }
        return Array(content[(start+1)..<end])
    }
    var body: some View {
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label("文件改动",systemImage:"doc.text").font(.system(size:15,weight:.semibold))
                Spacer()
                Text("第 \(note.round) 轮").font(.caption).foregroundStyle(Ink.quiet)
                Button(expanded ? "收起" : "展开全部") { expanded.toggle() }
                    .buttonStyle(.plain).font(.caption).foregroundStyle(Ink.blue)
            }
            if expanded {
                ScrollView(.horizontal) {
                    Text(verbatim:note.body).font(.system(size:11,design:.monospaced)).textSelection(.enabled).padding(10)
                }.frame(maxWidth:.infinity,alignment:.leading)
                    .background(Ink.page,in:RoundedRectangle(cornerRadius:8))
            } else {
                VStack(alignment:.leading,spacing:0) {
                    if lines.firstIndex(where:{$0.hasPrefix("@@")}) != nil, let name=lines.first, !name.isEmpty {
                        Text(verbatim:name).font(.system(size:11,weight:.medium,design:.monospaced)).foregroundStyle(Ink.sub)
                            .lineLimit(1).truncationMode(.middle).padding(.horizontal,10).padding(.vertical,6)
                    }
                    ForEach(Array(preview.enumerated()),id:\.offset) { _,line in
                        if !line.isEmpty {
                            let tone = line.hasPrefix("+") ? Ink.mint : line.hasPrefix("-") ? Ink.orange : Ink.sub
                            Text(verbatim:line).font(.system(size:11,design:.monospaced)).foregroundStyle(tone)
                                .lineLimit(1).padding(.horizontal,10).padding(.vertical,3).frame(maxWidth:.infinity,alignment:.leading)
                                .background(line.hasPrefix("+") || line.hasPrefix("-") ? tone.opacity(0.08) : .clear)
                        }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(.vertical,3).background(Ink.page,in:RoundedRectangle(cornerRadius:8))
            }
        }.padding(14).deskCard()
    }
}

private struct RoundSection: View {
    let number: Int
    let notes: [RecordItem]
    @State private var expanded: Bool
    init(number:Int, notes:[RecordItem], initiallyOpen:Bool) {
        self.number=number; self.notes=notes
        _expanded=State(initialValue:initiallyOpen)
    }
    var body: some View {
        VStack(alignment:.leading,spacing:0) {
            Button { expanded.toggle() } label: {
                HStack {
                    Text("第 \(number) 轮").font(.system(size:13,weight:.semibold))
                    Text("\(notes.count) 条记录").font(.system(size:11)).foregroundStyle(Ink.quiet)
                    Spacer()
                    Image(systemName:expanded ? "chevron.up":"chevron.down").font(.caption2).foregroundStyle(Ink.quiet)
                }.padding(.horizontal,13).frame(minHeight:36).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if expanded {
                ForEach(notes) { note in
                    Divider().padding(.horizontal,13)
                    NoteDisclosure(note:note)
                }
            }
        }.deskCard(11)
    }
}

private struct NoteDisclosure: View {
    let note: RecordItem
    @State private var open=false
    var body: some View {
        let role = note.role=="gemini" ? "Gemini" : note.role=="codex" ? "Codex" : "本机"
        return VStack(alignment:.leading,spacing:0) {
            Button { open.toggle() } label: {
                HStack(spacing:8) {
                    Text(role).font(.system(size:10,weight:.semibold)).foregroundStyle(note.role=="gemini" ? Ink.orange : note.role=="codex" ? Ink.blue : Ink.sub)
                        .frame(width:45,alignment:.leading)
                    Text(note.title).font(.system(size:12,weight:.medium))
                    Spacer()
                    Image(systemName:open ? "minus" : "plus").font(.system(size:9)).foregroundStyle(Ink.quiet)
                }.padding(.horizontal,13).frame(height:33).contentShape(Rectangle())
            }.buttonStyle(.plain)
            if open {
                Text(note.role=="evidence" ? AttributedString(note.body) : markdown(note.body))
                    .font(note.role=="evidence" ? .system(size:11,design:.monospaced) : .system(size:12))
                    .lineSpacing(3).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    .padding(.horizontal,13).padding(.bottom,11)
            }
        }
    }
}

private func markdown(_ text:String)->AttributedString {
    (try? AttributedString(markdown:text,options:.init(interpretedSyntax:.inlineOnlyPreservingWhitespace))) ?? AttributedString(text)
}
