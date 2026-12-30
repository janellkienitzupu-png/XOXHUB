import Foundation
import SQLite3

func testGravity(_ check:(Bool,String)->Void)throws {
    var input:Dict=["hookEventName":"Stop","fullyIdle":true,"terminationReason":"NO_TOOL_CALL","error":"","executionNum":0,"continuationActive":false]
    check(Link.shouldNotify(.agy,input),"official Stop with empty error")
    for item:Any in [" ",NSNull()] {
        input["error"]=item;check(Link.shouldNotify(.agy,input),"empty error")
    }
    for item:Any in ["failure",["status":"error"],true] {
        input["error"]=item;check(!Link.shouldNotify(.agy,input),"actual error")
    }
    let root=URL(fileURLWithPath:"/private/tmp/tide-test-"+UUID().uuidString)
    defer {try? files.removeItem(at:root)}
    try ensure(root)
    let id=UUID().uuidString
    let file=root.appendingPathComponent("conversation_summaries.db")
    let log=GravityCompletions.transcript(root,id)
    let recent=Date().addingTimeInterval(-5)
    var db:OpaquePointer?
    defer {sqlite3_close(db)}
    guard sqlite3_open(file.path,&db)==SQLITE_OK else{throw Issue("test DB")}
    func run(_ sql:String)throws {
        guard sqlite3_exec(db,sql,nil,nil,nil)==SQLITE_OK else{throw Issue("fixture write")}
    }
    try run("""
    CREATE TABLE conversation_summaries(conversation_id,title,step_count,last_modified_time,
        status,not_fully_idle,killed,parent_conversation_id,nesting_depth,last_user_input_step_index);
    INSERT INTO conversation_summaries VALUES('\(id)','表单处理',31,strftime('%Y-%m-%d %H:%M:%f000+00:00','now'),
        'CASCADE_RUN_STATUS_IDLE',0,0,'',0,29);
    """)
    func write(_ step:Int=30,_ extra:Dict=[:])throws {
        var d:Dict=["type":"PLANNER_RESPONSE","status":"DONE","created_at":ISO8601DateFormatter().string(from:Date()),
                    "step_index":step,"content":"已完成表单检查"]
        d.merge(extra){_,new in new}
        try save(try JSONSerialization.data(withJSONObject:d)+Data([10]),to:log)
    }
    var reader=GravityCompletions(since:recent)
    check(reader.changes(file).isEmpty,"summary may arrive before transcript")
    try write(28)
    check(reader.changes(file).isEmpty,"previous step ignored")
    for change:Dict in [["type":"USER_INPUT"],["type":"ERROR_MESSAGE"],["status":"CANCELED"],["status":"RUNNING"],["tool_calls":[["name":"tool"]]]] {
        try write(30,change)
        check(reader.changes(file).isEmpty,"no premature finish")
    }
    try write()
    for (key,value,reset) in [("not_fully_idle","1","0"),("killed","1","0"),("parent_conversation_id","'root'","''"),
                              ("nesting_depth","1","0"),("status","'CASCADE_RUN_STATUS_RUNNING'","'CASCADE_RUN_STATUS_IDLE'")] {
        try run("UPDATE conversation_summaries SET "+key+"="+value)
        check(reader.changes(file).isEmpty,"inactive filter "+key)
        try run("UPDATE conversation_summaries SET "+key+"="+reset)
    }
    try run("ALTER TABLE conversation_summaries ADD COLUMN has_waiting_steps DEFAULT 1")
    check(reader.changes(file).isEmpty,"no completion for pending approval")
    try run("UPDATE conversation_summaries SET has_waiting_steps=0")
    guard let real=reader.changes(file).first else{throw Issue("missed verified final step")}
    check(real.service == .agy && real.threadName=="表单处理" && real.info=="已完成表单检查","recovered thread and summary")
    check(reader.changes(file).isEmpty,"same poll once")
    var fresh=GravityCompletions(since:Date().addingTimeInterval(1))
    check(fresh.changes(file).isEmpty,"startup must ignore old records")
    let store=Store()
    var hook=TaskInfo.hook(.agy,["conversationId":id])
    store.onEvent(hook);store.onEvent(real)
    check(store.log.count==1 && store.log[0].requestID==real.requestID,"early hook plus fallback once")
    let other=Store()
    other.onEvent(real);other.onEvent(hook)
    check(other.log.count==1,"late unkeyed hook once")
    hook.requestID=real.requestID
    other.onEvent(hook)
    check(other.log.count==1,"late keyed hook once")
    try run("UPDATE conversation_summaries SET step_count=33,last_user_input_step_index=31")
    try write(32,["tool_calls":[]])
    guard let next=reader.changes(file).first else{throw Issue("next response missed")}
    other.onEvent(next)
    check(other.log.count==2,"re-arm next turn in same second")
    try run("PRAGMA journal_mode=WAL;UPDATE conversation_summaries SET title='新标题'")
    check(GravityCompletions.turns(file,since:recent).first?.title=="新标题","live WAL snapshot")
    try run("PRAGMA wal_checkpoint(TRUNCATE)")
    let copy=root.appendingPathComponent("测试 快照.db")
    try files.copyItem(at:file,to:copy)
    check(GravityCompletions.turns(copy,since:recent).first?.title=="新标题" && !files.fileExists(atPath:copy.path+"-wal"),"checkpointed WAL without sidecars")
}

// Opt-in diagnosis of a user-selected turn only. Never print its title or text.
// --deliver explicitly sends a single labelled replay to the running local app.
func gravityReplay()throws {
    guard let i=arguments.firstIndex(of:"--gravity-replay"),arguments.count>=i+3,
          UUID(uuidString:arguments[i+1]) != nil,let step=Int(arguments[i+2]) else{throw Issue("expected conversation and final step")}
    let id=arguments[i+1]
    let file=home.appendingPathComponent(".gemini/antigravity/conversation_summaries.db")
    let start=Date().addingTimeInterval(-86400)
    var reader=GravityCompletions(since:start)
    guard let turn=GravityCompletions.turns(file,since:start,only:id).first,turn.step==step,
          var evt=reader.changes(file,only:id).first,evt.session==id,evt.threadName != nil,
          evt.requestID?.hasPrefix("agy-\(step)-")==true,reader.changes(file,only:id).isEmpty else{throw Issue("Selected turn no longer current or ineligible")}
    let store=Store()
    store.onEvent(evt)
    var duplicate=evt;duplicate.id=UUID();duplicate.gravityRecord=nil;store.onEvent(duplicate)
    guard store.log.count==1 else{throw Issue("duplicate")}
    print("Verified Antigravity final step",step,"at",fmt(turn.modified,"HH:mm:ss"),"one eligible alert, duplicate suppressed")
    if arguments.contains("--deliver") {
        guard Link.listening,Link.enabled(.agy) else{throw Issue("listener not linked")}
        evt.work="补发 · "+fmt(turn.modified,"HH:mm")+" 已完成，点按查看回复"
        try save(JSONEncoder().encode(evt),to:Link.events.appendingPathComponent(evt.id.uuidString+".json"))
        print("Submitted verified event to the local app")
    }
}
