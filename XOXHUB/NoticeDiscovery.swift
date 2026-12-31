import Foundation

// Public profile embeds are optional. A single rate-limit response pauses the
// entire timeline feed. The read-only oEmbed check runs independently.
actor PublicTimelines {
    private var retryAfter=Date.distantPast
    private var cursor=0
    private static let relevant=NoticeRule(#"\b(?:resets?|resetting|doubled|2x usage)\b|重置|双倍"#)

    static func posts(_ data:Data,author:String,service:Service,now:Date)->[OfficialPost] {
        guard data.count<3_000_000,let html=String(data:data,encoding:.utf8),
              let raw=html.captures(#"<script\b[^>]*\bid=["']__NEXT_DATA__["'][^>]*>([\s\S]*?)</script>"#)?[1],
              let props=json(Data(raw.utf8))?["props"] as? Dict,let page=props["pageProps"] as? Dict,
              let timeline=page["timeline"] as? Dict,let entries=timeline["entries"] as? [Dict] else{return []}
        return entries.prefix(40).compactMap { entry ->OfficialPost? in
            guard let content=entry["content"] as? Dict,let tweet=content["tweet"] as? Dict,
                  let user=tweet["user"] as? Dict,(user["screen_name"] as? String)?.lowercased()==author,
                  let id=tweet["id_str"] as? String,let text=(tweet["full_text"] ?? tweet["text"]) as? String,
                  relevant.matches(text),
                  let post=OfficialPost("https://x.com/"+author+"/status/"+id,service:service),
                  (-300...86400*10).contains(now.timeIntervalSince(post.posted)) else{return nil}
            return post
        }
    }

    func sample(using session:URLSession) async ->[OfficialPost] {
        guard Date()>=retryAfter else{return []}
        var results=[OfficialPost]()
        // Rotate one author per service and stop immediately on backpressure.
        defer {cursor+=1}
        for service in Service.allCases {
            let names=OfficialPost.authors(service)
            let name=names[cursor % names.count]
            let url=URL(string:"https://syndication.twitter.com/srv/timeline-profile/screen-name/"+name)!
            var request=URLRequest(url:url)
            request.timeoutInterval=4
            guard let (data,response)=try? await session.data(for:request),
                  let http=response as? HTTPURLResponse,http.url==url else{break}
            if http.statusCode==429 || http.statusCode==403 {
                let pause=http.value(forHTTPHeaderField:"Retry-After").flatMap(Double.init) ?? 1800
                retryAfter=Date().addingTimeInterval(max(55,pause))
                break
            }
            guard http.statusCode==200 else{continue}
            results+=Self.posts(data,author:name,service:service,now:Date())
        }
        return results
    }
}

// Only normalized permalinks survive discovery. Never accept other sites'
// quotations, timestamps, reset counts or inferred schedules.
struct NoticeLinks:Codable {
    var fetched=Date()
    var urls=[String:[String]]()
    var previews=[String:String]()
    var seen=[String]()

    // A page can mention any of the four platforms. Scan its text once and
    // group normalized permalinks, never copy the index's dates or captions.
    struct IndexPage {
        var links=[Service:Set<String>]()
        var preview:String?
    }
    private static let pattern=try! NSRegularExpression(pattern:#"(?i)https://(?:www\.)?(?:x|twitter)\.com/([a-z0-9_]{1,15})/status/\d{15,20}\b"#)
    private static let owners=Dictionary(uniqueKeysWithValues:Service.allCases.flatMap { s in
        OfficialPost.authors(s).map{($0,s)}
    })
    static func parse(_ data:Data,target:Service?)throws->IndexPage {
        guard !data.isEmpty,data.count<3_000_000,let raw=String(data:data,encoding:.utf8) else{throw Issue("索引无法读取")}
        let html=data.range(of:Data([92,47])) != nil ? raw.replacingOccurrences(of:#"\/"#,with:"/",options:.literal):raw
        let source=html as NSString
        var page=IndexPage()
        var seen=Set<String>()
        pattern.enumerateMatches(in:html,range:NSRange(location:0,length:source.length)) {match,_,_ in
            guard let match,
                  let owner=owners[source.substring(with:match.range(at:1)).lowercased()],
                  target==nil || target==owner else{return}
            let link=source.substring(with:match.range)
            guard seen.insert(link).inserted,let post=OfficialPost(link,service:owner) else{return}
            page.links[owner,default:[]].insert(post.permalink)
        }
        if let target {
            page.preview=ResetIndex.latest(data,service:target)?.permalink
        }
        return page
    }

    static func links(_ data:Data,service:Service,at now:Date)->[OfficialPost] {
        let links=(try? parse(data,target:nil))?.links[service] ?? []
        return links.compactMap{OfficialPost($0,service:service)}
            .filter{(-300...86400*90).contains(now.timeIntervalSince($0.posted))}
            .sorted{$0.id>$1.id}
    }

    static func discover(using client:ResetTransport,session:URLSession,previous:Self?) async ->Self {
        let mirrors=["https://resettoken.com/feed.xml","https://antigravity-resets.com/",
                     "https://airesetalert.com/","https://nextreset.net/zh/","https://www.ai-resets.com/"]
        var catalog=Self()
        var found=[String:Set<String>]()
        async let direct=client.timelines.sample(using:session)
        await withTaskGroup(of:(Service?,IndexPage?).self){group in
            func add(_ url:URL,target:Service?) {
                group.addTask {
                    let page=try? await client.indexes.read(url,using:session) {data in
                        try parse(data,target:target)
                    }
                    return (target,page)
                }
            }
            for service in Service.allCases {add(URL(string:service.radarLink)!,target:service)}
            for page in mirrors {add(URL(string:page)!,target:nil)}
            for await (target,page) in group {
                guard let page else{continue}
                if let key=target?.radarID {
                    catalog.seen.append(key)
                    catalog.previews[key]=page.preview
                }
                for (s,links) in page.links {found[s.radarID,default:[]].formUnion(links)}
            }
        }
        for post in await direct {found[post.service.radarID,default:[]].insert(post.permalink)}
        for s in Service.allCases {
            let key=s.radarID
            if let old=previous?.urls[key] {found[key,default:[]].formUnion(old)}
            if !catalog.seen.contains(key) {catalog.previews[key]=previous?.previews[key]}
            if let pending=catalog.previews[key] {found[key,default:[]].insert(pending)}
            let now=Date()
            catalog.urls[key]=found[key,default:[]].compactMap{OfficialPost($0,service:s)}
                .filter{(-300...86400*90).contains(now.timeIntervalSince($0.posted))}
                .sorted{$0.id>$1.id}.prefix(5).map(\.permalink)
        }
        return catalog
    }

    // Newest first. Neither an unrelated post nor a promotion should hide a
    // reset. An actual reset or cancellation supersedes older previews.
    struct Review {
        var unresolved:Bool
        var update:RecentNotice?
        var result:PublicReset?
        var withdrawn=false
        mutating func read(_ post:OfficialPost,body:String,now:Date) {
            guard result==nil,!withdrawn else{return}
            if post.cancels(body) {withdrawn=true;return}
            if let recent=post.recent(body,at:now) {
                if recent.kind == .automatic {
                    // A historical reset closes older forecasts, but should
                    // not displace a newer promotion or manual-reset bulletin.
                    if update==nil || now.timeIntervalSince(recent.published)<3600 {update=recent}
                    result=PublicReset(state:unresolved ? .unverified:.none)
                } else if update==nil {update=recent}
                return
            }
            let age=now.timeIntervalSince(post.posted)
            guard age<86400*10,var notice=post.forecast(body),notice.pending(now),
                  notice.end != nil || age<86400*2 else{return}
            notice.checked=now
            result=notice
        }
        var entry:PublicReset {
            result ?? PublicReset(state:withdrawn ? .none:unresolved ? .unverified:.none)
        }
    }

    func verify(_ s:Service,session:URLSession,expected:Bool?) async ->(PublicReset,RecentNotice?) {
        let key=s.radarID
        var candidates=Set(urls[key] ?? [])
        if let pending=previews[key] {candidates.insert(pending)}
        let posts=candidates.compactMap{OfficialPost($0,service:s)}.sorted{$0.id>$1.id}
        var review=Review(unresolved:expected==true || !seen.contains(key))
        for post in posts.prefix(6) {
            let now=Date()
            guard let (data,http)=try? await ResetTransport.fetch(URLRequest(url:post.embedURL),using:session),http.statusCode==200,
                  let body=post.text(data,at:now) else{
                if post.id==posts.first?.id || post.permalink==previews[key] {review.unresolved=true}
                continue
            }
            review.read(post,body:body,now:now)
            if review.result != nil || review.withdrawn {break}
        }
        var entry=review.entry
        if entry.state == .announced {entry.discovered=fetched}
        return (entry,review.update)
    }
}
