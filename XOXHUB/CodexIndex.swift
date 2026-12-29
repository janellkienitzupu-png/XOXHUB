import Foundation
import SQLite3

// The desktop client publishes its latest turn and unread marker independently of
// the session log. Read only those identifiers and basic thread metadata.
struct CodexPublication {
    let thread:String
    let turn:String
    let unread:Bool
    let file:URL
    let title:String?
    let folder:String?
}

struct CodexIndex {
    static let local=home.appendingPathComponent(".codex/state_5.sqlite")
    let database:URL

    private func query<T>(_ sql:String,_ parameter:String?,_ read:(OpaquePointer)->T)->T? {
        var connection:OpaquePointer?
        defer {sqlite3_close(connection)}
        guard sqlite3_open_v2(database.path,&connection,SQLITE_OPEN_READONLY,nil)==SQLITE_OK else{return nil}
        var query:OpaquePointer?
        defer {sqlite3_finalize(query)}
        guard sqlite3_prepare_v2(connection,sql,-1,&query,nil)==SQLITE_OK,let query else{return nil}
        guard let parameter else{return read(query)}
        return parameter.withCString {ptr in
            guard sqlite3_bind_text(query,1,ptr,-1,nil)==SQLITE_OK else{return nil}
            return read(query)
        }
    }
    private func string(_ stmt:OpaquePointer,_ i:Int32)->String? {
        guard let column=sqlite3_column_text(stmt,i) else{return nil}
        return String(cString:column)
    }
    func labels(_ id:String?)->(name:String?,cwd:String?) {
        guard let id,UUID(uuidString:id) != nil else{return (nil,nil)}
        return query("SELECT name,cwd FROM threads WHERE id=? LIMIT 1",id){q -> (String?,String?) in
            guard sqlite3_step(q)==SQLITE_ROW else{return (nil,nil)}
            return (string(q,0),string(q,1))
        } ?? (nil,nil)
    }
    func publications(since:Date)->[CodexPublication]? {
        let sql="""
        SELECT t.id, r.last_published_turn, r.first_unread_turn, t.rollout_path, t.name, t.cwd
        FROM threads t JOIN thread_read_receipts r ON r.thread_id=t.id
        WHERE t.archived=0 AND t.updated_at>=CAST(? AS INTEGER)
          AND t.source NOT LIKE '%subagent%' AND t.agent_role IS NULL
          AND r.last_published_turn IS NOT NULL
        ORDER BY t.updated_at ASC
        """
        return query(sql,String(Int(since.timeIntervalSince1970))){q in
            var rows=[CodexPublication]()
            while sqlite3_step(q)==SQLITE_ROW {
                guard let id=string(q,0),UUID(uuidString:id) != nil,
                    let turn=string(q,1),!turn.isEmpty,let path=string(q,3),path.hasSuffix(".jsonl") else{continue}
                rows.append(CodexPublication(thread:id,turn:turn,unread:string(q,2)?.isEmpty==false,
                    file:URL(fileURLWithPath:path),title:string(q,4),folder:string(q,5)))
            }
            return rows
        }
    }
}

final class CodexPoller {
    let index:CodexIndex
    private var timer:DispatchSourceTimer?
    init(database:URL){index=CodexIndex(database:database)}
    func start(since:Date,deliver:@escaping ([CodexPublication])->Void) {
        guard timer==nil else{return}
        let timer=DispatchSource.makeTimerSource(queue:DispatchQueue(label:"local.codex.receipts",qos:.utility))
        let index=self.index
        let threshold=since.addingTimeInterval(-120)
        var previous=[String:String]()
        var first=true
        timer.setEventHandler {
            let recent=max(threshold,Date().addingTimeInterval(-600))
            guard let rows=index.publications(since:recent) else{return}
            var changed=[CodexPublication]()
            for item in rows {
                let key=item.turn+(item.unread ? "+":"-")
                if first || previous[item.thread] != key {changed.append(item)}
                previous[item.thread]=key
            }
            if first || !changed.isEmpty {
                DispatchQueue.main.async {deliver(changed)}
            }
            first=false
        }
        timer.schedule(deadline:.now(),repeating:.milliseconds(1500),leeway:.milliseconds(150))
        self.timer=timer
        timer.resume()
    }
    deinit {timer?.cancel()}
}
