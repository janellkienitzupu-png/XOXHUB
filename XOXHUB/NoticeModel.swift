import Foundation
import CryptoKit

// Only these four labels can cross the model boundary. Dates, provider,
// author, and the identity of a replied-to post always come from the source.
enum NoticeLabel:String,Codable {
    case completed="Completed",future="Future",cancelled="Cancelled",other="Other"
}

struct LocalNoticeModel {
    let folder:URL
    var binary:URL {folder.appendingPathComponent("llama-completion")}
    var weights:URL {folder.appendingPathComponent("Qwen3-0.6B-Q8_0.gguf")}
    var installed:Bool {files.isExecutableFile(atPath:binary.path) && files.isReadableFile(atPath:weights.path)}

    // A one-shot subprocess, without a shell, listener, cloud fallback, or
    // shared chat history. A small CPU budget also works without Metal.
    func predict(_ text:String)->NoticeLabel? {
        guard installed,text.utf8.count<=1400,!text.contains("<|"),!text.contains("\0") else{return nil}
        let prompt="""
        <|im_start|>system
        Classify the text below. What happened to the users' quota? Only output one word.
        Cancelled = refill canceled, called off, postponed or put on hold.
        Future = users WILL receive a new quota at a future time or date.
        Completed = quota already restored, topped up or back to 100%, available now.
        Other = not a quota reset, question, manual offer or uncertain.
        /no_think<|im_end|>
        <|im_start|>user
        Announcement: \(text)<|im_end|>
        <|im_start|>assistant
        <think>

        </think>

        Category:
        """
        let process=Process(),output=Pipe()
        process.executableURL=binary
        process.currentDirectoryURL=folder
        process.environment=["PATH":"/usr/bin:/bin","LC_ALL":"C","HOME":folder.path]
        process.standardInput=FileHandle.nullDevice
        process.standardError=FileHandle.nullDevice
        process.standardOutput=output
        process.arguments=["-m",weights.path,"--offline","--device","none","-ngl","0","-tb","3",
                           "-c","2048","-n","5","-t","3","--grammar",
                           #"root ::= " " ("Cancelled" | "Completed" | "Future" | "Other")"#,
                           "--temp","0","--no-display-prompt","--no-conversation","--no-warmup",
                           "--no-escape","--color","off","-p",prompt]
        do {try process.run()} catch {return nil}
        let timeout=DispatchWorkItem {if process.isRunning {process.terminate()}}
        DispatchQueue.global().asyncAfter(deadline:.now()+8,execute:timeout)
        defer {timeout.cancel()}
        let data=output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus==0,data.count<80 else{return nil}
        let text=String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines)
        let suffix=" [end of text]"
        return NoticeLabel(rawValue:text.hasSuffix(suffix) ? String(text.dropLast(suffix.count)):text)
    }
}

// Serializing the work keeps at most one model in memory. Independent of
// HTTP validators: a cached label never permits reuse of an unverified post.
// All mutable state below is confined to queue, including the test counter.
final class NoticeClassifier: @unchecked Sendable {
    static let local=LocalNoticeModel(folder:support.appendingPathComponent("NoticeModel"))
    static let shared=NoticeClassifier(cache:support.appendingPathComponent("NoticeLabels.json"),predict:local.predict)
    struct Record:Codable {
        let label:NoticeLabel
        let at:Date
    }
    private let queue=DispatchQueue(label:"XOXHUB.notice.model",qos:.utility)
    private let cache:URL?
    private let predict:(String)->NoticeLabel?
    private var labels=[String:Record]()
    private var failures=0
    private var retryAfter=Date.distantPast
    private var starts=[Date]()
    private var count=0
    var runs:Int {queue.sync{count}}
    init(cache:URL?=nil,predict:@escaping (String)->NoticeLabel?) {
        self.cache=cache;self.predict=predict
        if let cache,let data=try? Data(contentsOf:cache),data.count<100_000,
           let saved=try? JSONDecoder().decode([String:Record].self,from:data) {labels=saved}
    }
    func classify(source:String,text:String,now:Date) async ->NoticeLabel? {
        guard !text.isEmpty,text.utf8.count<=1400 else{return nil}
        let key=Data(SHA256.hash(data:Data(("v2\n"+source+"\n"+text).utf8))).base64EncodedString()
        return await withCheckedContinuation {continuation in
            queue.async {continuation.resume(returning:self.lookup(key,text,now))}
        }
    }
    private func lookup(_ key:String,_ text:String,_ now:Date)->NoticeLabel? {
        if let hit=labels[key],(-300...86400*90).contains(now.timeIntervalSince(hit.at)) {return hit.label}
        starts.removeAll{now.timeIntervalSince($0)>54}
        guard now>=retryAfter,starts.count<5 else{return nil}
        starts.append(now);count+=1
        guard let label=predict(text) else{
            failures=min(5,failures+1)
            retryAfter=now.addingTimeInterval(60*Double(1 << (failures-1)))
            return nil
        }
        failures=0
        if labels.count>=128 {labels=Dictionary(uniqueKeysWithValues:labels.sorted{$0.value.at>$1.value.at}.prefix(127).map{($0.key,$0.value)})}
        labels[key]=Record(label:label,at:now)
        if let cache,let data=try? JSONEncoder().encode(labels) {try? save(data,to:cache)}
        return label
    }
    func retrying() async ->Bool {
        await withCheckedContinuation {c in queue.async {c.resume(returning:self.retryAfter>Date())}}
    }
}
