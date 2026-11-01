import SwiftUI
import AppKit
import Foundation
import Darwin

struct Target: Identifiable {
    let id: String
    let name: String
    let relative: String
    let bundles: [String]
    var viewOnly = false
    var managedUV = false
    var processMarker: String? = nil
    var bytes: Int64 = 0
    var count: Int = 0
    var unreadable = false
    var identity: Identity?
}
struct Identity: Equatable { let device: UInt64; let inode: UInt64 }
func identity(_ url: URL) -> Identity? {
    var s = stat()
    guard lstat(url.path, &s) == 0, (s.st_mode & S_IFMT) == S_IFDIR else { return nil }
    return Identity(device: UInt64(s.st_dev), inode: UInt64(s.st_ino))
}
let catalog: [Target] = [
    Target(id:"safari", name:"Safari", relative:"Library/Caches/com.apple.Safari", bundles:["com.apple.Safari"]),
        Target(id:"firefox", name:"Firefox", relative:"Library/Caches/Firefox", bundles:["org.mozilla.firefox"]),
    Target(id:"vscode", name:"Visual Studio Code · 系统缓存", relative:"Library/Caches/com.microsoft.VSCode", bundles:["com.microsoft.VSCode"]),
    Target(id:"vscode-cache", name:"Visual Studio Code · Cache", relative:"Library/Application Support/Code/Cache", bundles:["com.microsoft.VSCode"]),
    Target(id:"vscode-code", name:"Visual Studio Code · Code Cache", relative:"Library/Application Support/Code/Code Cache", bundles:["com.microsoft.VSCode"]),
    Target(id:"vscode-gpu", name:"Visual Studio Code · GPUCache", relative:"Library/Application Support/Code/GPUCache", bundles:["com.microsoft.VSCode"]),
    Target(id:"slack", name:"Slack", relative:"Library/Caches/com.tinyspeck.slackmacgap", bundles:["com.tinyspeck.slackmacgap"]),
    Target(id:"zoom", name:"Zoom", relative:"Library/Caches/us.zoom.xos", bundles:["us.zoom.xos"]),
    Target(id:"spotify", name:"Spotify", relative:"Library/Caches/com.spotify.client", bundles:["com.spotify.client"])
]
func checkedURL(root: URL, relative: String) -> URL? {
    let pieces = relative.split(separator:"/").map(String.init)
    guard !pieces.isEmpty, pieces.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return nil }
    var u = root
    for part in pieces { u.appendPathComponent(part, isDirectory:true); if identity(u) == nil { return nil } }
    return u
}
func discoverTargets(root: URL) -> [Target] {
    var items = catalog
    let browsers = [("Google Chrome", "Library/Caches/Google/Chrome", "com.google.Chrome"), ("Microsoft Edge", "Library/Caches/Microsoft Edge", "com.microsoft.edgemac"), ("Brave", "Library/Caches/BraveSoftware/Brave-Browser", "com.brave.Browser"), ("Chromium", "Library/Caches/Chromium", "org.chromium.Chromium")]
    for (name, base, bundle) in browsers {
        guard let u = checkedURL(root:root, relative:base), let profiles = try? FileManager.default.contentsOfDirectory(atPath:u.path) else { continue }
        for profile in profiles.sorted() {
            let valid = profile == "Default" || (profile.hasPrefix("Profile ") && !profile.dropFirst(8).isEmpty && profile.dropFirst(8).allSatisfy(\.isNumber))
            guard valid else { continue }
            for leaf in ["Cache", "Code Cache", "GPUCache"] {
                let relative = "\(base)/\(profile)/\(leaf)"
                guard checkedURL(root:root,relative:relative) != nil else { continue }
                items.append(Target(id:relative,name:"\(name) · \(profile) · \(leaf)",relative:relative,bundles:[bundle]))
            }
        }
    }
    // Application-specific cache leaves only. Profile databases and state stay out.
    let electronApps = [
        ("Claude", "com.anthropic.claudefordesktop", "/Claude.app/Contents/"),
        ("Obsidian", "md.obsidian", "/Obsidian.app/Contents/"),
        ("Cursor", "com.todesktop.230313mzl4w4u92", "/Cursor.app/Contents/"),
        ("GitHub Desktop", "com.github.GitHubClient", "/GitHub Desktop.app/Contents/"),
        ("Slack", "com.tinyspeck.slackmacgap", "/Slack.app/Contents/"),
        ("Discord", "com.hnc.Discord", "/Discord.app/Contents/"),
        ("Notion", "notion.id", "/Notion.app/Contents/"),
        ("Figma", "com.figma.Desktop", "/Figma.app/Contents/")
    ]
    for (name,bundle,marker) in electronApps {
        for leaf in ["Cache", "Code Cache", "GPUCache"] {
            let relative="Library/Application Support/\(name)/\(leaf)"
            items.append(Target(id:relative,name:"\(name) · \(leaf)",relative:relative,bundles:[bundle],processMarker:marker))
        }
    }
    let inspect = [
        ("npm 缓存", ".npm/_cacache"), ("pip 缓存", "Library/Caches/pip"),
        ("Homebrew 缓存", "Library/Caches/Homebrew"), ("Go 构建缓存", "Library/Caches/go-build"),
        ("Xcode 派生数据", "Library/Developer/Xcode/DerivedData"),
        ("模拟器数据", "Library/Developer/CoreSimulator"), ("下载文件", "Downloads"),
        ("pnpm 共享存储", "Library/pnpm/store"), ("uv 旧位置", "Library/Caches/uv"),
        ("Yarn 缓存", "Library/Caches/Yarn"), ("Yarn 缓存", ".cache/yarn"),
        ("pnpm 共享存储", ".local/share/pnpm/store")
    ]
    for (name, relative) in inspect { items.append(Target(id: "inspect-" + relative, name:name, relative:relative, bundles:[], viewOnly:true)) }
    items.append(Target(id:"uv-managed", name:"uv 缓存 · 精简", relative:".cache/uv", bundles:[], managedUV:true))
    // Unknown caches are inventory only; never automatically grant deletion authority.
    func addUnknown(_ relative: String, label: String) {
        guard checkedURL(root:root, relative:relative) != nil else { return }
        guard !items.contains(where: { $0.relative == relative || $0.relative.hasPrefix(relative + "/") || relative.hasPrefix($0.relative + "/") }) else { return }
        items.append(Target(id:"discovered-" + relative, name:label, relative:relative, bundles:[], viewOnly:true))
    }
    let fm=FileManager.default
    for base in ["Library/Caches", ".cache"] {
        guard let dir=checkedURL(root:root,relative:base), let names=try? fm.contentsOfDirectory(atPath:dir.path) else { continue }
        for name in names.sorted() { addUnknown(base + "/" + name,label:"其他缓存 · " + name) }
    }
    let containerBase="Library/Containers"
    if let dir=checkedURL(root:root,relative:containerBase), let names=try? fm.contentsOfDirectory(atPath:dir.path) {
        for name in names.sorted() { addUnknown(containerBase + "/" + name + "/Data/Library/Caches",label:"沙盒应用缓存 · " + name) }
    }
    let appBase="Library/Application Support"
    if let dir=checkedURL(root:root,relative:appBase), let names=try? fm.contentsOfDirectory(atPath:dir.path) {
        for name in names.sorted() {
            for leaf in ["Cache", "Code Cache", "GPUCache"] { addUnknown(appBase + "/" + name + "/" + leaf,label:name + " · " + leaf) }
        }
    }
    return items
}
final class ScanControl: @unchecked Sendable {
    private let lock=NSLock(); private var stopped=false
    func stop() { lock.lock(); stopped=true; lock.unlock() }
    var isStopped: Bool { lock.lock(); defer { lock.unlock() }; return stopped }
}
func measure(_ url: URL, control: ScanControl? = nil) -> (Int64, Int, Bool) {
    let fm = FileManager.default
    var failed = false, total: Int64 = 0, count = 0
    guard let e = fm.enumerator(at:url, includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileAllocatedSizeKey,.fileSizeKey], options:[], errorHandler:{ _,_ in failed = true; return true }) else { return (0,0,true) }
    let deadline=Date().addingTimeInterval(5)
    var visited=0
    for case let u as URL in e {
        visited += 1
        if control?.isStopped == true || visited > 100_000 || Date() > deadline { failed=true; break }
        do { let v = try u.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileAllocatedSizeKey,.fileSizeKey]); if v.isSymbolicLink == true { e.skipDescendants(); continue }; if v.isRegularFile == true { total += Int64(v.fileAllocatedSize ?? v.fileSize ?? 0); count += 1 } } catch { failed = true }
    }
    return (total,count,failed)
}
func moveCacheChildren(root: URL, target: Target, move: (URL) throws -> Void) -> (Int, Int) {
    guard let u = checkedURL(root: root, relative: target.relative), identity(u) == target.identity, !target.unreadable else { return (0, 1) }
    guard let children = try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: [.isSymbolicLinkKey], options: []) else { return (0, 1) }
    var moved = 0, skipped = 0
    for child in children {
        do { let info = try child.resourceValues(forKeys: [.isSymbolicLinkKey]); if info.isSymbolicLink == true { skipped += 1; continue }; try move(child); moved += 1 } catch { skipped += 1 }
    }
    return (moved, skipped)
}
func relatedProcessRunning(marker: String) -> Bool? {
    let p=Process();p.executableURL=URL(fileURLWithPath:"/bin/ps");p.arguments=["-A", "-o", "command="]
    let pipe=Pipe();p.standardOutput=pipe
    guard let null=FileHandle(forWritingAtPath:"/dev/null") else { return nil }
    p.standardError=null
    do {
        try p.run(); let output=pipe.fileHandleForReading.readDataToEndOfFile();p.waitUntilExit();try? null.close()
        guard p.terminationStatus == 0, let text=String(data:output,encoding:.utf8) else { return nil }
        return text.split(separator:"\n").contains { $0.contains(marker) }
    } catch { try? null.close();return nil }
}
func cleanUV(root: URL, target: Target, executable: URL) -> String? {
    guard let directory = checkedURL(root:root, relative:target.relative), identity(directory) == target.identity, !target.unreadable else { return "目录变化或读取不完整" }
    guard FileManager.default.isExecutableFile(atPath:executable.path) else { return "未找到 uv 工具" }
    let p=Process(); p.executableURL=executable
    p.arguments=["cache", "prune", "--cache-dir", directory.path, "--no-config", "--offline"]
    var env=ProcessInfo.processInfo.environment; env["UV_LOCK_TIMEOUT"]="5"; p.environment=env
    p.currentDirectoryURL=root
    let null=FileHandle(forWritingAtPath:"/dev/null"); p.standardOutput=null; p.standardError=null
    do { try p.run(); p.waitUntilExit(); try? null?.close(); return p.terminationStatus == 0 ? nil : "uv 清理失败或缓存正被使用" }
    catch { try? null?.close(); return "无法启动 uv" }
}
func bytes(_ n: Int64) -> String { n == 0 ? "0 B" : ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }
struct DiskEntry: Identifiable { let id: String; let name: String; let size: Int64; let path: String }
func parseDiskOutput(_ content: String, root: String) -> [DiskEntry] {
    content.split(separator:"\n").compactMap { line in
        let parts = line.split(separator:"\t", maxSplits:1, omittingEmptySubsequences:false)
        guard parts.count == 2, let kb=Int64(parts[0].trimmingCharacters(in:.whitespaces)), kb >= 0, kb <= Int64.max / 1024 else { return nil }
        let path=String(parts[1]); guard path != root, path.hasPrefix(root == "/" ? "/" : root + "/") else { return nil }
        let relative=String(path.dropFirst(root == "/" ? 1 : root.count + 1)); guard !relative.isEmpty, !relative.contains("/") else { return nil }
        return DiskEntry(id:path,name:relative,size:kb * 1024,path:path)
    }.sorted { $0.size > $1.size }
}
@MainActor final class Model: ObservableObject {
    @Published var rows:[Target] = []
    @Published var selected:Set<String> = []
    @Published var busy = false
    private var scanControl: ScanControl?
    @Published var message = "扫描已知及发现的缓存目录，未知项目仅查看。"
    @Published var force = false
    @Published var diskBusy = false
    @Published var diskEntries: [DiskEntry] = []
    @Published var diskMessage = "扫描本机数据卷，结果只用于查看。"
    @Published var diskPath = "/System/Volumes/Data"
    @Published var showDisk = false
    private var diskProcess: Process?
    @Published var confirm = false
    @Published var permanent = false
    private let root = FileManager.default.homeDirectoryForCurrentUser
    var total:Int64 { rows.reduce(0) { $0 + (selected.contains($1.id) ? $1.bytes : 0) } }
    func running(_ t:Target) -> [NSRunningApplication] { NSWorkspace.shared.runningApplications.filter { a in guard let id=a.bundleIdentifier else { return false }; return t.bundles.contains(id) && a.processIdentifier != ProcessInfo.processInfo.processIdentifier } }
    func scan(completionMessage: String? = nil) {
        guard !busy else {return}; busy=true; selected=[]; message="正在检查缓存目录…"
        let home=root; let control=ScanControl(); scanControl=control
        DispatchQueue.global(qos:.userInitiated).async {
            let candidates=discoverTargets(root:home)
            var found:[Target]=[]
            for (index,item) in candidates.enumerated() {
                if control.isStopped { break }
                var t=item
                if let u=checkedURL(root:home,relative:t.relative), let ident=identity(u) {
                    let (b,c,f)=measure(u,control:control); t.bytes=b;t.count=c;t.unreadable=f;t.identity=ident
                    if b>0 || f { found.append(t) }
                }
                let current=found
                DispatchQueue.main.async { self.rows=current; self.message="正在扫描 \(index + 1) / \(candidates.count)…" }
            }
            let final=found
            DispatchQueue.main.async { self.rows=final; self.busy=false; self.scanControl=nil; self.message=(completionMessage.map { $0 + " " } ?? "") + (control.isStopped ? "扫描已停止；仅显示部分结果。" : final.isEmpty ? "未发现可列出的缓存。" : "共找到 \(final.count) 项。扫描不完整的项目仅显示已读到的占用。") }
        }
    }
    func openOriginal() {
        let url=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Applications/轻理 Mac 原版.app")
        guard FileManager.default.fileExists(atPath:url.path) else { message="未找到原版备份：请检查应用程序文件夹。"; return }
        NSWorkspace.shared.openApplication(at:url, configuration:NSWorkspace.OpenConfiguration()) { _, error in
            if let error=error { DispatchQueue.main.async { self.message="无法打开原版：\(error.localizedDescription)" } }
        }
    }
    func stopScan() { scanControl?.stop(); message="正在停止扫描…" }
    func stopDisk() { if let p=diskProcess, p.isRunning { p.terminate(); diskMessage="已请求停止，正在整理部分结果…" } }
    func scanDisk(path:String? = nil) {
        guard !diskBusy else { return }
        if let path = path { diskPath=path }
        diskBusy=true; diskEntries=[]; diskMessage="正在扫描：\(diskPath)"; showDisk=true
        let source=diskPath; let out=FileManager.default.temporaryDirectory.appendingPathComponent("mactidy-disk-\(UUID().uuidString)")
        FileManager.default.createFile(atPath:out.path,contents:nil,attributes:[.posixPermissions:0o600])
        guard let file=try? FileHandle(forWritingTo:out), let null=FileHandle(forWritingAtPath:"/dev/null") else { diskBusy=false;diskMessage="无法建立扫描输出。";return }
        let p=Process();p.executableURL=URL(fileURLWithPath:"/usr/bin/du");p.arguments=["-x","-k","-d","1",source];p.standardOutput=file;p.standardError=null
        do { try p.run() } catch { diskBusy=false;diskMessage="无法启动扫描：\(error.localizedDescription)";try? file.close();try? null.close();try? FileManager.default.removeItem(at:out);return }
        diskProcess=p
        DispatchQueue.global(qos:.utility).async {
            let deadline=Date().addingTimeInterval(120)
            while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval:0.2) }
            let timedOut=p.isRunning; if timedOut { p.terminate() }
            p.waitUntilExit();try? file.close();try? null.close()
            let contents=(try? String(contentsOf:out,encoding:.utf8)) ?? ""; try? FileManager.default.removeItem(at:out)
            let entries=parseDiskOutput(contents,root:source);let status=p.terminationStatus
            DispatchQueue.main.async { self.diskEntries=entries;self.diskProcess=nil;self.diskBusy=false;self.diskMessage = status == 0 && !timedOut ? "扫描完成。结果仅显示本卷可读取的数据。" : "扫描未完整：可能因权限不足、停止或超时；仅显示已返回的结果。" }
        }
    }
    func chooseDiskFolder() {
        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false;panel.allowsMultipleSelection=false;panel.prompt="扫描"
        if panel.runModal() == .OK, let u=panel.url { scanDisk(path:u.path) }
    }
    func clean() {
        guard !busy else{return}; let targets=rows.filter{selected.contains($0.id) && !$0.viewOnly}; guard !targets.isEmpty else{return}
        busy=true; message="正在处理所选缓存…"
        Task { @MainActor in
            var notes:[String]=[]; var moved=0; var skipped=0
            for t in targets {
                if t.managedUV {
                    let home=root
                    let exe=URL(fileURLWithPath:"/opt/homebrew/bin/uv")
                    let failure=await Task.detached(priority:.utility) { cleanUV(root:home,target:t,executable:exe) }.value
                    if let failure=failure { skipped += 1; notes.append("\(t.name)：\(failure)") } else { notes.append("uv 缓存已由 uv 精简（永久删除）") }
                    continue
                }
                var apps=running(t)
                if !apps.isEmpty && !force { skipped += 1; notes.append("\(t.name)：应用仍在运行"); continue }
                if !apps.isEmpty {
                    for app in apps { _ = app.terminate() }
                    try? await Task.sleep(nanoseconds: 2_000_000_000)
                    apps=running(t)
                    for app in apps { _ = app.forceTerminate() }
                    if !apps.isEmpty { try? await Task.sleep(nanoseconds: 1_000_000_000) }
                    if !running(t).isEmpty { skipped += 1; notes.append("\(t.name)：应用未能退出"); continue }
                }
                if let marker=t.processMarker {
                    let state=await Task.detached(priority:.utility) { relatedProcessRunning(marker:marker) }.value
                    guard state == false else { skipped += 1; notes.append("\(t.name)：关联进程仍在运行或无法检查"); continue }
                }
                let (done, refused) = moveCacheChildren(root:root,target:t) { child in if self.permanent { try FileManager.default.removeItem(at:child) } else { var result:NSURL?; try FileManager.default.trashItem(at:child,resultingItemURL:&result) } }
                moved += done; skipped += refused
                if refused > 0 { notes.append("\(t.name)：部分项目被跳过或处理失败") }
            }
            busy=false; selected=[]; message=(permanent ? "已永久清理 \(moved) 项" : "已移入废纸篓 \(moved) 项") + (skipped > 0 ? "；跳过 \(skipped) 项。" : "。") + (notes.isEmpty ? "" : " " + Array(Set(notes)).sorted().joined(separator:"；"));
            let result=message
            scan(completionMessage:result)
        }
    }
}
struct MainView:View {
    @StateObject var model=Model()
    var body:some View {
        VStack(alignment:.leading,spacing:0) {
            HStack(spacing:12) { Image(systemName:"sparkles.rectangle.stack.fill").font(.system(size:23)).foregroundStyle(.teal); VStack(alignment:.leading,spacing:2) { Text("轻理 Mac").font(.system(size:20,weight:.semibold)); Text("缓存清理").font(.system(size:12)).foregroundStyle(.secondary) }; Spacer(); Button("开发缓存 · 原版") { model.openOriginal() }.help("打开原版轻理 Mac，在开发缓存中处理 pnpm、uv 和 Yarn"); Button("磁盘去向") { model.showDisk=true }; if model.busy { Button("停止扫描") { model.stopScan() } } else { Button { model.scan() } label:{ Label("扫描占用",systemImage:"arrow.clockwise") } } }
                .padding(.horizontal,28).padding(.vertical,22)
            Divider()
            VStack(alignment:.leading,spacing:16) {
                HStack(alignment:.firstTextBaseline) { VStack(alignment:.leading,spacing:6){ Text("清理缓存，释放空间").font(.system(size:25,weight:.semibold)); Text("扫描已知缓存，可选择移入废纸篓或直接释放空间。").font(.system(size:13)).foregroundStyle(.secondary) }; Spacer() }
                HStack { Toggle(isOn:Binding(get:{!model.rows.filter { !$0.viewOnly && !$0.unreadable }.isEmpty && model.selected.count==model.rows.filter { !$0.viewOnly && !$0.unreadable }.count},set:{ model.selected = $0 ? Set(model.rows.filter { !$0.viewOnly && !$0.unreadable }.map(\.id)) : [] })) { Text("全选").fontWeight(.medium) }.toggleStyle(.checkbox).disabled(model.busy || model.rows.isEmpty); Spacer(); Text("已选 \(model.selected.count) 项 · \(bytes(model.total))").monospacedDigit().foregroundStyle(.secondary).font(.system(size:13)) }
                Divider()
                if model.rows.isEmpty { Spacer(); VStack(spacing:10){ Image(systemName:model.busy ? "hourglass" : "magnifyingglass").font(.system(size:28)).foregroundStyle(.secondary); Text(model.busy ? "正在扫描" : "点击右上角扫描占用").font(.system(size:14,weight:.medium)); Text("结果会显示在这里").font(.system(size:12)).foregroundStyle(.secondary) }.frame(maxWidth:.infinity); Spacer() }
                else { ScrollView { LazyVStack(spacing:0) { ForEach(model.rows) { row in HStack(spacing:14) { Toggle("",isOn:Binding(get:{model.selected.contains(row.id)},set:{v in if v { model.selected.insert(row.id) } else { model.selected.remove(row.id) }})).labelsHidden().accessibilityLabel("选择\(row.name)").toggleStyle(.checkbox).disabled(row.viewOnly || row.unreadable); Image(systemName:"app.dashed").foregroundStyle(.teal).font(.system(size:17)).frame(width:22); VStack(alignment:.leading,spacing:3){ Text(row.name).font(.system(size:14,weight:.medium)); Text(row.viewOnly ? (row.unreadable ? "仅查看 · 扫描不完整" : "仅查看 · 暂不支持清理") : (row.managedUV ? "uv 工具精简 · 永久删除" : (row.unreadable ? "读取不完整，将跳过" : (model.running(row).isEmpty ? "缓存 · \(row.count) 个文件" : "应用运行中 · \(row.count) 个文件")))).font(.system(size:12)).foregroundStyle(.secondary) }; Spacer(); Text(bytes(row.bytes)).font(.system(size:14,weight:.medium)).monospacedDigit() }.padding(.vertical,13); Divider() } } }.disabled(model.busy) }
                Text(model.message).font(.system(size:12)).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                HStack { Toggle("退出关联应用后清理",isOn:$model.force).toggleStyle(.checkbox).disabled(model.busy); Toggle("直接释放空间",isOn:$model.permanent).toggleStyle(.checkbox).disabled(model.busy); Spacer(); Button("清理所选") { model.confirm=true }.keyboardShortcut(.defaultAction).disabled(model.selected.isEmpty || model.busy) }
                if model.force { Text("应用未正常退出时将强制结束，未保存的内容可能丢失。无法退出的项目会跳过。 ").font(.system(size:11)).foregroundStyle(.secondary) }
            }.padding(28)
        }.frame(minWidth:640,minHeight:510).background(Color(nsColor:.windowBackgroundColor))
        .sheet(isPresented:$model.showDisk) { DiskView(model:model) }
        .alert("清理所选缓存？",isPresented:$model.confirm) { Button("取消",role:.cancel){}; Button(model.permanent ? "永久清理" : "移入废纸篓",role:.destructive){model.clean()} } message:{ Text((model.selected.contains("uv-managed") ? "uv 将永久精简缓存，可能需要重建由 uv 管理的集中式环境；" : "") + (model.force ? "将尝试退出关联应用，必要时强制结束，未保存内容可能丢失。" : "运行中的应用会跳过。") + (model.permanent ? "所选缓存将永久删除，无法从废纸篓恢复。" : "所选缓存移入废纸篓。")) }
    }
}
struct DiskView: View {
    @ObservedObject var model: Model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment:.leading,spacing:16) {
            HStack { Text("磁盘去向").font(.system(size:22,weight:.semibold)); Spacer(); Button("关闭") { dismiss() } }
            Text("\(model.diskPath)").font(.system(size:12)).foregroundStyle(.secondary).lineLimit(2).textSelection(.enabled)
            HStack { Button("扫描本机数据卷") { model.scanDisk(path:"/System/Volumes/Data") }.disabled(model.diskBusy); Button("选择文件夹或磁盘") { model.chooseDiskFolder() }.disabled(model.diskBusy); if model.diskBusy { Button("停止") { model.stopDisk() } }; Spacer() }
            Text(model.diskMessage).font(.system(size:12)).foregroundStyle(.secondary)
            Divider()
            if model.diskEntries.isEmpty { Spacer(); Text(model.diskBusy ? "正在扫描，请稍候…" : "扫描后按目录显示磁盘占用").foregroundStyle(.secondary).frame(maxWidth:.infinity); Spacer() }
            else { ScrollView { LazyVStack(spacing:0) { ForEach(model.diskEntries) { entry in HStack { Button(action:{ model.scanDisk(path:entry.path) }) { HStack { Image(systemName:"folder");Text(entry.name) } }.buttonStyle(.plain).disabled(model.diskBusy); Spacer(); Text(bytes(entry.size)).monospacedDigit() }.padding(.vertical,9); Divider() } } } }
            Text("仅查看，不删除文件。结果受权限、APFS共享空间和其他卷影响。 ").font(.system(size:11)).foregroundStyle(.secondary)
        }.padding(25).frame(minWidth:620,minHeight:460)
    }
}
@main struct MacTidySimpleApp:App { var body:some Scene { WindowGroup("轻理 Mac · 简洁版") { MainView() }.windowResizability(.contentMinSize) } }
