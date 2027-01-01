import Foundation

// Independent, offline rounds. Fixtures pass through original-message
// verification, context linking, rules, and the installed inference engine.
private struct Challenge:Decodable {
    let service:Service
    let parent:String?
    let text:String
    let linked:Bool?
    let fault:String?
    let want:String
    let end:String?

    func sample(_ number:Int,using ai:NoticeClassifier,faulty:Bool) async ->String {
        let now=instant(parent==nil ? "2027-01-01T04:00:00Z":"2027-01-01T18:01:00Z")!
        let author=service == .agy ? "antigravity":OfficialPost.authors(service)[0]
        func url(secondsAgo:Int)->String {
            let ms=UInt64(now.timeIntervalSince1970-Double(secondsAgo))*1000
            let id=((ms-1288834974657) << 22)+UInt64(number)
            return "https://x.com/"+author+"/status/"+String(id)
        }
        let key=service.radarID,main=url(secondsAgo:3660),child=url(secondsAgo:60)
        let links=NoticeLinks(urls:[key:parent != nil ? [main,child]:[child]],seen:[key],
                              replyTo:linked==true ? [child:main]:nil)
        let review=await links.review(service,expected:false,now:now,classifier:ai){post in
            let body=post.permalink==main ? self.parent! : self.text
            var raw:Dict=["provider_name":"X","provider_url":"https://x.com","author_url":"https://x.com/"+author,
                          "url":post.permalink,"html":"<blockquote><p>"+body+"</p></blockquote>"]
            if faulty {
                switch fault {
                case "offline":return nil
                case "author":raw["author_url"]="https://x.com/untrusted"
                case "source":raw["url"]=main
                case "missing":raw.removeValue(forKey:"html")
                case "provider":raw["provider_url"]="https://example.invalid"
                default:break
                }
            }
            guard let data=try? JSONSerialization.data(withJSONObject:raw) else{return nil}
            return post.text(data,at:now,allowReply:linked==true && post.permalink==child)
        }
        let entry=review.entry
        if review.withdrawn,review.terminal != nil,entry.end==nil {return "withdrawn"}
        if review.update?.kind == .automatic,review.terminal != nil,entry.end==nil {return "completed"}
        if entry.state == .failed,review.terminal==nil {return "failed"}
        if entry.state == .announced {
            guard let end=entry.end else{return "unspecified"}
            return "future "+ISO8601DateFormatter().string(from:end)
        }
        if entry.state == .unverified {return "uncertain"}
        return "other"
    }
}

private final class ChallengeRunner {
    let done=DispatchSemaphore(value:0)
    var failures=0
    func run(_ cases:[Challenge],_ model:LocalNoticeModel) async {
        defer {done.signal()}
        let ai=NoticeClassifier(predict:model.predict)
        for (index,q) in cases.enumerated() {
            let start=ai.runs
            let failure=q.fault==nil ? nil:await q.sample(index,using:ai,faulty:true)
            let blocked=failure==nil || (failure=="failed" && ai.runs==start)
            let expected=q.want+(q.end.map{" "+$0} ?? "")
            let answer=await q.sample(index,using:ai,faulty:false)
            let count=ai.runs
            let repeatAnswer=await q.sample(index,using:ai,faulty:false)
            let success=blocked && expected==answer && repeatAnswer==answer && ai.runs==count
            print(success ? "PASS":"FAIL",index+1,q.service.title,"expected",expected,"actual",answer,
                  "fault",failure ?? "-","inferences",count-start,"repeat",ai.runs-count)
            if !success {failures+=1}
        }
        if ai.runs==0 {print("FAIL no model coverage");failures+=1}
        print("Cases",cases.count,"failures",failures,"inferences",ai.runs)
    }
}

func checkChallenges()throws {
    let args=CommandLine.arguments
    guard args.count==4 else{throw Issue("expected --notice-qa <fixture> <model folder>")}
    let model=LocalNoticeModel(folder:URL(fileURLWithPath:args[3]))
    guard model.installed else{throw Issue("Missing model")}
    let suite=ChallengeRunner()
    let cases=try JSONDecoder().decode([Challenge].self,from:Data(contentsOf:URL(fileURLWithPath:args[2])))
    guard Set(cases.map(\.text)).count==cases.count else{throw Issue("Duplicate question")}
    Task.detached {await suite.run(cases,model)}
    guard suite.done.wait(timeout:.now()+65) == .success,suite.failures==0 else{throw Issue("Failed round")}
}
