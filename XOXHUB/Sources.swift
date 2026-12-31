import Foundation
import CoreServices

let files=FileManager.default
let home=files.homeDirectoryForCurrentUser
let support: URL = {
    if let test=ProcessInfo.processInfo.environment["TIDE_TEMP_ROOT"],test.hasPrefix("/private/tmp/tide-test-") {return URL(fileURLWithPath:test)}
    return home.appendingPathComponent("Library/Application Support/Tide")
}()
func json(_ data:Data) -> Dict? { (try? JSONSerialization.jsonObject(with:data)) as? Dict }
func ensure(_ dir:URL) throws {try files.createDirectory(at:dir,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])}
func save(_ data:Data, to path:URL) throws {
    try ensure(path.deletingLastPathComponent())
    try data.write(to:path,options:.atomic)
    try files.setAttributes([.posixPermissions:0o600],ofItemAtPath:path.path)
}
struct Issue: LocalizedError {
    var errorDescription:String?
    init(_ text:String){errorDescription=text}
}
enum ProviderCLI {
    static func find(_ name:String)->URL? {
        var bases=[home.path+"/.local/bin","/opt/homebrew/bin","/usr/local/bin",home.path+"/.npm-global/bin"]
        if name=="codex" {bases.insert("/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS",at:0);bases.append("/Applications/Codex.app/Contents/Resources")}
        return bases.map{URL(fileURLWithPath:$0).appendingPathComponent(name)}.first{files.isExecutableFile(atPath:$0.path)}
    }
    static func query(_ provider:Service)throws ->Snapshot {
        guard !provider.web,let binary=find(provider.rawValue) else {throw Issue("找不到 \(provider.rawValue) 命令，请检查官方客户端。")}
        let proc=Process(),input=Pipe(),output=Pipe()
        proc.currentDirectoryURL=home
        proc.executableURL=binary
        proc.arguments=provider == .agy ? ["usage","--json"] : ["app-server","--listen","stdio://"]
        var env=ProcessInfo.processInfo.environment
        env["PATH"]=home.path+"/.local/bin:/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        proc.environment=env
        proc.standardInput=input;proc.standardOutput=output;proc.standardError=FileHandle.nullDevice
        try proc.run()
        let timeout=DispatchWorkItem{if proc.isRunning {proc.terminate()}}
        DispatchQueue.global().asyncAfter(deadline:.now()+25,execute:timeout)
        defer {
            timeout.cancel();try? input.fileHandleForWriting.close()
            if proc.isRunning {proc.terminate()}
            try? output.fileHandleForReading.close()
        }
        func send(_ d:Dict)throws {
            var b=try JSONSerialization.data(withJSONObject:d)
            b.append(10);try input.fileHandleForWriting.write(contentsOf:b)
        }
        if provider == .codex {
            try send(["method":"initialize","id":1,"params":["clientInfo":["name":"tidebar","title":"XOXHUB","version":"1.9.12"]]])
        } else {try? input.fileHandleForWriting.close()}
        var buf=Data()
        while buf.count<2_000_000 {
            let more=output.fileHandleForReading.availableData
            if more.isEmpty {
                if provider == .agy,let o=json(buf),let s=ReadQuota.agy(o) {return s}
                break
            }
            buf.append(more)
            while let cut=buf.firstIndex(of:10) {
                let row=buf.prefix(upTo:cut);buf.removeSubrange(...cut)
                guard let message=json(row) else {continue}
                if provider == .agy {
                    if let s=ReadQuota.agy(message){return s}
                } else if let id=message["id"] as? Int {
                    if id==1 {
                        try send(["method":"initialized"])
                        try send(["method":"account/rateLimits/read","id":2,"params":Dict()])
                    } else if id==2 {
                        if let value=message["result"] as? Dict,let s=ReadQuota.codex(value){return s}
                        throw Issue("Codex 未返回额度，请检查 ChatGPT 登录和网络。")
                    }
                }
            }
        }
        throw Issue("\(provider.title) 暂无返回，请检查网络或官方客户端登录。")
    }
}

