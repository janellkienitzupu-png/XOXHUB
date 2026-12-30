import Foundation
import SQLite3

// The desktop app can finish a turn without delivering a Stop callback. Only
// publish an idle top-level turn after its exact final step has reached disk.
struct GravityCompletions {
    static let editions=["antigravity","antigravity-ide","antigravity-cli"]
    let since:Date
    private var seen=[URL:[String:String]]()
    init(since:Date=Date()){self.since=since}

    struct Turn {
        let id:String
        let step:Int
        let title:String?
        let modified:Date
    }
    struct Reply {
        let step:Int
        let created:Date
        let summary:String?
        let modified:Date
        var key:String {"agy-\(step)-\(Int(created.timeIntervalSince1970))"}
    }
    static func transcript(_ root:URL,_ id:String)->URL {
        root.appendingPathComponent("brain/\(id)/.system_generated/logs/transcript.jsonl")
    }
    static func reply(_ file:URL)->Reply? {
        guard file.resolvingSymlinksInPath().standardizedFileURL.path==file.standardizedFileURL.path,
              let attr=try? file.resourceValues(forKeys:[.contentModificationDateKey,.isRegularFileKey]),
              attr.isRegularFile==true,let modified=attr.contentModificationDate,
              let handle=try? FileHandle(forReadingFrom:file) else{return nil}
        defer {try? handle.close()}
        guard let size=try? handle.seekToEnd(),size>0 else{return nil}
        let limit=512*1024
        do {try handle.seek(toOffset:size>limit ? size-UInt64(limit):0)} catch {return nil}
        guard let tail=try? handle.read(upToCount:limit),let last=tail.split(separator:10).last,
              let d=json(last),d["type"] as? String=="PLANNER_RESPONSE",d["status"] as? String=="DONE",
              d["tool_calls"]==nil || d["tool_calls"] is NSNull || (d["tool_calls"] as? [Any])?.isEmpty==true,
              let step=d["step_index"] as? Int,let created=instant(d["created_at"]) else{return nil}
        return Reply(step:step,created:created,summary:TaskInfo.clean(d["content"] as? String),modified:modified)
    }
    // Some macOS SQLite builds cannot read a checkpointed WAL database in
    // read-only mode until sidecar files exist. Use an immutable URI only for
    // a single query on a quiescent file, then recheck its generation.
    static func snapshot(_ file:URL)->Date? {
        guard !files.fileExists(atPath:file.path+"-wal"),
              !files.fileExists(atPath:file.path+"-journal") else{return nil}
        return try? file.resourceValues(forKeys:[.contentModificationDateKey]).contentModificationDate
    }
    static func open(_ file:URL,_ db:inout OpaquePointer?,snapshot:Date?)->Bool {
        if snapshot != nil {
            return sqlite3_open_v2(file.absoluteString+"?immutable=1",&db,SQLITE_OPEN_READONLY|SQLITE_OPEN_URI,nil)==SQLITE_OK
        }
        return sqlite3_open_v2(file.path,&db,SQLITE_OPEN_READONLY,nil)==SQLITE_OK
    }
    static func turns(_ file:URL,since:Date,only:String?=nil)->[Turn] {
        guard files.fileExists(atPath:file.path) else{return []}
        var db:OpaquePointer?
        defer {sqlite3_close(db)}
        let generation=snapshot(file)
        guard open(file,&db,snapshot:generation) else{return []}
        var schema:OpaquePointer?
        defer {sqlite3_finalize(schema)}
        guard sqlite3_prepare_v2(db,"PRAGMA table_info(conversation_summaries)",-1,&schema,nil)==SQLITE_OK else{return []}
        var columns=Set<String>()
        while sqlite3_step(schema)==SQLITE_ROW {
            if let col=sqlite3_column_text(schema,1) {columns.insert(String(cString:col))}
        }
        let flags=["has_waiting_steps","non_top_level","nesting_depth"].filter{columns.contains($0)}
            .map{" AND COALESCE(\($0),0)=0"}.joined()
        let sql="""
        SELECT conversation_id,title,step_count,last_modified_time FROM conversation_summaries
        WHERE status='CASCADE_RUN_STATUS_IDLE' AND COALESCE(not_fully_idle,0)=0
          AND COALESCE(killed,0)=0 AND COALESCE(parent_conversation_id,'')='' \(flags)
          AND step_count>last_user_input_step_index+1
          AND CAST(strftime('%s', last_modified_time) AS INTEGER)>=?1
          AND (?2 IS NULL OR conversation_id=?2)
        ORDER BY last_modified_time ASC
        """
        var q:OpaquePointer?
        defer {sqlite3_finalize(q)}
        guard sqlite3_prepare_v2(db,sql,-1,&q,nil)==SQLITE_OK else{return []}
        sqlite3_bind_int64(q,1,Int64(since.timeIntervalSince1970))
        if let only {
            guard UUID(uuidString:only) != nil else{return []}
            sqlite3_bind_text(q,2,only,-1,unsafeBitCast(-1,to:sqlite3_destructor_type.self))
        }
        var result=[Turn]()
        while sqlite3_step(q)==SQLITE_ROW {
            guard let raw=sqlite3_column_text(q,0),let timestamp=sqlite3_column_text(q,3) else{continue}
            let id=String(cString:raw)
            guard UUID(uuidString:id) != nil,
                  let date=instant(String(cString:timestamp).replacingOccurrences(of:" ",with:"T")) else{continue}
            let title=sqlite3_column_text(q,1).map{String(cString:$0)}
            result.append(Turn(id:id,step:Int(sqlite3_column_int(q,2))-1,title:title,modified:date))
        }
        if let generation,generation != snapshot(file) {return []}
        return result
    }
    mutating func changes(_ file:URL,only:String?=nil)->[Event] {
        let threshold=max(since,Date().addingTimeInterval(only==nil ? -900:-86400))
        var output=[Event]()
        for turn in Self.turns(file,since:threshold,only:only) {
            let stamp="\(turn.step)-\(turn.modified.timeIntervalSince1970)"
            guard seen[file]?[turn.id] != stamp,turn.modified>=threshold,
                  let last=Self.reply(Self.transcript(file.deletingLastPathComponent(),turn.id)),
                  last.modified>=threshold,last.step==turn.step else{continue}
            seen[file,default:[:]][turn.id]=stamp
            output.append(Event(service:.agy,date:Date(),source:"Antigravity",
                                work:last.summary ?? "点按查看本轮回复",session:turn.id,
                                threadName:TaskInfo.clean(turn.title,maxLength:48),requestID:last.key,gravityRecord:true))
        }
        return output
    }
    static func hookReply(_ obj:Dict)->(reply:Reply,title:String?)? {
        guard let id=obj["conversationId"] as? String,UUID(uuidString:id) != nil else{return nil}
        let supplied=obj["transcriptPath"] as? String
        for name in editions {
            let root=home.appendingPathComponent(".gemini/"+name)
            let path=transcript(root,id)
            guard supplied==nil || supplied==path.path,let last=reply(path),
                  abs(last.modified.timeIntervalSinceNow)<180 else{continue}
            let row=turns(root.appendingPathComponent("conversation_summaries.db"),
                          since:Date().addingTimeInterval(-180),only:id).first
            let title=row.flatMap{TaskInfo.clean($0.title,maxLength:48)}
            return (last,title)
        }
        return nil
    }
}
