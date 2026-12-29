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
    init?(_ link:String,service:Service) {
        guard let m=link.captures(#"^https://(?:www\.)?(?:x|twitter)\.com/([a-z0-9_]{1,15})/status/([1-9][0-9]{14,19})\z"#),
              let number=UInt64(m[2]) else{return nil}
        let name=m[1].lowercased()
        let authors:[String]
        switch service {
        case .codex: authors=["openai","openaidevs","thsottiaux"]
        case .agy: authors=["antigravity","googleaidevs","_mohansolo"]
        case .claude: authors=["anthropicai","claudeai","claudedevs","bcherny"]
        case .grok: authors=["grok","xai","bot","spacexsi"]
        }
        guard authors.contains(name) else{return nil}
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
              let html=object["html"] as? String,let paragraph=html.captures(#"<p(?:\s[^>]*)?>([\s\S]*?)</p>"#)?[1]
        else{return nil}
        // Only parse text. Do not load scripts, quoted posts or linked content.
        let body=paragraph.replacingOccurrences(of:#"<[^>]*>"#,with:" ",options:.regularExpression)
            .replacingOccurrences(of:"&#39;",with:"'").replacingOccurrences(of:"&apos;",with:"'")
            .replacingOccurrences(of:"’",with:"'").replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression)
            .trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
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

    func forecast(_ body:String)->PublicReset? {
        guard body.captures(#"\b(?:no|not|never|won't|can't|don't|isn't|if|unless|might|may(?! [0-9])|possibly|hopefully|cancel\w*|postpone\w*|delay\w*|already|redeem\w*|cards?|banked|passwords?|servers?|conversations?|tokens?|credits?|daily|weekly refresh|scheduled maintenance)\b|\?"#)==nil,
              body.captures(#"\b(?:(?:we(?:'ll| will|'re| are)|going to|will|are) (?:be )?reset(?:ting)?|(?:usage |rate )?limits? (?:will |are going to )?(?:be )?reset(?:ting)?|(?:another|next|an extra|a new|ship a) reset|reset (?:lands|landing|will land))\b"#) != nil
        else{return nil}
        var reset=PublicReset(state:.announced,post:permalink)
        if let time=OfficialPage.absoluteTime(body) ?? localClock(body) {
            reset.end=time
            return reset
        }
        if let relative=body.captures(#"\breset(?:ting)?\b[^.!?]{0,60}?\b(in|within) (?:the next )?([1-9][0-9]?) (hours?|minutes?)\b"#),
           let count=Double(relative[2]), body.captures(#"\b(?:today|tomorrow|and [0-9]|or [0-9])\b"#)==nil {
            reset.start=relative[1]=="within" ? posted:nil
            reset.end=posted.addingTimeInterval(count*(relative[3].hasPrefix("hour") ? 3600:60))
            return reset
        }
        // A relative day without a clock is a range, not a scheduled instant.
        // Do not assume a time zone for an unfamiliar announcement.
        guard let day=body.captures(#"\breset(?:ting)?\b[^.!?]{0,65}?\b(today|tomorrow)\b"#)?[1],
              !(body.contains("today") && body.contains("tomorrow")),
              body.captures(#"\b(?:morning|afternoon|evening|noon|midnight|tonight|after|before|by|utc|gmt|est|et|cet)\b|\d"#)==nil,
              author=="thsottiaux" || body.captures(#"\b(?:pt|pst|pdt|pacific time)\b"#) != nil else{return reset}
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(identifier:"America/Los_Angeles")!
        guard let start=cal.date(byAdding:.day,value:day=="tomorrow" ? 1:0,to:cal.startOfDay(for:posted)),
              let next=cal.date(byAdding:.day,value:1,to:start) else{return reset}
        reset.start=start;reset.end=next.addingTimeInterval(-0.001)
        reset.pacificDay=true
        return reset
    }
    // A post may give a clock without a date ("tomorrow by 4pm PST").
    // Resolve the day in the stated zone, never in the computer's zone.
    func localClock(_ body:String)->Date? {
        let pattern=#"\b(1[0-2]|[1-9])(?::([0-5]\d))?\s*(am|pm)\s+(pt|pst|pdt|utc|gmt|et|est|edt)\b"#
        guard let parts=body.captures(pattern),let hour=Int(parts[1]),
              body.captures(#"\b(?:20\d\d|monday|tuesday|wednesday|thursday|friday|saturday|sunday|next week|yesterday|until|after)\b"#)==nil,
              body.replacingOccurrences(of:pattern,with:"",options:.regularExpression).captures(pattern)==nil,
              let tz=OfficialPage.zone(parts[4]) else{return nil}
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=tz
        let tomorrow=body.contains("tomorrow")
        let today=body.contains("today")
        guard tomorrow != today,let day=cal.date(byAdding:.day,value:tomorrow ? 1:0,to:posted) else{return nil}
        let h=hour%12+(parts[3]=="pm" ? 12:0)
        guard let time=cal.date(bySettingHour:h,minute:Int(parts[2]) ?? 0,second:0,of:day,matchingPolicy:.strict),
              cal.isDate(time,inSameDayAs:day) else{return nil}
        return time
    }
}
