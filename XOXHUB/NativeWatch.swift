import AppKit
import ApplicationServices
import SQLite3

// Only explicit "needs user" states qualify. Pausing, a slow command and
// not_fully_idle are not evidence of a pending approval.
struct GravityWaits {
    var active=[URL:Set<String>]()
    static func query(_ file:URL)->[String:String]? {
        guard files.fileExists(atPath:file.path) else{return nil}
        var db:OpaquePointer?
        defer{sqlite3_close(db)}
        let generation=GravityCompletions.snapshot(file)
        guard GravityCompletions.open(file,&db,snapshot:generation) else{return nil}
        let hasFlag="EXISTS (SELECT 1 FROM pragma_table_info('conversation_summaries') WHERE name='has_waiting_steps')"
        var probe:OpaquePointer?
        defer {sqlite3_finalize(probe)}
        guard sqlite3_prepare_v2(db,"SELECT "+hasFlag,-1,&probe,nil)==SQLITE_OK,sqlite3_step(probe)==SQLITE_ROW else{return nil}
        let extra=sqlite3_column_int(probe,0)==1 ? " OR has_waiting_steps=1":""
        let sql="""
        SELECT conversation_id, title FROM conversation_summaries
        WHERE COALESCE(killed,0)=0 AND COALESCE(parent_conversation_id,'')=''
          AND (status IN ('CASCADE_RUN_STATUS_WAITING_FOR_USER','CASCADE_RUN_STATUS_WAITING_FOR_USER_INPUT',
                'CASCADE_RUN_STATUS_WAITING_FOR_APPROVAL','CASCADE_RUN_STATUS_AWAITING_USER_INPUT')\(extra))
          AND datetime(last_modified_time)>=datetime('now','-1 day')
        """
        var q:OpaquePointer?
        defer {sqlite3_finalize(q)}
        guard sqlite3_prepare_v2(db,sql,-1,&q,nil)==SQLITE_OK else{return nil}
        var rows=[String:String]()
        while true {
            let step=sqlite3_step(q)
            if step==SQLITE_DONE {
                if let generation,generation != GravityCompletions.snapshot(file) {return nil}
                return rows
            }
            guard step==SQLITE_ROW else{return nil}
            guard let raw=sqlite3_column_text(q,0) else{continue}
            let id=String(cString:raw)
            guard UUID(uuidString:id) != nil else{continue}
            rows[id]=sqlite3_column_text(q,1).map{String(cString:$0)} ?? ""
        }
    }
    mutating func changes(_ url:URL)->[Event] {
        guard let rows=Self.query(url) else{return []}
        let prior=active.updateValue(Set(rows.keys),forKey:url) ?? []
        return rows.compactMap { id,title in
            guard !prior.contains(id) else{return nil}
            return Event(service:.agy,date:Date(),source:"Antigravity",work:"有操作等你确认",session:id,
                         threadName:TaskInfo.clean(title,maxLength:48),approval:true)
        }
    }
}