enum Link {
    static let key="tide-local-completion"
    static let events=support.appendingPathComponent("Signals")
    static let listener=support.appendingPathComponent("Listener.pid")
    static var listening:Bool {
        guard let value=try? String(contentsOf:listener,encoding:.utf8),let pid=Int32(value),pid>1 else{return false}
        return kill(pid,0)==0
    }
    static let status=support.appendingPathComponent("ClaudeStatus.json")
    static func location(_ s:Service,root:URL=home)->URL {
        root.appendingPathComponent(s == .codex ? ".codex/hooks.json" : s == .agy ? ".gemini/config/hooks.json" : s == .grok ? ".grok/hooks/tide-local-completion.json" : ".claude/settings.json")
    }
    static func command(_ s:Service, status:Bool=false)->String {
        let exe=(Bundle.main.executableURL?.path ?? CommandLine.arguments[0]).replacingOccurrences(of:"'",with:"'\\''")
        return "if [ -x '\(exe)' ]; then '\(exe)' --\(status ? "status" : "finished") \(s.rawValue); else /bin/cat >/dev/null; fi"
    }
    static func isOurs(_ obj:Dict,_ s:Service,_ status:Bool=false)->Bool {
        guard let cmd=obj["command"] as? String else {return false}
        // Accept callbacks recorded before the desktop bundle was renamed.
        let suffix="' --\(status ? "status" : "finished") \(s.rawValue);"
        return ["XOXHUB","Tide"].contains{cmd.contains("/Contents/MacOS/"+$0+suffix)} || cmd==command(s,status:status)
    }
    static func config(_ s:Service,root:URL=home)throws -> Dict {
        let f=location(s,root:root)
        if !files.fileExists(atPath:f.path){return [:]}
        guard (try? f.resourceValues(forKeys:[.isSymbolicLinkKey]).isSymbolicLink) != true, let d=json(try Data(contentsOf:f)) else {throw Issue("配置格式特殊，未修改原文件。")}
        return d
    }
    static func enabled(_ s:Service,root:URL=home)->Bool {
        guard let d=try? config(s,root:root) else {return false}
        if s == .agy {return (d[key] as? Dict)?["enabled"] as? Bool != false && ((d[key] as? Dict)?["Stop"] as? [Dict])?.contains{isOurs($0,s)} ?? false}
        return hasCallback(s,s == .codex ? "PermissionRequest":"Stop",in:d)
    }
    static func hasCallback(_ s:Service,_ event:String,in d:Dict)->Bool {
        ((d["hooks"] as? Dict)?[event] as? [Dict])?.contains{g in (g["hooks"] as? [Dict])?.contains{isOurs($0,s)} == true} ?? false
    }
    static func callbacks(_ s:Service)->[String] {
        switch s {
        case .codex:return ["PermissionRequest"] // completion already comes from the local session
        case .claude:return ["Stop","PermissionRequest","Notification"]
        case .grok:return ["Stop","UserPromptSubmit","Notification"]
        case .agy:return ["Stop"]
        }
    }
    static func needsUpdate(_ s:Service,root:URL=home)->Bool {
        guard s == .grok || s == .claude,enabled(s,root:root),let d=try? config(s,root:root) else{return false}
        return callbacks(s).contains{!hasCallback(s,$0,in:d)}
    }
    static func change(_ s:Service,enable:Bool,root:URL=home)throws {
        let file=location(s,root:root)
        let original=try? Data(contentsOf:file)
        var d=try config(s,root:root)
        let handler:Dict=["command":command(s),"type":"command","timeout":4]
        if s == .agy {
            guard d[key]==nil || enabled(s,root:root) else {throw Issue("已有同名配置，未写入。")}
            if enable {d[key]=["Stop":[handler]]} else {d.removeValue(forKey:key)}
        } else {
            guard d["hooks"] == nil || d["hooks"] is Dict else {throw Issue("保留原有 hooks 配置，请检查格式。")}
            var hooks=d["hooks"] as? Dict ?? [:]
            for event in callbacks(s) {
                guard hooks[event] == nil || hooks[event] is [Dict] else {throw Issue("回调格式特殊，原配置未改动。")}
                var groups=(hooks[event] as? [Dict] ?? []).compactMap {group -> Dict? in
                    guard let list=group["hooks"] as? [Dict] else {return group}
                    let keep=list.filter{!isOurs($0,s)}
                    if keep.count==list.count {return group}
                    if keep.isEmpty {return nil}
                    var g=group;g["hooks"]=keep;return g
                }
                if enable {
                    var group:Dict=["hooks":[handler]]
                    // PermissionRequest already covers Claude permission prompts.
                    if s == .claude && event=="Notification" {group["matcher"]="^elicitation_dialog$"}
                    groups.append(group)
                }
                if groups.isEmpty {hooks.removeValue(forKey:event)} else {hooks[event]=groups}
            }
            if hooks.isEmpty {d.removeValue(forKey:"hooks")} else {d["hooks"]=hooks}
            if s == .claude {
                if let current=d["statusLine"] as? Dict,isOurs(current,s,true){d.removeValue(forKey:"statusLine")}
                if enable && d["statusLine"] == nil {d["statusLine"]=["type":"command","command":command(s,status:true)]}
            }
        }
        let encoded=try JSONSerialization.data(withJSONObject:d,options:[.prettyPrinted,.sortedKeys,.withoutEscapingSlashes])
        if original == encoded {return}
        if let original {
            let backup=(root == home ? support:root).appendingPathComponent("Backups/\(s.rawValue)-\(UUID().uuidString).json")
            try save(original,to:backup)
        }
        guard original == (try? Data(contentsOf:file)) else {throw Issue("配置刚有变化，请重试。")}
        try save(encoded,to:file)
    }
    static func hookName(_ obj:Dict)->String {
        TaskInfo.first(obj,["hook_event_name","hookEventName","eventName"])?.lowercased() ?? ""
    }
    static func waiting(_ d:Dict)->Bool {
        let event=hookName(d)
        if ["permissionrequest","approvalrequest","userinputrequest"].contains(event) {return true}
        guard event=="notification" else{return false}
        let type=TaskInfo.first(d,["notification_type","notificationType","kind","type"])?.lowercased()
            .filter{$0.isLetter} ?? ""
        if ["toolpermission","permissionprompt","permissionrequest","approvalrequired","approvalrequest","elicitationdialog","waitingforapproval","userinputrequired"].contains(type) {return true}
        guard type.isEmpty || type=="notification" else{return false}
        let message=TaskInfo.first(d,["message","title"]) ?? ""
        return message.range(of:#"(?i)^(?:grok |agent )?(?:needs your permission|requires (?:your )?approval|is waiting for (?:your )?approval|approval required|permission required|需要你确认|等待审批|需要授权)(?:[ .:：]|$)"#,options:.regularExpression) != nil
    }
    static func shouldNotify(_ s:Service,_ obj:Dict)->Bool {
        if s == .agy {
            if (obj["fullyIdle"] as? Bool)==false {return false}
            // Antigravity emits an empty error string on successful Stop events.
            if let error=obj["error"],!(error is NSNull) {
                guard let text=error as? String,text.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else{return false}
            }
            if let root=obj["rootConversationId"] as? String, !root.isEmpty,root != obj["conversationId"] as? String {return false}
            if let reason=obj["terminationReason"] as? String, !["NO_TOOL_CALL","TERMINAL_STEP_TYPE","TERMINAL_CUSTOM_HOOK","INJECTED_RESPONSE"].contains(reason) {return false}
        }
        guard ["","stop"].contains(hookName(obj)),!obj.isEmpty else{return false}
        if let status=obj["status"] as? String,["cancelled","canceled","aborted","error","failed"].contains(status.lowercased()){return false}
        if let id=obj["agent_id"] as? String,!id.isEmpty {return false}
        return true
    }
    // A local bridge for other agents. The sender cannot provide a destination,
    // a command or an arbitrary display name. Resolve the saved tile again at delivery.
    static func custom(_ input:Dict,lineup:Lineup)->Event? {
        guard let name=TaskInfo.first(input,["agent"]),
              let type=TaskInfo.first(input,["event"]),["approval","completed"].contains(type) else{return nil}
        let matches=lineup.slots.compactMap(\.shortcut).filter{$0.name==name}
        guard matches.count==1,let item=matches.first else{return nil}
        let waiting=type=="approval"
        return Event(service:nil,date:Date(),source:item.name,project:TaskInfo.clean(input["project"] as? String,maxLength:36),
                     work:waiting ? TaskInfo.approvalText(input["tool"] as? String):TaskInfo.clean(input["task"] as? String),
                     approval:waiting,requestID:TaskInfo.first(input,["id"]).map{String($0.prefix(100))})
    }
    static func presetHook(_ name:String,_ d:Dict,lineup:Lineup)->Event? {
        guard let site=Shortcut.presets.first(where:{$0.name==name}),
              let item=lineup.slots.compactMap(\.shortcut).first(where:{$0.url==site.url}) else{return nil}
        let hook=hookName(d)
        let confirmation=waiting(d)
        let finished=(name=="Kimi" && (hook=="stop" || (hook=="notification" && d["notification_type"] as? String=="task.completed")))
            || (name=="Gemini" && hook=="afteragent")
        guard confirmation || finished else{return nil}
        if !confirmation {
            if let id=d["agent_id"] as? String,id != "main" {return nil}
            if let status=TaskInfo.first(d,["finish_reason","status"]),["error","failed","cancelled","canceled","aborted"].contains(status.lowercased()) {return nil}
        }
        return Event(service:nil,date:Date(),source:item.name,project:TaskInfo.folder(d["cwd"] as? String),
                     work:confirmation ? TaskInfo.approvalText(d["tool_name"] as? String):TaskInfo.clean(TaskInfo.first(d,["response_text","prompt_response","description"])),
                     session:d["session_id"] as? String,approval:confirmation,
                     requestID:confirmation ? TaskInfo.first(d,["tool_use_id","request_id"]):TaskInfo.first(d,["task_id","turn_id"]))
    }
    static func receiveCustom(_ name:String?=nil)->Bool {
        let data=FileHandle.standardInput.readDataToEndOfFile()
        guard listening,data.count<=4_000_000,let input=json(data) else{return false}
        let lineup=Lineup.load(support.appendingPathComponent("Home.json"))
        guard var evt=name == nil ? custom(input,lineup:lineup):presetHook(name ?? "",input,lineup:lineup) else{return false}
        evt.terminalPID=terminal()
        do {try save(JSONEncoder().encode(evt),to:events.appendingPathComponent(evt.id.uuidString+".json"));return true}
        catch {return false}
    }
    static func receive(_ s:Service,asStatus:Bool) {
        let input=FileHandle.standardInput.readDataToEndOfFile()
        guard let d=json(input) else {return}
        if asStatus {
            if let snap=ReadQuota.claude(d) {
                try? save(JSONEncoder().encode(snap),to:status)
                print(snap.cells.map{"\($0.name) 剩 \($0.percent)"}.joined(separator:"   ·   "))
            }
        } else {
            // Grok can import Claude's hook file. Ignore that duplicate delivery.
            if s == .claude && ProcessInfo.processInfo.environment["GROK_HOOK_EVENT"] != nil {return}
            let started=s == .grok && hookName(d)=="userpromptsubmit"
            let attention=waiting(d)
            if listening && (attention || started || (s != .codex && shouldNotify(s,d))) {
                var evt=attention ? TaskInfo.attention(s,d):TaskInfo.hook(s,d,started:started)
                evt.terminalPID=terminal()
                if started && (evt.work == nil || evt.session == nil) {print("{}");return}
                try? save(JSONEncoder().encode(evt),to:events.appendingPathComponent(evt.id.uuidString+".json"))
            }
            // Exit successfully without returning any permission decision.
            if attention || s == .codex {return}
            print("{}")
        }
    }
}

// Read completion metadata only for changed sessions. Discard transient hook files after delivery.
final class Completions {
    let sessions:URL
    let poller:CodexPoller
    let since:Date
    private var publications=[String:String]()
    private var unreadTurns=Set<String>()
    private var indexed=false
    init(sessions:URL = home.appendingPathComponent(".codex/sessions"),since:Date=Date()){
        self.sessions=sessions
        self.since=since
        poller=CodexPoller(database:sessions.deletingLastPathComponent().appendingPathComponent("state_5.sqlite"))
    }
    var stream:FSEventStreamRef?
    private var seen=Set<String>()
    private var pending=[String:Event]()
    var received:((Event)->Void)?
    var status:((Snapshot)->Void)?
    func start() {
        try? ensure(Link.events)
        try? save(Data(String(getpid()).utf8),to:Link.listener)
        drain()
        poller.start(since:since){ [weak self] entries in self?.reconcile(entries) }
        var ctx=FSEventStreamContext(version:0,info:Unmanaged.passUnretained(self).toOpaque(),retain:nil,release:nil,copyDescription:nil)
        let paths=[sessions.path,support.path] as CFArray
        let callback:FSEventStreamCallback={_,ptr,count,raw,_,_ in
            guard let ptr else{return}
            let owner=Unmanaged<Completions>.fromOpaque(ptr).takeUnretainedValue()
            let names=raw.assumingMemoryBound(to:UnsafePointer<CChar>.self)
            for i in 0..<count {
                let path=String(cString:names[i])
                if path.hasPrefix(owner.sessions.path+"/"),path.hasSuffix(".jsonl"){owner.codex(URL(fileURLWithPath:path))}
                else if path.hasPrefix(Link.events.path+"/") || path==Link.status.path {owner.drain()}
            }
        }
        stream=FSEventStreamCreate(nil,callback,&ctx,paths,FSEventStreamEventId(kFSEventStreamEventIdSinceNow),0.45,FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents))
        if let stream {FSEventStreamSetDispatchQueue(stream,.main);FSEventStreamStart(stream)}
    }
    func drain() {
        if let data=try? Data(contentsOf:Link.status),let snap=try? JSONDecoder().decode(Snapshot.self,from:data),snap.provider == .claude {status?(snap)}
        var incoming=[Event]()
        for file in (try? files.contentsOfDirectory(at:Link.events,includingPropertiesForKeys:nil)) ?? [] where file.pathExtension=="json" {
            guard UUID(uuidString:file.deletingPathExtension().lastPathComponent) != nil,let d=try? Data(contentsOf:file),let e=try? JSONDecoder().decode(Event.self,from:d) else {continue}
            try? files.removeItem(at:file)
            if e.date >= since {incoming.append(e)}
        }
        pending=pending.filter{Date().timeIntervalSince($0.value.date)<3600}
        for var evt in incoming.sorted(by:{$0.date<$1.date}) {
            if evt.service==nil {
                let current=Lineup.load(support.appendingPathComponent("Home.json"))
                let matches=current.slots.compactMap(\.shortcut).filter{$0.name==evt.source}
                guard matches.count==1 else{continue}
                evt.shortcut=matches.first
            }
            if !evt.needsApproval,evt.service == .grok,let session=evt.session,!session.isEmpty {
                if evt.isStart==true {pending[session]=evt;continue}
                if let start=pending.removeValue(forKey:session),evt.work==nil {
                    evt.work=start.work;evt.isRequest=true
                }
            }
            if evt.isStart != true {received?(evt)}
        }
    }
    // Both paths run on the main queue. Always prefer a confirmed turn over an
    // unread indicator, while allowing for a short delay before the log is flushed.
    func reconcile(_ entries:[CodexPublication]) {
        defer {indexed=true}
        for item in entries {
            let previous=publications.updateValue(item.turn,forKey:item.thread)
            if let previous,previous != item.turn {unreadTurns.remove(previous)}
            if item.unread {unreadTurns.insert(item.turn)} else {unreadTurns.remove(item.turn)}
            guard !seen.contains(item.turn) else{continue}
            let file=item.file.resolvingSymlinksInPath().standardizedFileURL
            guard file.path.hasPrefix(sessions.resolvingSymlinksInPath().path+"/"),
                  file.pathExtension=="jsonl" else{continue}
            codex(file)
            guard !seen.contains(item.turn),indexed,previous != item.turn else{continue}
            DispatchQueue.main.asyncAfter(deadline:.now()+1.8){[weak self] in
                guard let self,!self.seen.contains(item.turn) else{return}
                self.codex(file)
                guard self.unreadTurns.contains(item.turn),self.publications[item.thread]==item.turn,
                      self.seen.insert(item.turn).inserted else{return}
                self.received?(TaskInfo.published(item))
            }
        }
    }
    func codex(_ path:URL) {
        guard let f=try? FileHandle(forReadingFrom:path) else {return}
        defer {try? f.close()}
        guard let size=try? f.seekToEnd() else {return}
        try? f.seek(toOffset:size>256000 ? size-256000 : 0)
        guard let tail=try? f.read(upToCount:256000),tail.range(of:Data(#""type":"task_complete""#.utf8)) != nil else {return}
        try? f.seek(toOffset:0)
        guard let head=try? f.read(upToCount:96000),head.prefix(4096).range(of:Data(#""subagent":"#.utf8))==nil else {return}
        let first=head.prefix(while:{$0 != 10})
        let meta=json(first)?["payload"] as? Dict ?? [:]
        if let source=meta["source"] as? Dict,source["subagent"] != nil {return}
        for row in tail.split(separator:10) where row.prefix(210).range(of:Data(#""type":"task_complete""#.utf8)) != nil {
            guard let j=json(row),let time=instant(j["timestamp"]),let p=j["payload"] as? Dict,p["type"] as? String == "task_complete",let id=p["turn_id"] as? String,!id.isEmpty,seen.insert(id).inserted,time>=since else {continue}
            received?(TaskInfo.codex(meta,p,at:time,index:poller.index))
        }
    }
    deinit {if let stream {FSEventStreamStop(stream);FSEventStreamInvalidate(stream);FSEventStreamRelease(stream)}}
}
