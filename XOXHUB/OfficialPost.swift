import Foundation

// A discovery service may suggest a public URL. It cannot supply the author,
// text, post time, time zone or deadline used to construct an announcement.
struct OfficialPost {
    let author:String
    let id:UInt64
    let posted:Date
    let service:Service
    var permalink:String {"https://x.com/\(author)/status/\(id)"}
    var embedURL:URL {
        URL(string:"https://publish.x.com/oembed?url=https%3A%2F%2Ftwitter.com%2F\(author)%2Fstatus%2F\(id)&omit_script=true&dnt=true")!
    }
    static func authors(_ service:Service)->[String] {
        switch service {
        case .codex:return ["thsottiaux","openai","openaidevs"]
        case .agy:return ["_mohansolo","antigravity","googleaidevs"]
        case .claude:return ["claudedevs","claudeai","anthropicai","bcherny"]
        case .grok:return ["grok","xai","bot","spacexsi"]
        }
    }
    private static let linkPattern=NoticeRule(#"^https://(?:www\.)?(?:x|twitter)\.com/([a-z0-9_]{1,15})/status/([1-9][0-9]{14,19})\z"#)
    private static let paragraph=NoticeRule(#"<p(?:\s[^>]*)?>([\s\S]*?)</p>"#)
    init?(_ link:String,service:Service) {
        guard let m=Self.linkPattern.captures(link),
              let number=UInt64(m[2]) else{return nil}
        let name=m[1].lowercased()
        guard Self.authors(service).contains(name) else{return nil}
        self.author=name;self.id=number;self.service=service
        // X Snowflake IDs preserve the original UTC posting time to the millisecond.
        posted=Date(timeIntervalSince1970:Double((number >> 22)+1288834974657)/1000)
    }

    func text(_ data:Data,at now:Date)->String? {
        guard data.count<100_000,let object=json(data),
              object["provider_name"] as? String == "X",
              object["provider_url"] as? String == "https://x.com",
              (object["author_url"] as? String)?.lowercased()=="https://x.com/"+author,
              (object["url"] as? String)?.lowercased()==permalink,
              now.timeIntervalSince(posted) >= -300, now.timeIntervalSince(posted)<86400*90,
              let html=object["html"] as? String,let paragraph=Self.paragraph.captures(html)?[1]
        else{return nil}
        // Only parse text. Do not load scripts, quoted posts or linked content.
        let body=OfficialPage.plainText(paragraph)
        // General company accounts must explicitly name the relevant product.
        let product=service == .agy ? "antigravity":service.rawValue
        if ["openai","openaidevs","googleaidevs","anthropicai","xai","spacexsi"].contains(author) && !body.contains(product) {return nil}
        if author=="_mohansolo" && !(body.contains("antigravity") || body.contains("gemini") || body.contains("agy")) {return nil}
        return body
    }

    func verify(_ data:Data,at now:Date)->PublicReset? {
        guard let body=text(data,at:now),now.timeIntervalSince(posted)<86400*10 else{return nil}
        return forecast(body)
    }

    private static let withdrawal=NoticeRule(#"\b(?:cancel(?:led|ed|ling|ing)|postponed|won't reset|no reset|not resetting|will not reset)\b|取消|延期|推迟|不再重置"#)
    private static let ambiguous=NoticeRule(#"\b(?:passwords?|servers?|cards?|banked|if|unless|not cancelle?d|not postponed)\b|[?？]|如果|重置卡|密码|未取消|没有取消"#)
    private static let rejected=NoticeRule(#"\b(?:no|not|never|won't|can't|don't|isn't|if|unless|might|maybe|could|may(?! [0-9])|possibly|hopefully|cancel\w*|postpone\w*|delay\w*|already|redeem\w*|manual\w*|claim your|use it|cards?|banked|passwords?|servers?|conversations?|tokens?|credits?|daily|monthly|every|regular(?:ly)?|normally|weekly refresh|scheduled maintenance|expires?|promo(?:tion)?|2x usage|doubled|yesterday)\b|[?？]|取消|延期|推迟|可能|不会|不再|未重置|每[日天周月]|如果|手动|兑换|双倍|重置卡|密码|已经|已重置"#)
    private static let recurring=NoticeRule(#"\b(?:weekly|five[- ]hour|5[- ]hour|rolling|scheduled|routine)\b"#)
    private static let exceptional=NoticeRule(#"\b(?:global|one[- ]time|extra|bonus|again|all users|everyone)\b"#)
    private static let short=NoticeRule(#"^[\p{So}\uFE0F\s]*(?:(?:codex|antigravity|claude|grok)\s*[:–-]?\s*)?(?:(?:today|tomorrow)[\s=:,–—-]+(?:we |we'll )?(?:reset|resetting)(?: again)?|(?:today|tomorrow)[\s=:,–—-]+(?:an? |another )?(?:global |extra |usage |quota |rate limit )?reset|(?:global |extra |usage |quota |rate limit )?reset(?: again)?[\s=:,–—-]+(?:today|tomorrow))(?: (?:pt|pst|pdt|utc|gmt))?[\s.!\p{So}\uFE0F]*$"#)
    private static let future=NoticeRule(#"\b(?:(?:today|tomorrow),? we reset(?: again)?|(?:we(?:'ll| will|'re| are)|going to|will|are) (?:be )?(?:automatically )?reset(?:ting)?|(?:usage |rate )?(?:limits?|quotas?) (?:will |are going to )?(?:be )?reset(?:ting)?|(?:another|next|an extra|a new|ship a|global|one-time) reset|reset (?:lands|landing|will land)|reset(?:ting)? (?:codex |antigravity |gemini |grok |claude )?(?:quota|usage|limits?) (?:again )?(?:tomorrow|today|at|in|within|on)|reset (?:tomorrow|today) (?:at|by|around)|(?:tomorrow|today)[:, ]+(?:at )?\d{1,2}(?::\d{2})?\s*(?:am|pm)?\s+(?:pt|pst|pdt|utc|gmt|et|est|edt)[ :,=—-]+reset\b|reset (?:in|within) \d+ (?:minutes?|hours?))\b"#)
    private static let chineseFuture=NoticeRule(#"(?:将|即将|计划于)[^。！？]{0,50}重置|^(?:明天|今天)\s*[=:：，, ]*\s*(?:额度)?重置[！。! ]*$"#)
    private static let relative=NoticeRule(#"\breset(?:ting)?\b[^.!?]{0,60}?\b(in|within) (?:the next )?([1-9][0-9]?) (hours?|minutes?)\b"#)
    private static let mixedRelative=NoticeRule(#"\b(?:today|tomorrow|and [0-9]|or [0-9])\b|\d:\d"#)
    private static let dayToken=NoticeRule(#"\b(?:today|tomorrow)\b|今天|明天"#)
    private static let uncertainDay=NoticeRule(#"\b(?:morning|afternoon|evening|noon|midnight|tonight|after|before|by|cet|cst|jst|ist|bst|aest|local time)\b|\d|上午|下午|晚上|之前|之后"#)
    private static let uncertainClock=NoticeRule(#"\b(?:20\d\d|monday|tuesday|wednesday|thursday|friday|saturday|sunday|next week|yesterday|until|after)\b|之后"#)

    func cancels(_ body:String)->Bool {
        (body.contains("reset") || body.contains("重置")) && Self.withdrawal.matches(body) && !Self.ambiguous.matches(body)
    }

    func forecast(_ text:String)->PublicReset? {
        var body=text.lowercased()
        guard body.contains("reset") || body.contains("重置") else{return nil}
        if body.contains("http") {body=body.replacingOccurrences(of:#"https?://\S+"#,with:"",options:.regularExpression)}
        if body.contains("weekly refresh") {
            body=body.replacingOccurrences(of:#"\bwithout changing (?:your |the )?weekly refresh(?: time)?\b"#,with:"",options:.regularExpression)
        }
        body=body.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !Self.rejected.matches(body),!Self.recurring.matches(body) || Self.exceptional.matches(body),
              Self.short.matches(body) || Self.future.matches(body) || Self.chineseFuture.matches(body) ||
              (OfficialPage.chineseAutomatic.matches(body) && (body.contains("明天") || body.contains("今天") || body.contains("20"))) else{return nil}
        var reset=PublicReset(state:.announced,post:permalink)
        if let time=OfficialPage.absoluteTime(body) {
            reset.deadlineOnly=OfficialPage.deadline.matches(body)
            reset.end=time
            return reset
        }
        if let relative=Self.relative.captures(body),let count=Double(relative[2]),!Self.mixedRelative.matches(body) {
            reset.deadlineOnly=relative[1]=="within"
            reset.start=relative[1]=="within" ? posted:nil
            reset.end=posted.addingTimeInterval(count*(relative[3].hasPrefix("hour") ? 3600:60))
            return reset
        }
        guard let day=Self.dayToken.captures(body)?.first,
              Self.dayToken.regex.numberOfMatches(in:body,range:NSRange(body.startIndex...,in:body))==1 else{return reset}
        let zone=OfficialPage.explicitZone(body)
        let inferred=author=="thsottiaux" && (day=="today" || day=="tomorrow") && !OfficialPage.hasZone(body)
        guard let tz=zone ?? (inferred ? OfficialPage.zone("pt"):nil) else{return reset}
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=tz
        let tomorrow=day=="tomorrow" || day=="明天"
        guard let start=cal.date(byAdding:.day,value:tomorrow ? 1:0,to:cal.startOfDay(for:posted)) else{return reset}
        // Never use an inferred zone for an exact clock.
        if zone != nil,!Self.uncertainClock.matches(body),
           let time=OfficialPage.atClock(body,on:cal.dateComponents([.year,.month,.day],from:start),in:tz) {
            reset.deadlineOnly=OfficialPage.deadline.matches(body)
            reset.end=time
            return reset
        }
        guard !Self.uncertainDay.matches(body),let next=cal.date(byAdding:.day,value:1,to:start) else{return reset}
        reset.start=start;reset.end=next.addingTimeInterval(-0.001)
        reset.pacificDay=inferred
        return reset
    }
}