// Opt-in fallback for desktop clients with no callback for a particular task.
// Restrict AX work to linked app IDs and button labels. No keyboard input,
// AX actions, text fields, notification center, browser or screen capture.
final class NativeWatch {
    static var trusted:Bool {AXIsProcessTrusted()}
    private var timer:Timer?
    private var busy=false
    private let queue=DispatchQueue(label:"local.agent.waits",qos:.utility)
    private var gravity=GravityWaits()
    private var completed=GravityCompletions()
    private var watches=[String:ChatWatch]()
    func start(_ store:Store) {
        timer?.invalidate()
        timer=Timer.scheduledTimer(withTimeInterval:1.6,repeats:true) { [weak self,weak store] _ in
            guard let self,let store,!self.busy else{return}
            let agy=store.linked.contains(.agy)
            var targets=[pid_t:Agent]()
            if store.desktopAlerts && Self.trusted {
                for s in Service.allCases where store.linked.contains(s) || store.lineup.slots.contains(.builtin(s)) {
                    if let app=NSRunningApplication.runningApplications(withBundleIdentifier:s.appID).first {
                        targets[app.processIdentifier] = .builtin(s)
                    }
                }
                for item in store.lineup.slots.compactMap(\.shortcut) {
                    guard let id=item.appID,let app=NSRunningApplication.runningApplications(withBundleIdentifier:id).first,
                          targets[app.processIdentifier]==nil else{continue}
                    targets[app.processIdentifier] = .link(item)
                }
            }
            let apps=targets
            self.busy=true
            self.queue.async { [weak store] in
                let events=self.sample(apps,agy:agy)
                DispatchQueue.main.async { [weak store] in
                    self.busy=false
                    guard let store else{return}
                    for evt in events {
                        if evt.nativeWindow == true {
                            guard store.desktopAlerts else{continue}
                            if let s=evt.service,!store.linked.contains(s) && !store.lineup.slots.contains(.builtin(s)) {continue}
                            if let link=evt.shortcut,!store.lineup.slots.contains(.link(link)) {continue}
                        } else if !store.linked.contains(.agy) {continue}
                        store.onEvent(evt)
                    }
                }
            }
        }
    }
    deinit {timer?.invalidate()}
    private func sample(_ apps:[pid_t:Agent],agy:Bool)->[Event] {
        var output=[Event]()
        if agy {
            for name in GravityCompletions.editions {
                let file=home.appendingPathComponent(".gemini/"+name+"/conversation_summaries.db")
                output+=gravity.changes(file)
                output+=completed.changes(file)
            }
        } else {gravity=GravityWaits();completed=GravityCompletions()}
        var present=Set<String>()
        for (pid,agent) in apps {
            let app=AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(app,0.12)
            let windows=Self.attribute(app,kAXWindowsAttribute) as? [AXUIElement] ?? []
            for win in windows.prefix(5) {
                let key="\(pid)-\(CFHash(win))-\(agent.title)"
                present.insert(key)
                guard let state=Self.state(win),let result=watches[key,default:ChatWatch()].update(state) else{continue}
                let wait=result == .confirm
                if let item=agent.shortcut {
                    output.append(Event(service:nil,date:Date(),source:item.name,
                        work:wait ? "请回到应用确认操作":"本轮生成已结束",approval:wait,shortcut:item,nativeWindow:true))
                    continue
                }
                guard let s=agent.service else{continue}
                // Local Codex and Antigravity completions already have authoritative callbacks.
                if !wait && (!s.web && (s != .agy || agy)) {continue}
                if wait && s == .agy && gravity.active.values.contains(where:{!$0.isEmpty}) {continue}
                let label=s == .grok ? "Grok Bot":s == .claude ? "Claude Duet":s.title
                output.append(Event(service:s,date:Date(),source:label,
                    work:wait ? "请回到应用确认操作":"本轮生成已结束",approval:wait,nativeWindow:true))
            }
        }
        watches=watches.filter{present.contains($0.key)}
        return output
    }
    private static func attribute(_ element:AXUIElement,_ name:String)->CFTypeRef? {
        var value:CFTypeRef?
        guard AXUIElementCopyAttributeValue(element,name as CFString,&value) == .success else{return nil}
        return value
    }
    static func classify(_ labels:[String])->ChatWatch.State {
        let yes=["allow","allow once","allow this time","approve","approve once","run once","grant permission","允许","允许一次","批准","授权","确认执行","确认运行","本次允许","始终允许"]
        let no=["deny","decline","reject","don't allow","cancel","拒绝","不允许","取消"]
        let stop=["stop generating","stop response","stop agent","stop task","stop streaming","stop answering","stop output","停止输出","停止思考","停止回答","停止生成","停止回复","停止任务","停止运行"]
        let names=Set(labels.map{$0.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)})
        if !names.isDisjoint(with:yes) && !names.isDisjoint(with:no) {return .waiting}
        return names.isDisjoint(with:stop) ? .idle:.running
    }
    private static func state(_ root:AXUIElement)->ChatWatch.State? {
        let deadline=ProcessInfo.processInfo.systemUptime+0.32
        var scan=[root],count=0,labels=[String]()
        while let item=scan.popLast() {
            count+=1
            if count>550 || ProcessInfo.processInfo.systemUptime>deadline {return classify(labels) == .idle ? nil:classify(labels)}
            guard let role=attribute(item,kAXRoleAttribute) as? String else{continue}
            if role==kAXButtonRole {
                guard attribute(item,kAXEnabledAttribute) as? Bool != false else{continue}
                for key in [kAXTitleAttribute,kAXDescriptionAttribute] {
                    if let label=attribute(item,key) as? String,label.count<=32 {labels.append(label)}
                }
            } else if ![kAXStaticTextRole,kAXTextFieldRole,kAXTextAreaRole,kAXImageRole,kAXMenuBarRole,"AXLink"].contains(role) {
                if let children=attribute(item,kAXChildrenAttribute) as? [AXUIElement] {scan.append(contentsOf:children.suffix(550))}
            }
        }
        return classify(labels)
    }
}

extension Link {
    static let terminalIDs:Set<String>=["com.apple.Terminal","com.googlecode.iterm2","com.mitchellh.ghostty",
        "dev.warp.Warp-Stable","com.microsoft.VSCode","com.todesktop.230313mzl4w4u92","net.kovidgoyal.kitty","org.alacritty"]
    static func terminal()->pid_t? {
        var pid=getppid()
        for _ in 0..<12 {
            guard pid>1 else{return nil}
            if let id=NSRunningApplication(processIdentifier:pid)?.bundleIdentifier,terminalIDs.contains(id) {return pid}
            var info=proc_bsdinfo()
            let size=Int32(MemoryLayout<proc_bsdinfo>.size)
            guard proc_pidinfo(pid,PROC_PIDTBSDINFO,0,&info,size)==size else{return nil}
            pid=pid_t(info.pbi_ppid)
        }
        return nil
    }
}
