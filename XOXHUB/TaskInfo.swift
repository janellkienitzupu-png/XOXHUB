import Foundation

struct Event:Codable,Identifiable {
    var id=UUID()
    let service:Service
    let date:Date
    let source:String
    var project:String?
    var work:String?
    var isRequest:Bool?
    var session:String?
    var isStart:Bool?
    var threadName:String?
    var isReply:Bool?
    var headline:String {isReply==true ? "新回复":source.contains("网页") ? "生成结束" : "已完成"}
    var displayThread:String? {
        guard let name=threadName,!name.isEmpty,name != displayProject,
              name.range(of:Self.appPattern,options:.regularExpression)==nil else{return nil}
        return name
    }
    // Keep the native bundle name out of both the banner and the notification log.
    // Raw project data stays available to the local event handler.
    private static let appPattern = #"(?i)(?<![a-z0-9])(?:XOXHUB|Tide)(?:\.app)?(?![a-z0-9])|潮汐(?:\.app)?"#
    var displayProject:String? {
        guard let project else{return nil}
        let label=project.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !label.isEmpty,label.range(of:Self.appPattern,options:.regularExpression)==nil else{return nil}
        return label
    }
    var info:String {
        guard let work,!work.isEmpty else {return displayProject == nil ? "打开应用查看本轮结果":"本轮任务已结束"}
        let summary=work.replacingOccurrences(of:Self.appPattern,with:"应用",options:.regularExpression)
        return (isRequest == true ? "任务 · ":"")+summary
    }
    var notificationText:String {
        guard let label=displayProject else{return info}
        let short=label.count>14 ? String(label.prefix(13))+"…":label
        return short+" · "+info
    }
    static var example:Event {
        Event(service:.codex,date:Date(),source:"Codex",work:"已添加图标长按替换和悬停倒计时")
    }
}

