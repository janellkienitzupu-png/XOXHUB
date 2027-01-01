import Foundation

private func timelineFixture(_ tweets:[Dict])->Data {
    let entries=tweets.map{["content":["tweet":$0]]}
    let raw:Dict=["props":["pageProps":["timeline":["entries":entries]]]]
    let body=String(decoding:try! JSONSerialization.data(withJSONObject:raw),as:UTF8.self)
    return Data(("<script id=\"__NEXT_DATA__\">"+body+"</script>").utf8)
}

// Exercise actual URLSession failures, throttling and recovery without network
// access or a real-time pause. Each request is completed before the next one.
private final class DiscoveryURL:URLProtocol {
    static var authors=[String]()
    static var thread:Data?
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading() {
        let url=request.url!
        guard url.host=="syndication.twitter.com" else{
            client?.urlProtocol(self,didFailWithError:URLError(.notConnectedToInternet))
            return
        }
        Self.authors.append(url.lastPathComponent)
        let n=Self.authors.count
        if n==1 {client?.urlProtocol(self,didFailWithError:URLError(.timedOut));return}
        let headers=n==5 ? ["Retry-After":"240"]:nil
        let http=HTTPURLResponse(url:url,statusCode:n==5 ? 429:200,httpVersion:nil,headerFields:headers)!
        client?.urlProtocol(self,didReceive:http,cacheStoragePolicy:.notAllowed)
        let thread=url.lastPathComponent=="thsottiaux" ? Self.thread:nil
        client?.urlProtocol(self,didLoad:n==2 ? Data("malformed".utf8):thread ?? timelineFixture([]))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}

private final class DiscoveryPolling {
    let done=DispatchSemaphore(value:0)
    var results=[(Bool,String)]()
    func run(at now:Date) async {
        defer {done.signal()}
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil
        config.protocolClasses=[DiscoveryURL.self]
        let session=URLSession(configuration:config)
        defer {session.invalidateAndCancel()}
        DiscoveryURL.authors=[]
        let feed=PublicTimelines()
        func sample(_ offset:TimeInterval) async ->PublicTimelines.Batch {
            await feed.sample(using:session,clock:{now.addingTimeInterval(offset)})
        }
        let mixed=await sample(0)
        results.append((mixed.directOK==["claude","grok"],"timeout and bad X page do not suppress other services"))
        results.append((DiscoveryURL.authors.count==4,"bounded direct polling"))
        let rejected=await sample(60)
        let skipped=await sample(299)
        results.append((rejected.directOK.isEmpty && skipped.directOK.isEmpty && DiscoveryURL.authors.count==5,
                        "stop immediately on rate limit and obey Retry-After"))
        let recovered=await sample(300)
        results.append((recovered.directOK==["antigravity","claude","grok","codex"],
                        "resume with next service after a rate limit"))
        results.append((Set(DiscoveryURL.authors).count==9,"rotate accounts independently"))

        // Discovery needs both original bodies even when only the reply is in
        // the feed, and must not import the profile's text into the cache.
        let parent=(UInt64((Date().timeIntervalSince1970-120)*1000)-1288834974657) << 22
        let child=parent+1
        let root="https://x.com/thsottiaux/status/"
        DiscoveryURL.thread=timelineFixture([["user":["screen_name":"thsottiaux"],"id_str":String(child),
            "full_text":"5pm PST","in_reply_to_screen_name":"thsottiaux","in_reply_to_status_id_str":String(parent)]])
        defer {DiscoveryURL.thread=nil}
        let transport=ResetTransport()
        let catalog=await NoticeLinks.discover(using:transport,session:session,previous:nil)
        results.append((catalog.urls["codex"]==[root+String(child),root+String(parent)] && catalog.seen.isEmpty,
                        "direct thread discovers parent even if all indexes are offline"))
        let next=await NoticeLinks.discover(using:transport,session:session,previous:catalog)
        results.append((next.replyTo?[root+String(child)]==root+String(parent),"thread survives author rotation"))
        let encoded=try? JSONEncoder().encode(next)
        results.append((encoded?.range(of:Data("5pm PST".utf8))==nil && encoded != nil,"no profile text in the catalog"))
    }
}

func testDiscoveryUpgrade(_ check:(Bool,String)->Void)throws {
    let now=instant("2027-01-01T04:00:00Z")!
    let preview="2138509638547222619",reply="2138759663550452084"
    let root="https://x.com/thsottiaux/status/"
    func tweet(_ text:String,id:String=reply)->Dict {
        ["user":["screen_name":"ThSottiaux"],"id_str":id,"full_text":text]
    }
    func parse(_ tweets:[Dict])->PublicTimelines.Batch? {
        PublicTimelines.parse(timelineFixture(tweets),author:"thsottiaux",service:.codex,now:now)
    }
    for body in ["We've replenished everyone's Codex quota.","Codex limits are back to 100%.",
                 "We've restored full usage for all Codex users.","Codex 额度已全部恢复。",
                 "額度已補滿","利用上限がリセットされました","할당량을 초기화했습니다","Límites restablecidos."] {
        check(parse([tweet(body)])?.posts.first?.permalink==root+reply,"find paraphrased candidate "+body)
    }
    check(parse([tweet("New feature")])?.directOK==["codex"],"valid timeline with no related post is readable")
    check(parse([[:]])==nil,"bad timeline schema is not an empty feed")
    check(parse([tweet("5pm PST")])?.posts.isEmpty==true,"unrelated clock is not a candidate")
    var child=tweet("5pm PST")
    child["in_reply_to_screen_name"]="thsottiaux"
    child["in_reply_to_status_id_str"]=preview
    let pair=parse([child,child,tweet("Tomorrow = Reset",id:preview)])
    check(pair?.posts.count==2 && pair?.replyTo[root+reply]==root+preview,"same-author reply with explicit parent, deduplicated")
    var implicit=child
    implicit["full_text"]="It's here!"
    check(parse([implicit,tweet("Tomorrow = Reset",id:preview)])?.posts.count==2,"thread context admits novel wording")
    check(parse([implicit,tweet("New colors",id:preview)])?.posts.isEmpty==true,"unrelated thread stays out")
    child["in_reply_to_screen_name"]="openai"
    check(parse([child])?.posts.isEmpty==true,"no cross-author thread inference")
    child["in_reply_to_screen_name"]="thsottiaux"
    child["in_reply_to_status_id_str"]=reply
    check(parse([child])?.posts.isEmpty==true,"ignore circular or reversed reply")
    check(PublicTimelines.retryDelay("Fri, 01 Jan 2027 04:05:00 GMT",at:now)==300,"Retry-After HTTP date")
    check(PublicTimelines.retryDelay("invalid",at:now)==nil,"malformed throttle header uses default backoff")
    func index(_ body:String)->NoticeLinks.IndexPage? {
        try? NoticeLinks.parse(Data(body.utf8),target:.codex)
    }
    let empty=#"{"initialProductHistory":[0,{"id":[0,"codex"],"history":[0,{"pendingResetActions":[1,[]]}]}]}"#
        .replacingOccurrences(of:"\"",with:"&quot;")
    check(index("<html>Verify you are human</html>")==nil,"challenge page does not confirm an empty index")
    check(index("<div props=\""+empty+"\"></div>") != nil,"valid empty product history is readable")
    check(index("<div props=\""+empty.replacingOccurrences(of:"codex",with:"claude")+"\"></div>")==nil,
          "another product's empty history is not evidence")
    check(index("https://x.com/claudeai/status/"+preview)==nil,"wrong product link cannot validate an index")
    check(index(root+preview)?.links[.codex]?.contains(root+preview)==true,"trusted links survive a redesigned index")
    let polling=DiscoveryPolling()
    Task.detached {await polling.run(at:now)}
    guard polling.done.wait(timeout:.now()+10) == .success else{throw Issue("Timed out in discovery test")}
    for (yes,label) in polling.results {check(yes,label)}
}
