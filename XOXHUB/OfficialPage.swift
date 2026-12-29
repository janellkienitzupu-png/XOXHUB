import Foundation

extension Service {
    var resetInfo:String {
        switch self {
        case .codex:return "https://help.openai.com/en/articles/20001498-how-resets-work-in-codex"
        case .agy:return "https://antigravity.google/docs/plans/"
        case .claude:return "https://support.claude.com/en/articles/17007452-what-is-a-limit-reset"
        case .grok:return "https://docs.grok.com/x-subscription/usage-limits"
        }
    }
}

enum OfficialPage {
    // Only an explicit, dated automatic reset announcement qualifies. Ordinary
    // quota intervals, promotional end dates, and redemption deadlines do not.
    static func check(_ data:Data,service:Service,at now:Date)throws->PublicReset {
        guard data.count<2_000_000,var html=String(data:data,encoding:.utf8) else{throw Issue("官网格式有变")}
        html=html.replacingOccurrences(of:#"(?is)<(script|style|nav|footer)\b[^>]*>.*?</\1>"#,with:" ",options:.regularExpression)
        let blocks=try NSRegularExpression(pattern:#"(?is)<(?:p|li|h[1-4])\b[^>]*>(.{1,6000}?)</(?:p|li|h[1-4])>"#)
        var readable=false
        var earliest:PublicReset?
        for m in blocks.matches(in:html,range:NSRange(html.startIndex...,in:html)) {
            guard let r=Range(m.range(at:1),in:html) else{continue}
            let text=String(html[r]).replacingOccurrences(of:#"<[^>]*>"#,with:" ",options:.regularExpression)
                .replacingOccurrences(of:"&nbsp;",with:" ").replacingOccurrences(of:"&#39;",with:"'")
                .replacingOccurrences(of:#"\s+"#,with:" ",options:.regularExpression).lowercased()
            if text.contains("usage") || text.contains("quota") || text.contains("limit") {readable=true}
            guard text.contains("reset"),text.captures(#"\b(?:won't|not|no|cancel\w*|if|might|could|may(?! [0-9])|manual\w*|redeem\w*|expire\w*|card\w*|banked|example|password\w*|daily|weekly|regular|normally)\b|\?"#)==nil,
                  text.captures(#"\b(?:(?:we will|we'll|we are|we're) (?:automatically )?reset(?:ting)? (?:all |your |the |everyone's |codex |grok |claude |antigravity )*(?:usage|rate limits?|limits?|quotas?)|(?:usage|limits?|quotas?) will (?:be )?automatically reset|(?:automatic|global|one-time) reset (?:will (?:happen|occur|take place|be applied)|is scheduled))\b"#) != nil,
                  let time=absoluteTime(text),time>now,time.timeIntervalSince(now)<86400*90 else{continue}
            if time<(earliest?.end ?? .distantFuture) {
                earliest=PublicReset(state:.announced,post:service.resetInfo,end:time)
            }
        }
        guard readable else{throw Issue("官网信息暂时无法读取")}
        return earliest ?? PublicReset(state:.none)
    }

    static func zone(_ label:String)->TimeZone? {
        let zones=["pt":"America/Los_Angeles","et":"America/New_York","pst":"Etc/GMT+8","pdt":"Etc/GMT+7",
                   "est":"Etc/GMT+5","edt":"Etc/GMT+4","utc":"UTC","gmt":"GMT"]
        return zones[label.lowercased()].flatMap{TimeZone(identifier:$0)}
    }

    // No machine-local date defaults. Require all calendar fields and a
    // supported timezone. Reject invalid dates and ambiguous multi-date offers.
    static func absoluteTime(_ text:String)->Date? {
        let pattern=#"\b(january|february|march|april|may|june|july|august|september|october|november|december)\s+(\d{1,2}),?\s+(20\d\d)\s*(?:at|,)?\s*(\d{1,2})(?::([0-5]\d))?\s*(am|pm)?\s+(pt|pdt|pst|utc|gmt|et|est|edt)\b"#
        guard let m=text.captures(pattern),let d=Int(m[2]),let y=Int(m[3]),var h=Int(m[4]),
              (text.replacingOccurrences(of:pattern,with:"",options:[.regularExpression,.caseInsensitive])).captures(#"\b20\d\d\b"#)==nil else{return nil}
        if !m[6].isEmpty {
            guard (1...12).contains(h) else{return nil}
            h=h%12+(m[6].lowercased()=="pm" ? 12:0)
        }
        var cal=Calendar(identifier:.gregorian)
        cal.locale=Locale(identifier:"en_US_POSIX")
        guard let zone=zone(m[7]),
              let i=cal.monthSymbols.firstIndex(where:{$0.lowercased()==m[1].lowercased()}) else{return nil}
        cal.timeZone=zone
        let fields=DateComponents(year:y,month:i+1,day:d,hour:h,minute:Int(m[5]) ?? 0)
        guard fields.isValidDate(in:cal) else{return nil}
        return cal.date(from:fields)
    }
}
