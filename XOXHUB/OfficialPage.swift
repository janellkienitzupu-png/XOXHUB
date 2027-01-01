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

// Immutable compiled patterns are shared by concurrent page and X checks.
// Only fixed, source-controlled patterns are used here.
struct NoticeRule {
    // "Every user" is an audience. Only a frequency is a routine cycle.
    static let everyPeriod=#"every(?: single| other)?(?: [a-z0-9-]+){0,2} (?:seconds?|minutes?|hours?|days?|weeks?|months?|years?|morning|night|midnight|monday|tuesday|wednesday|thursday|friday|saturday|sunday|\d+[hdwm])"#
    let regex:NSRegularExpression
    init(_ pattern:String) {regex=try! NSRegularExpression(pattern:pattern,options:.caseInsensitive)}
    func matches(_ s:String)->Bool {
        regex.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)) != nil
    }
    func captures(_ s:String)->[String]? {
        guard let m=regex.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)) else{return nil}
        return (0..<m.numberOfRanges).map {i in Range(m.range(at:i),in:s).map{String(s[$0])} ?? ""}
    }
    func replacing(_ s:String,with value:String)->String {
        regex.stringByReplacingMatches(in:s,range:NSRange(s.startIndex...,in:s),withTemplate:value)
    }
}

enum OfficialPage {
    private static let hidden=NoticeRule(#"(?s)<!--.*?-->|<(script|style|nav|footer)\b[^>]*>.*?</\1>"#)
    private static let blocks=NoticeRule(#"(?s)<(?:p|li|h[1-4])\b[^>]*>(.{1,6000}?)</(?:p|li|h[1-4])>"#)
    private static let tags=NoticeRule(#"<[^>]*>"#)
    private static let spaces=NoticeRule(#"\s+"#)
    private static let usage=NoticeRule(#"usage|quota|limit|额度|限额|用量|配额"#)
    private static let blocked=NoticeRule(#"\b(?:won't|not|no|cancel\w*|delay\w*|postpone\w*|if|might|could|may(?! [0-9])|manual\w*|redeem\w*|expire\w*|card\w*|banked|example|password\w*|daily|weekly|monthly|\#(NoticeRule.everyPeriod)|regular|normally)\b|[?？]|取消|延期|推迟|可能|不会|不再|例如|每[日天周月]|手动|兑换|双倍|重置卡"#)
    private static let automatic=NoticeRule(#"\b(?:(?:we will|we'll|we are|we're) (?:automatically )?reset(?:ting)? (?:all |your |the |everyone's |codex |grok |claude |antigravity )*(?:usage|rate limits?|limits?|quotas?)|(?:usage|limits?|quotas?) will (?:be )?automatically reset|(?:automatic|global|one-time) reset (?:will (?:happen|occur|take place|be applied)|is scheduled))\b"#)
    static let chineseAutomatic=NoticeRule(#"(?:额外|全局|一次性|全体用户|所有用户|全量)[^。！？\n]{0,60}重置|重置[^。！？\n]{0,40}(?:所有用户|全体用户)(?:的)?(?:配额|额度|限额|用量)"#)
    static let deadline=NoticeRule(#"\b(?:by|before|within)\b|之前|\d(?:分|点)?前|以内"#)

    static func plainText(_ html:String)->String {
        var text=html.contains("<") ? tags.replacing(html,with:" "):html
        if text.contains("&") {
            text=text.replacingOccurrences(of:"&nbsp;",with:" ").replacingOccurrences(of:"&#39;",with:"'")
                .replacingOccurrences(of:"&apos;",with:"'").replacingOccurrences(of:"&#61;",with:"=")
                .replacingOccurrences(of:"&rsquo;",with:"'")
        }
        return spaces.replacing(text,with:" ").replacingOccurrences(of:"’",with:"'")
            .trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
    }

    // Official help pages include long explanatory sections. Only normalize
    // markup in paragraphs that could actually contain a dated reset.
    struct Report {
        let result:PublicReset
        var excerpts:[String]
        var expires:Date {([result.end].compactMap{$0}+excerpts.compactMap(OfficialPage.absoluteTime)).min() ?? .distantFuture}
        func verified(_ s:Service,at now:Date,classifier:NoticeClassifier?) async ->PublicReset {
            guard let classifier,result.state != .announced else{return result}
            for text in excerpts {
                if let notice=await NoticeMeaning.siteForecast(text,service:s,now:now,classifier:classifier) {return notice}
            }
            return result
        }
    }
    static func check(_ data:Data,service:Service,at now:Date)throws->PublicReset {
        try scan(data,service:service,at:now).result
    }
    static func scan(_ data:Data,service:Service,at now:Date)throws->Report {
        var excerpts=[String]()
        guard data.count<2_000_000,let raw=String(data:data,encoding:.utf8) else{throw Issue("官网格式有变")}
        let html=hidden.replacing(raw,with:" ")
        let source=html as NSString
        var readable=false
        var earliest:PublicReset?
        for m in blocks.regex.matches(in:html,range:NSRange(location:0,length:source.length)) {
            let block=source.substring(with:m.range(at:1))
            if !readable && usage.matches(block) {readable=usage.matches(plainText(block))}
            guard block.contains("20") else{continue}
            let full=plainText(block)
            guard !blocked.matches(full),OfficialPost.fitsPublicScope(full,service:service),
                  let text=OfficialPost.timingSentence(full),let time=absoluteTime(text),
                  time>now,time.timeIntervalSince(now)<86400*90 else{continue}
            guard automatic.matches(text) || chineseAutomatic.matches(text) else{
                if excerpts.count<3,usage.matches(text),NoticeMeaning.eligible(text) {excerpts.append(text)}
                continue
            }
            if time<(earliest?.end ?? .distantFuture) {
                earliest=PublicReset(state:.announced,post:service.resetInfo,end:time,deadlineOnly:deadline.matches(text))
            }
        }
        guard readable else{throw Issue("官网信息暂时无法读取")}
        return Report(result:earliest ?? PublicReset(state:.none),excerpts:excerpts)
    }

    private static let zones=["pt":"America/Los_Angeles","et":"America/New_York","pst":"Etc/GMT+8","pdt":"Etc/GMT+7",
                              "est":"Etc/GMT+5","edt":"Etc/GMT+4","utc":"UTC","gmt":"GMT","pacific time":"America/Los_Angeles",
                              "北京时间":"Asia/Shanghai","太平洋时间":"America/Los_Angeles"]
    static func zone(_ label:String)->TimeZone? {
        zones[label.lowercased()].flatMap{TimeZone(identifier:$0)}
    }

    private static let monthNames=["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"]
    private static let englishDate=NoticeRule(#"\b(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|jun(?:e)?|jul(?:y)?|aug(?:ust)?|sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)\.?\s+(\d{1,2})(?:st|nd|rd|th)?,?\s+(20\d\d)\b"#)
    private static let numericDate=NoticeRule(#"(?<!\d)(20\d\d)-(\d{2})-(\d{2})(?!\d)|(20\d\d)年\s*(\d{1,2})月\s*(\d{1,2})日"#)
    private static let timeZone=NoticeRule(#"\b(?:pt|pst|pdt|utc|gmt|et|est|edt|pacific time)\b|北京时间|太平洋时间"#)
    private static let clock=NoticeRule(#"(?<![\d:])(\d{1,2})(?::([0-5]\d)\s*(am|pm)?|\s*(am|pm)\b)(?![\d:])"#)
    private static let offset=NoticeRule(#"\b(?:utc|gmt)\s*[+-]\s*\d"#)
    private static let year=NoticeRule(#"20\d\d"#)

    // Reject two clocks, conflicting zones, partial offsets, and DST gaps.
    // Both absolute and post-relative dates use the source's own local day.
    static func hasZone(_ text:String)->Bool {timeZone.matches(text)}
    static func explicitZone(_ text:String)->TimeZone? {
        guard let label=timeZone.captures(text)?.first,!offset.matches(text),
              timeZone.regex.numberOfMatches(in:text,range:NSRange(text.startIndex...,in:text))==1
        else{return nil}
        return zone(label)
    }
    static func atClock(_ text:String,on day:DateComponents,in zone:TimeZone)->Date? {
        let count=clock.regex.numberOfMatches(in:text,range:NSRange(text.startIndex...,in:text))
        guard count==1,let c=clock.captures(text),var h=Int(c[1]) else{return nil}
        let suffix=(c[3]+c[4]).lowercased()
        if !suffix.isEmpty {
            guard (1...12).contains(h) else{return nil}
            h=h%12+(suffix=="pm" ? 12:0)
        }
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=zone
        var fields=day
        fields.hour=h;fields.minute=Int(c[2]) ?? 0
        guard fields.isValidDate(in:cal),let time=cal.date(from:fields),cal.date(time,matchesComponents:fields) else{return nil}
        return time
    }

    static func absoluteTime(_ text:String)->Date? {
        guard text.contains("20"),year.regex.numberOfMatches(in:text,range:NSRange(text.startIndex...,in:text))==1,
              let tz=explicitZone(text) else{return nil}
        let day:DateComponents
        if let m=englishDate.captures(text),let index=monthNames.firstIndex(of:String(m[1].lowercased().prefix(3))) {
            day=DateComponents(year:Int(m[3]),month:index+1,day:Int(m[2]))
        } else if let m=numericDate.captures(text) {
            day=DateComponents(year:Int(m[1]+m[4]),month:Int(m[2]+m[5]),day:Int(m[3]+m[6]))
        } else{return nil}
        return atClock(text,on:day,in:tz)
    }
}
