import AppKit

// Exercise the actual running installation. Inspect geometry only, no screen
// capture or access to titles, window contents, or answers from other apps.
func failCheck(_ message:String)->Never {
    FileHandle.standardError.write(Data((message+"\n").utf8));exit(1)
}
let args=CommandLine.arguments
guard args.count==2 || args.count==5 else{failCheck("Expected app path and optionally the test binary, conversation and step")}
let home=FileManager.default.homeDirectoryForCurrentUser
let listener=home.appendingPathComponent("Library/Application Support/Tide/Listener.pid")
let app=URL(fileURLWithPath:args[1]).standardizedFileURL
let exe=app.appendingPathComponent("Contents/MacOS/XOXHUB")
guard let value=try? String(contentsOf:listener,encoding:.utf8),let pid=Int32(value),pid>1,
      let client=NSRunningApplication(processIdentifier:pid),client.executableURL?.standardizedFileURL.path==exe.path else{failCheck("Launch this installation first")}
func visible()->Bool {
    let info=CGWindowListCopyWindowInfo([.optionOnScreenOnly,.excludeDesktopElements],kCGNullWindowID) as? [[String:Any]] ?? []
    return info.contains{row in
        guard (row[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value==pid,
              let rect=row[kCGWindowBounds as String] as? [String:Any] else{return false}
        return (rect["Width"] as? NSNumber)?.intValue==296 && (rect["Height"] as? NSNumber)?.intValue==74
    }
}
guard !visible() else{failCheck("Another banner already visible")}
let proc=Process()
let input=Pipe()
proc.standardInput=input
if args.count==2 {
    proc.executableURL=exe;proc.arguments=["--finished","agy"]
} else {
    proc.executableURL=URL(fileURLWithPath:args[2])
    proc.arguments=["--gravity-replay",args[3],args[4],"--deliver"]
}
try proc.run()
if args.count==2 {
    let message:[String:Any]=["hookEventName":"Stop","error":"","fullyIdle":true,"terminationReason":"NO_TOOL_CALL",
                              "executionNum":0,"continuationActive":false,"conversationId":UUID().uuidString,
                              "projectName":"测试","summary":"Antigravity 完成提醒验收"]
    try input.fileHandleForWriting.write(contentsOf:JSONSerialization.data(withJSONObject:message))
}
try input.fileHandleForWriting.close()
proc.waitUntilExit()
guard proc.terminationStatus==0 else{failCheck("Delivery failed")}
let start=Date()
var first:Date?
var ended:Date?
while Date().timeIntervalSince(start)<9 {
    if visible() {
        if ended != nil {failCheck("Duplicate alert")}
        if first==nil {first=Date();print("PASS visible 296 x 74 alert for installed PID",pid)}
    } else if first != nil && ended==nil {ended=Date()}
    if first==nil && Date().timeIntervalSince(start)>3 {failCheck("No alert in 3 s")}
    Thread.sleep(forTimeInterval:0.12)
}
guard let first,let ended,!client.isTerminated else{failCheck("Banner did not close or client quit")}
print("PASS one alert. Visible for",String(format:"%.1f",ended.timeIntervalSince(first)),"seconds. Client still active.")