enum TaskInfo {
    static func clean(_ input:String?, maxLength:Int=65)->String? {
        guard let input else {return nil}
        let fragment=String(input.prefix(1600))
        let forbidden = #"(?i)password|passcode|passwd|credential|api[_ -]?key|private[_ -]?key|bearer\s|authorization:|secret|token\s*[:=]|(sk-|ghp_|xox[baprs]-)[a-zA-Z0-9_\-]{6,}|验证码|密钥|密码|口令|令牌|身份证|[A-Za-z0-9_.%+-]+@[A-Za-z0-9.-]+\.[a-zA-Z]{2,}|\d{6,}|[A-Za-z0-9_\-]{30,}"#
        for raw in fragment.components(separatedBy:.newlines).prefix(7) {
            var line=raw.trimmingCharacters(in:.whitespacesAndNewlines)
            if line.isEmpty {continue}
            if line.hasPrefix("<") || line.hasPrefix("{") || line.hasPrefix("!") || line.hasPrefix("```") || line.hasPrefix("|") {return nil}
            if line.range(of:forbidden,options:.regularExpression) != nil {return nil}
            line=line.replacingOccurrences(of:#"\[([^\]]+)\]\([^)]+\)"#,with:"$1",options:.regularExpression)
            line=line.replacingOccurrences(of:#"(?i)(?:https?://|file://|/Users/|~/)\S+"#,with:"",options:.regularExpression)
            line=line.replacingOccurrences(of:#"[#*`]|^[\s•>\-]+"#,with:"",options:.regularExpression)
            line=line.replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression).trimmingCharacters(in:.whitespacesAndNewlines)
            if line.isEmpty {continue}
            if let boundary=line.firstIndex(where:{"。！？\n".contains($0)}),line.distance(from:line.startIndex,to:boundary)>7 {
                line=String(line[..<boundary])
            }
            if ["已完成","已完成。","完成了","好的","done","完成","完成情况","已完成以下工作"].contains(line.lowercased()) {continue}
            if line.count>maxLength {return String(line.prefix(maxLength-1))+"…"}
            return line
        }
        return nil
    }
    static func folder(_ cwd:String?) ->String? {
        guard let cwd,!cwd.isEmpty else{return nil}
        let url=cwd.hasPrefix("file://") ? URL(string:cwd) : URL(fileURLWithPath:cwd)
        guard let url,url.path != home.path,url.path != "/",
              !url.path.contains("/Documents/Codex/") || url.path.range(of:#"/Documents/Codex/\d{4}-\d{2}-\d{2}/"#,options:.regularExpression)==nil else{return nil}
        let name=url.lastPathComponent
        if ["scratch","Desktop","Downloads","Documents","tmp",".gemini",".codex",".claude","Users","private"].contains(name) || UUID(uuidString:name) != nil {return nil}
        return clean(name,maxLength:36)
    }
    static func first(_ d:Dict,_ keys:[String])->String? {
        for key in keys {
            if let v=d[key] as? String,!v.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty{return v}
        }
        return nil
    }
    static func codex(_ meta:Dict,_ result:Dict,at:Date,index:CodexIndex=CodexIndex(database:CodexIndex.local))->Event {
        let identity=first(meta,["session_id","id"])
        let latest=index.labels(identity)
        let folderName=folder(latest.cwd) ?? folder(meta["cwd"] as? String)
        let thread=clean(latest.name ?? first(meta,["thread_name","name"]),maxLength:48)
        let task=clean(first(result,["last_agent_message","task_title","summary"]))
        return Event(service:.codex,date:at,source:"Codex",project:folderName,work:task,session:identity,threadName:thread)
    }
    static func published(_ item:CodexPublication)->Event {
        Event(service:.codex,date:Date(),source:"Codex",project:folder(item.folder),work:"打开会话查看最新回复",
              session:item.thread,threadName:clean(item.title,maxLength:48),isReply:true)
    }
    static func agyResponse(_ obj:Dict)->String? {
        guard let cid=obj["conversationId"] as? String,UUID(uuidString:cid) != nil,let supplied=obj["transcriptPath"] as? String else {return nil}
        let path=URL(fileURLWithPath:supplied).resolvingSymlinksInPath()
        let valid=["antigravity","antigravity-cli","antigravity-ide"].contains{app in
            path.path==home.appendingPathComponent(".gemini/\(app)/brain/\(cid)/.system_generated/logs/transcript.jsonl").path
        }
        guard valid,let file=try? FileHandle(forReadingFrom:path) else{return nil}
        defer{try? file.close()}
        guard let size=try? file.seekToEnd() else{return nil}
        try? file.seek(toOffset:size>64000 ? size-64000:0)
        guard let tail=try? file.read(upToCount:64000),let row=tail.split(separator:10).last,let item=json(row),
            item["type"] as? String=="PLANNER_RESPONSE",item["status"] as? String=="DONE",
            item["tool_calls"]==nil,let time=instant(item["created_at"]),abs(time.timeIntervalSinceNow)<180 else {return nil}
        return clean(item["content"] as? String)
    }
    static func hook(_ s:Service,_ obj:Dict,started:Bool=false)->Event {
        let path=(obj["workspacePaths"] as? [String])?.first ?? first(obj,["workspaceRoot","workspace_root","cwd"])
        let project=clean(first(obj,["projectName","project_name"]),maxLength:36) ?? folder(path) ?? clean(first(obj,["sessionTitle","session_title","session_name"]),maxLength:36)
        let result=clean(first(obj,["last_assistant_message","lastAssistantMessage","last_agent_message","taskTitle","task_title","summary"])) ?? (s == .agy ? agyResponse(obj):nil)
        let input=clean(first(obj,["lastUserInput","prompt","userPrompt","user_prompt"]),maxLength:48)
        let sid=s == .grok ? first(obj,["sessionId","session_id"]):nil
        let name=s == .agy ? "Antigravity" : s == .grok ? "Grok Build":"Claude Code"
        return Event(service:s,date:Date(),source:name,project:project,work:result ?? input,isRequest:result==nil && input != nil,session:sid,isStart:started)
    }
    static func web(_ s:Service,title:String?)->Event {
        let title=title?.replacingOccurrences(of:#"(?i)\s*[-–—|·]\s*(Claude|Grok)(?:\s*AI)?$"#,with:"",options:.regularExpression)
        var label=clean(title,maxLength:56)
        if ["grok","claude","new chat","新对话","新聊天"].contains(label?.lowercased() ?? ""){label=nil}
        return Event(service:s,date:Date(),source:s.title+" 网页版",work:label.map{"会话 · "+$0})
    }
}
