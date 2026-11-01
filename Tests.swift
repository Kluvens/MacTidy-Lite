import Foundation
@main struct Check {
 static func main() throws {
  let fm=FileManager.default
  let root=fm.temporaryDirectory.appendingPathComponent("mactidy-unit-"+UUID().uuidString)
  defer {try? fm.removeItem(at:root)}
  let parent=root.appendingPathComponent("Library/Caches/sample")
  let destination=root.appendingPathComponent("recovery")
  try fm.createDirectory(at:parent,withIntermediateDirectories:true)
  try fm.createDirectory(at:destination,withIntermediateDirectories:true)
  try Data(repeating:1,count:8192).write(to:parent.appendingPathComponent("cache"))
  let outside=root.appendingPathComponent("outside"); try Data("keep".utf8).write(to:outside)
  try fm.createSymbolicLink(at:parent.appendingPathComponent("link"),withDestinationURL:outside)
  guard let u=checkedURL(root:root,relative:"Library/Caches/sample") else { fatalError("expected valid path") }
  let m=measure(u);precondition(m.1==1 && m.0>0 && !m.2)
  precondition(checkedURL(root:root,relative:"Library/Caches/../sample") == nil)
  try fm.createSymbolicLink(at:root.appendingPathComponent("Library/Caches/link"),withDestinationURL:parent)
  precondition(checkedURL(root:root,relative:"Library/Caches/link") == nil)
  var t=Target(id:"sample",name:"Sample",relative:"Library/Caches/sample",bundles:[]); t.identity=identity(u)
  let (done,skipped)=moveCacheChildren(root:root,target:t) { child in try fm.moveItem(at:child,to:destination.appendingPathComponent(child.lastPathComponent)) }
  precondition(done==1 && skipped==1 && fm.fileExists(atPath:outside.path) && fm.fileExists(atPath:destination.appendingPathComponent("cache").path))
  try fm.moveItem(at:parent,to:root.appendingPathComponent("Library/Caches/old"));try fm.createDirectory(at:parent,withIntermediateDirectories:true)
  try Data("new".utf8).write(to:parent.appendingPathComponent("new"))
  let stale=moveCacheChildren(root:root,target:t) { _ in fatalError("stale directory must not be moved") }
  precondition(stale.0==0 && stale.1==1 && fm.fileExists(atPath:parent.appendingPathComponent("new").path))
  for path in ["Library/Caches/Google/Chrome/Default/Cache", "Library/Caches/Google/Chrome/Profile 2/Code Cache", "Library/Caches/Google/Chrome/Profile evil/Cache"] { try fm.createDirectory(at:root.appendingPathComponent(path),withIntermediateDirectories:true) }
  for path in ["Library/Caches/org.example.app", ".cache/other", "Library/Containers/org.example.sandbox/Data/Library/Caches", "Library/Application Support/Example/Code Cache"] {
   try fm.createDirectory(at:root.appendingPathComponent(path),withIntermediateDirectories:true)
  }
  try fm.createDirectory(at:root.appendingPathComponent("Library/Application Support/Claude/Cache"),withIntermediateDirectories:true)
  let candidates=discoverTargets(root:root)
  precondition(candidates.contains { $0.relative == "Library/Application Support/Claude/Cache" && !$0.viewOnly && $0.processMarker != nil })
  precondition(!candidates.contains { $0.relative == "Library/Application Support/Codex/Cache" && !$0.viewOnly })
  for path in ["Library/Caches/org.example.app", ".cache/other", "Library/Containers/org.example.sandbox/Data/Library/Caches", "Library/Application Support/Example/Code Cache"] {
   precondition(candidates.contains { $0.relative == path && $0.viewOnly })
  }
  precondition(!candidates.contains { $0.relative == "Library/Caches/Google" })
  precondition(candidates.contains { $0.relative == "Library/Caches/Google/Chrome/Default/Cache" })
  precondition(candidates.contains { $0.relative == "Library/Caches/Google/Chrome/Profile 2/Code Cache" })
  precondition(!candidates.contains { $0.relative.contains("Profile evil") })
  var newTarget=Target(id:"new",name:"New",relative:"Library/Caches/sample",bundles:[]); newTarget.identity=identity(parent)
  let removed=moveCacheChildren(root:root,target:newTarget) { child in try fm.removeItem(at:child) }
  precondition(removed.0==1 && removed.1==0 && !fm.fileExists(atPath:parent.appendingPathComponent("new").path) && fm.fileExists(atPath:outside.path))
  let disk = parseDiskOutput("2\t/tmp/test/a\n8\t/tmp/test/b\n10\t/tmp/test\n4\t/tmp/test/a/nested\n", root:"/tmp/test")
  precondition(disk.count == 2 && disk[0].name == "b" && disk[0].size == 8192)
  let pipe = Pipe(); let du = Process(); du.executableURL=URL(fileURLWithPath:"/usr/bin/du"); du.arguments=["-x","-k","-d","1",root.path]; du.standardOutput=pipe
  try du.run(); let data=pipe.fileHandleForReading.readDataToEndOfFile(); du.waitUntilExit()
  precondition(du.terminationStatus == 0 && parseDiskOutput(String(decoding:data,as:UTF8.self),root:root.path).contains { $0.name == "Library" })
  precondition(candidates.contains { $0.relative == ".npm/_cacache" && $0.viewOnly })
  let uvDir=root.appendingPathComponent(".cache/uv")
  try fm.createDirectory(at:uvDir,withIntermediateDirectories:true)
  try Data("temporary".utf8).write(to:uvDir.appendingPathComponent("synthetic"))
  var uvTarget=Target(id:"uv",name:"uv",relative:".cache/uv",bundles:[],managedUV:true);uvTarget.identity=identity(uvDir)
  precondition(cleanUV(root:root,target:uvTarget,executable:URL(fileURLWithPath:"/does/not/exist")) != nil)
  if fm.isExecutableFile(atPath:"/opt/homebrew/bin/uv") {
   precondition(cleanUV(root:root,target:uvTarget,executable:URL(fileURLWithPath:"/opt/homebrew/bin/uv")) == nil)
   precondition(fm.fileExists(atPath:outside.path))
  }
  print("PASS: synthetic trash and permanent cleanup, symlink and stale directory protection, profile discovery")
 }
}
