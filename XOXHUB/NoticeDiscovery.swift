import Foundation

// X profile embeds provide candidate IDs and explicit reply relationships.
// Neither a profile snippet nor a timestamp alone verifies a reset.
actor PublicTimelines {
    struct Batch {
        var posts=[OfficialPost]()
        var replyTo=[String:String]()
        var directOK=[String]()
    }
    private var retryAfter=Date.distantPast
    private var delay:TimeInterval=60
    private var nextService=0
    private var cursor=[Service:Int]()
    // High recall here. OfficialPost still checks the original author and body.
    private static let relevant=NoticeRule(#"\b(?:resets?|resetting|doubled|2x usage|usage|quotas?|limits?|allowances?|replenish\w*|refills?|refilled|topped up|back (?:to|at) 100%|límites?|réinitialis\w*|restablecid\w*)(?!\w)|重置|双倍|雙倍|额度|額度|配额|配額|限额|限額|用量|リセット|利用上限|할당량|초기화"#)
    private static let followUp=NoticeRule(#"\b(?:done|live|now|landed|postponed|delayed|cancel\w*|p[sd]?t|e[sd]?t|utc|gmt)\b|\d(?:\s*[ap]m\b|:\d{2})|到账|已恢复|已完成|推迟|取消|延期|北京时间|太平洋时间"#)

    static func posts(_ data:Data,author:String,service:Service,now:Date)->[OfficialPost] {
        parse(data,author:author,service:service,now:now)?.posts ?? []
    }

    static func parse(_ data:Data,author:String,service:Service,now:Date)->Batch? {
        guard data.count<3_000_000,let html=String(data:data,encoding:.utf8),
              let raw=html.captures(#"<script\b[^>]*\bid=["']__NEXT_DATA__["'][^>]*>([\s\S]*?)</script>"#)?[1],
              let props=json(Data(raw.utf8))?["props"] as? Dict,let page=props["pageProps"] as? Dict,
              let timeline=page["timeline"] as? Dict,let entries=timeline["entries"] as? [Dict],
              OfficialPost.authors(service).contains(author) else{return nil}
        var valid=entries.isEmpty
        var batch=Batch()
        var seen=Set<UInt64>()
        var replies=[(child:OfficialPost,parent:OfficialPost)]()
        let prefix="https://x.com/"+author+"/status/"
        for entry in entries.prefix(40) {
            guard let content=entry["content"] as? Dict,let tweet=content["tweet"] as? Dict,
                  let user=tweet["user"] as? Dict,(user["screen_name"] as? String)?.lowercased()==author,
                  let id=tweet["id_str"] as? String,let text=(tweet["full_text"] ?? tweet["text"]) as? String,
                  let post=OfficialPost(prefix+id,service:service) else{continue}
            valid=true
            guard (-300...86400*10).contains(now.timeIntervalSince(post.posted)),
                  tweet["retweeted_status"] as? Dict == nil,seen.insert(post.id).inserted else{continue}
            let subject=relevant.matches(text)
            if (tweet["in_reply_to_screen_name"] as? String)?.lowercased()==author,
               let parentID=tweet["in_reply_to_status_id_str"] as? String,
               let parent=OfficialPost(prefix+parentID,service:service),parent.id<post.id,
               now.timeIntervalSince(parent.posted)<86400*10 {
                if !subject {
                    guard text.utf8.count<256 else{continue}
                    if !followUp.matches(text) {replies.append((post,parent));continue}
                }
                batch.replyTo[post.permalink]=parent.permalink
            } else if !subject {continue}
            batch.posts.append(post)
        }
        guard valid else{return nil}
        // A reply can precede its parent in the feed and contain no quota
        // terms at all. Pass it on only when its actual parent is a candidate.
        let roots=Set(batch.posts.map(\.id))
        for (child,parent) in replies where roots.contains(parent.id) {
            batch.replyTo[child.permalink]=parent.permalink
            batch.posts.append(child)
        }
        batch.directOK=[service.radarID]
        return batch
    }

    // Retry-After permits both delta seconds and an absolute HTTP date.
    static func retryDelay(_ header:String?,at now:Date)->TimeInterval? {
        guard let value=header?.trimmingCharacters(in:.whitespacesAndNewlines) else{return nil}
        if let seconds=UInt(value) {return TimeInterval(seconds)}
        let format=DateFormatter()
        format.locale=Locale(identifier:"en_US_POSIX")
        format.timeZone=TimeZone(secondsFromGMT:0)
        format.dateFormat="EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return format.date(from:value).map{max(0,$0.timeIntervalSince(now))}
    }

    func sample(using session:URLSession,clock:()->Date = Date.init) async ->Batch {
        var batch=Batch()
        guard clock()>=retryAfter else{return batch}
        // At most one request per service. On throttling resume with the next
        // service, so repeated early stops cannot starve the last accounts.
        let services=Service.allCases
        for _ in services {
            guard !Task.isCancelled else{return batch}
            let service=services[nextService]
            nextService=(nextService+1) % services.count
            let names=OfficialPost.authors(service)
            let index=cursor[service] ?? 0
            let name=names[index]
            cursor[service]=(index+1) % names.count
            let url=URL(string:"https://syndication.twitter.com/srv/timeline-profile/screen-name/"+name)!
            var request=URLRequest(url:url)
            request.timeoutInterval=4
            guard let (data,response)=try? await session.data(for:request),
                  let http=response as? HTTPURLResponse,http.url==url else{continue}
            let now=clock()
            let header=http.value(forHTTPHeaderField:"Retry-After")
            if http.statusCode==429 || http.statusCode==403 || (http.statusCode==503 && header != nil) {
                let pause=Self.retryDelay(header,at:now) ?? (http.statusCode==403 ? 1800:delay)
                retryAfter=now.addingTimeInterval(max(55,pause))
                delay=min(delay*2,1800)
                return batch
            }
            guard http.statusCode==200,let page=Self.parse(data,author:name,service:service,now:now) else{continue}
            batch.posts+=page.posts
            batch.replyTo.merge(page.replyTo){_,new in new}
            batch.directOK+=page.directOK
        }
        if !batch.directOK.isEmpty {delay=60}
        return batch
    }
}

// Only normalized permalinks and their relationships survive discovery. Never accept other sites'
// quotations, timestamps, reset counts or inferred schedules.
struct NoticeLinks:Codable {
    var fetched=Date()
    var urls=[String:[String]]()
    var previews=[String:String]()
    var seen=[String]()
    var directOK:[String]?
    var replyTo:[String:String]?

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
            do {page.preview=try ResetIndex.history(data,service:target)?.permalink}
            catch {
                // A redesigned page can still supply verifiable permalinks.
                // A successful HTTP response by itself says nothing about X.
                guard page.links[target]?.isEmpty==false else{throw error}
            }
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
        let batch=await direct
        catalog.directOK=batch.directOK
        for post in batch.posts {
            let key=post.service.radarID
            found[key,default:[]].insert(post.permalink)
            if let parent=batch.replyTo[post.permalink] {found[key,default:[]].insert(parent)}
        }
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
        let retained=Set(catalog.urls.values.flatMap{$0}).union(catalog.previews.values)
        let replies=(previous?.replyTo ?? [:]).merging(batch.replyTo){_,new in new}
        catalog.replyTo=replies.filter{retained.contains($0.key) && retained.contains($0.value)}
        return catalog
    }

    // Newest first. Neither an unrelated post nor a promotion should hide a
    // reset. An actual reset or cancellation supersedes older previews.
    struct Review {
        var unresolved:Bool
        var update:RecentNotice?
        var result:PublicReset?
        var withdrawn=false
        var terminal:OfficialPost?
        var failed=false
        var originalRead=false
        mutating func read(_ post:OfficialPost,body:String,now:Date) {
            apply(NoticeMeaning.literal(post,body,now),post:post,now:now)
        }
        mutating func apply(_ meaning:NoticeMeaning?,post:OfficialPost,now:Date) {
            guard result==nil,!withdrawn,let meaning else{return}
            switch meaning {
            case .withdrawn:withdrawn=true;terminal=post
            case .awaiting:result=PublicReset(state:.unverified,checked:now)
            case .bulletin(let recent):
                if recent.kind == .automatic {
                    terminal=post
                    if update==nil || now.timeIntervalSince(recent.published)<3600 {update=recent}
                    result=PublicReset(state:.none)
                } else if update==nil {update=recent}
            case .forecast(var notice):
                let age=now.timeIntervalSince(post.posted)
                guard age<86400*10,notice.pending(now),notice.end != nil || age<86400*2 else{return}
                notice.checked=now
                result=notice
            }
        }
        var entry:PublicReset {
            result ?? PublicReset(state:withdrawn ? .none:failed ? .failed:unresolved ? .unverified:.none)
        }
    }

    // Fetch an explicitly referenced parent only when the reply needs it.
    // Reuse its verified body during this pass, never across polling cycles.
    func review(_ s:Service,expected:Bool?,now:Date,classifier:NoticeClassifier?,
                fetch:(OfficialPost) async ->String?) async ->Review {
        let key=s.radarID
        var candidates=Set(urls[key] ?? [])
        if let pending=previews[key] {candidates.insert(pending)}
        let posts=candidates.compactMap{OfficialPost($0,service:s)}.sorted{$0.id>$1.id}.prefix(6)
        var review=Review(unresolved:expected==true)
        review.failed = !seen.contains(key) && directOK?.contains(key) != true
        var checked=Set<UInt64>(),verified=[UInt64:String]()
        func body(_ post:OfficialPost) async ->String? {
            if checked.insert(post.id).inserted {verified[post.id]=await fetch(post)}
            return verified[post.id]
        }
        for post in posts {
            guard let text=await body(post) else{
                if post.id==posts.first?.id || post.permalink==previews[key] {review.failed=true}
                continue
            }
            review.originalRead=true
            let standalone=post.namesProductIfRequired(text)
            var action=standalone ? NoticeMeaning.literal(post,text,now):nil
            var context:String?
            if action==nil,let parentURL=replyTo?[post.permalink],
               let parent=posts.first(where:{$0.permalink==parentURL && $0.author==post.author && $0.id<post.id}),
               let original=await body(parent),parent.namesProductIfRequired(original),
               post.posted.timeIntervalSince(parent.posted)<86400*2 {
                var topic=NoticeMeaning.literal(parent,original,now)
                if topic==nil {topic=await NoticeMeaning.semantic(parent,original,now:now,classifier:classifier)}
                if case .forecast(let prior)=topic {
                    context=original
                    action=NoticeMeaning.thread(post,text,parent:parent,original:original,prior:prior,now:now)
                }
            }
            if action==nil,standalone || context != nil {
                action=await NoticeMeaning.semantic(post,text,context:context,now:now,classifier:classifier)
            }
            review.apply(action,post:post,now:now)
            if review.result != nil || review.withdrawn {break}
        }
        if review.result?.state == .announced {review.result?.discovered=fetched}
        return review
    }

    func verify(_ s:Service,session:URLSession,expected:Bool?,classifier:NoticeClassifier?) async ->Review {
        await review(s,expected:expected,now:Date(),classifier:classifier) {post in
            guard let (data,http)=try? await ResetTransport.fetch(URLRequest(url:post.embedURL),using:session),
                  http.statusCode==200 else{return nil}
            return post.text(data,at:Date(),allowReply:replyTo?[post.permalink] != nil)
        }
    }
}
