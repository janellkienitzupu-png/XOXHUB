import Foundation

// The test session has no path to a real network. Vary the reply to the
// same URL to exercise the actual request and revalidation code end to end.
private final class FixtureURL:URLProtocol {
    struct Reply {
        let code:Int
        let headers:[String:String]
        let body:String
    }
    static var reply=Reply(code:200,headers:[:],body:"")
    static var last:URLRequest?
    override class func canInit(with request:URLRequest)->Bool {true}
    override class func canonicalRequest(for request:URLRequest)->URLRequest {request}
    override func startLoading() {
        Self.last=request
        let r=Self.reply
        let http=HTTPURLResponse(url:request.url!,statusCode:r.code,httpVersion:nil,headerFields:r.headers)!
        client?.urlProtocol(self,didReceive:http,cacheStoragePolicy:.notAllowed)
        if !r.body.isEmpty {client?.urlProtocol(self,didLoad:Data(r.body.utf8))}
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading(){}
}

private final class TransportChecks {
    var results=[(Bool,String)]()
    let done=DispatchSemaphore(value:0)

    func run() async {
        defer {done.signal()}
        let config=URLSessionConfiguration.ephemeral
        config.urlCache=nil
        config.protocolClasses=[FixtureURL.self]
        let session=URLSession(configuration:config)
        defer {session.invalidateAndCancel()}
        let pages=ValidatedPages<String>()
        let url=URL(string:"https://example.invalid/official")!
        let modified="Wed, 30 Dec 2026 09:00:00 GMT"
        let tags=["ETag":"W/\"notice-1\"","Last-Modified":modified]
        var parses=0
        func check(_ yes:Bool,_ label:String){results.append((yes,label))}
        func load(_ code:Int,_ headers:[String:String],_ text:String="",at target:URL?=nil,until:Date = .distantFuture) async ->String? {
            FixtureURL.reply = .init(code:code,headers:headers,body:text)
            return try? await pages.read(target ?? url,using:session) {data in
                parses+=1
                guard let body=String(data:data,encoding:.utf8),body != "broken" else{throw Issue("malformed")}
                return body
            } expires: {_ in until}
        }
        func sent(_ name:String)->String? {FixtureURL.last?.value(forHTTPHeaderField:name)}
        let first=await load(200,tags,"old")
        check(first=="old" && sent("If-None-Match")==nil,"cold request")
        let hit=await load(304,[:])
        check(hit=="old" && parses==1,"304 reuses parsed output")
        check(sent("If-None-Match")==tags["ETag"] && sent("If-Modified-Since")==modified,"send both validators")
        let fresh=await load(200,["ETag":"\"v2\""],"new")
        check(fresh=="new" && parses==2,"200 with changed content is visible immediately")
        let isolated=await load(304,[:],at:URL(string:"https://example.invalid/other")!)
        check(isolated==nil && sent("If-None-Match")==nil,"do not transfer validators between sources")
        let error=await load(503,[:])
        check(error==nil && sent("If-None-Match")=="\"v2\"" && sent("If-Modified-Since")==nil,"outage not treated as successful verification")
        let malformed=await load(200,tags,"broken")
        let afterError=await load(304,[:])
        check(malformed==nil && afterError==nil && sent("If-None-Match")==nil,"never validate a malformed update")
        _=await load(200,["ETag":"\"v3\"","Cache-Control":"private, no-store"],"do not store")
        let forbidden=await load(304,[:])
        check(forbidden==nil && sent("If-None-Match")==nil,"honor no-store")
        _=await load(200,tags,"expired",until:.distantPast)
        let next=await load(200,[:],"next")
        check(next=="next" && sent("If-None-Match")==nil,"expired announcement forces fresh parse")
        let standard=await load(200,[:],"now")
        check(standard=="now" && sent("If-Modified-Since")==nil,"source without validators is always read")
    }
}
func testTransport(_ check:(Bool,String)->Void)throws {
    let t=TransportChecks()
    Task.detached {await t.run()}
    guard t.done.wait(timeout:.now()+10) == .success else{throw Issue("Timed out in isolated transport test")}
    for (yes,label) in t.results {check(yes,label)}
}
