import Foundation

typealias Dict = [String:Any]
enum Service: String, Codable, CaseIterable, Identifiable {
    case codex, agy, claude, grok
    var id: String { rawValue }
    var title: String { switch self { case .codex: "Codex"; case .agy: "Antigravity"; case .grok: "Grok"; case .claude: "Claude" } }
    var appID: String { switch self { case .codex: "com.openai.codex"; case .agy: "com.google.antigravity"; case .grok: "com.anysphere.sand"; case .claude: "com.anthropic.aibo.macOS" } }
    var usage: String { switch self {
    case .codex: "https://chatgpt.com/codex/settings/usage"
    case .agy: "https://antigravity.google/docs/plans/"
    case .grok: "https://grok.com/dashboard/usage"
    case .claude: "https://claude.ai/settings/usage"
    } }
    var web: Bool { self == .grok || self == .claude }
    var docs: String { switch self {
    case .codex: "https://learn.chatgpt.com/docs/app-server"
    case .agy: "https://antigravity.google/docs/plans/"
    case .grok: "https://docs.grok.com/x-subscription/usage-limits"
    case .claude: "https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work"
    } }
}
struct Bucket: Codable, Identifiable {
    let name: String
    let left: Double?
    let reset: Date?
    var dayOnly = false
    var estimated = false
    var id: String { name }
    var percent: String {
        guard let value = left else {return "—"}
        if value > 0 && value < 1 {return "<1%"}
        if value > 99 && value < 100 {return ">99%"}
        return "\(Int(value.rounded()))%"
    }
    func expired(_ now: Date) -> Bool {
        guard let reset else {return false}
        return dayOnly ? Calendar.current.compare(reset,to:now,toGranularity:.day) == .orderedAscending : reset <= now
    }
    func timeLeft(_ now:Date) -> String {
        guard let at = reset else {return "未提供时间"}
        if expired(now) {return "等待更新"}
        if dayOnly {return Calendar.current.isDate(at,inSameDayAs:now) ? "今天重置" : fmt(at,"M 月 d 日")}
        let s = max(0,Int(ceil(at.timeIntervalSince(now))))
        let prefix = estimated ? "约 " : ""
        if s >= 86400 {return prefix + "\(s/86400) 天 \((s/3600)%24) 小时"}
        if s >= 3600 {return prefix + "\(s/3600) 小时 \((s/60)%60) 分"}
        if s >= 60 {return prefix + "\(s/60) 分 \(s%60) 秒"}
        return prefix + "\(s) 秒"
    }
    func absolute(_ now:Date) -> String {
        guard let at = reset else {return "官方未提供时间"}
        let cal = Calendar.current
        var day = fmt(at,cal.isDate(at,equalTo:now,toGranularity:.year) ? "M/d EE" : "yyyy/M/d")
        if cal.isDate(at,inSameDayAs:now) { day = "今天" }
        else if let tomorrow = cal.date(byAdding:.day,value:1,to:now), cal.isDate(at,inSameDayAs:tomorrow) { day = "明天" }
        return day + (dayOnly ? " · 时间待定" : "  " + fmt(at,"HH:mm"))
    }
}
struct Snapshot: Codable {
    let provider: Service
    let source: String
    var cells: [Bucket]
    var updated = Date()
    var earlyWeekStart:Date?
    var primary: Bucket? {
        cells.filter{$0.reset != nil}.min{ $0.reset! < $1.reset! } ?? cells.first
    }
}
func fmt(_ d:Date, _ format:String) -> String {
    let df = DateFormatter();df.locale=Locale(identifier:"zh_CN");df.dateFormat=format
    return df.string(from:d)
}
func valid(_ v:Any?) -> Double? {
    guard let n = (v as? NSNumber)?.doubleValue,n.isFinite,n>=0,n<=100 else {return nil}
    return n
}
func instant(_ v:Any?) -> Date? {
    if let t = (v as? NSNumber)?.doubleValue,t>1_000_000_000 {return Date(timeIntervalSince1970:t > 1e12 ? t/1000 : t)}
    guard let str=v as? String else {return nil}
    let f=ISO8601DateFormatter()
    if let d=f.date(from:str) {return d}
    f.formatOptions.insert(.withFractionalSeconds)
    return f.date(from:str)
}
func period(_ min: Int?) -> String {
    guard let min, min>0 else {return "当前周期"}
    switch min {case 10080:return "每周"; case 1440:return "每天"; default:return min % 60 == 0 ? "\(min/60) 小时" : "\(min) 分钟"}
}
enum ReadQuota {
    static func codex(_ payload:Dict) -> Snapshot? {
        var rows=[Bucket]()
        var groups = payload["rateLimitsByLimitId"] as? [String:Dict] ?? [:]
        if let first = payload["rateLimits"] as? Dict {groups[first["limitId"] as? String ?? "codex"]=first}
        for key in groups.keys.sorted(by: {($0=="codex" ? "" : $0) < ($1=="codex" ? "" : $1)}) {
            guard let g=groups[key] else {continue}
            for k in ["primary","secondary"] {
                guard let w=g[k] as? Dict, let used=valid(w["usedPercent"]) else {continue}
                let label = (key=="codex" ? "" : (g["limitName"] as? String ?? key) + " · ") + period(w["windowDurationMins"] as? Int)
                rows.append(Bucket(name:label,left:100-used,reset:instant(w["resetsAt"])))
            }
        }
        return rows.isEmpty ? nil : Snapshot(provider:.codex,source:"Codex App Server",cells:rows)
    }
    static func agy(_ payload:Dict) -> Snapshot? {
        guard let command=payload["command"] as? Dict,let data=command["data"] as? Dict,let groups=data["groups"] as? [Dict] else {return nil}
        var rows=[Bucket]()
        for g in groups {
            let label=(g["name"] as? String ?? "模型").replacingOccurrences(of:"Gemini Models",with:"Gemini").replacingOccurrences(of:"Claude and GPT models",with:"Claude / GPT")
            for b in (g["buckets"] as? [Dict] ?? []) {
                guard let v=valid(b["remaining_fraction"]), v<=1 else {continue}
                let window=b["window"] as? String ?? ""
                let tag = window=="5h" ? "5 小时" : window=="weekly" ? "每周" : window
                rows.append(Bucket(name:label+" · "+tag,left:v*100,reset:instant(b["reset_time"])))
            }
        }
        return rows.isEmpty ? nil : Snapshot(provider:.agy,source:"Google · agy usage",cells:rows)
    }
    static func claude(_ input:Dict) -> Snapshot? {
        guard let limits = input["rate_limits"] as? Dict else {return nil}
        let rows:[Bucket]=[("five_hour","5 小时"),("seven_day","每周")].compactMap {k,label in
            guard let obj=limits[k] as? Dict,let v=valid(obj["used_percentage"]) else {return nil}
            return Bucket(name:label,left:100-v,reset:instant(obj["resets_at"]))
        }
        return rows.isEmpty ? nil : Snapshot(provider:.claude,source:"Claude Code · 状态栏",cells:rows)
    }
}
extension String {
    func captures(_ pattern:String)->[String]? {
        guard let re=try? NSRegularExpression(pattern:pattern,options:[.caseInsensitive]), let m=re.firstMatch(in:self,range:NSRange(startIndex...,in:self)) else{return nil}
        return (0..<m.numberOfRanges).map {i in Range(m.range(at:i),in:self).map{String(self[$0])} ?? ""}
    }
}
struct OfficialText {
    static func date(_ text:String, now:Date) -> (Date?, Bool, Bool) {
        let cal=Calendar.current
        let t=text.lowercased().replacingOccurrences(of:"：",with:":").replacingOccurrences(of:" ",with:" ")
        let relative = t.captures(#"(?:in\s+|还需|剩余|还有|将在|^|\s)((?:\d+\s*(?:days?|d|天|hours?|hrs?|h|小时|小時|minutes?|mins?|m|分钟|分鐘|分)\s*){1,3})(?:后|後|$|\s|[.,])"#)
        if let chunk=relative?[1],!chunk.isEmpty {
            func value(_ unit:String)->Int {Int(chunk.captures(#"(\d+)\s*(?:"# + unit + ")")?[1] ?? "") ?? 0}
            let sec=value("d|天")*86400+value("h|小时|小時")*3600+value("m|分")*60
            if sec>0 && sec<=86400*35 {return (now.addingTimeInterval(Double(sec)),false,true)}
        }
        let clock=t.captures(#"(?:(上午|下午|晚上|中午)\s*)?(\d{1,2}):(\d\d)\s*(am|pm)?"#) ?? t.captures(#"()(\d{1,2})()\s*(am|pm)\b"#)
        var hour=Int(clock?[2] ?? "") ?? 0
        let minute=Int(clock?[3] ?? "") ?? 0
        if let c=clock {
            if ["下午","晚上","中午"].contains(c[1]) || c[4]=="pm" { if hour<12 {hour+=12} }
            if (c[1]=="上午" || c[4]=="am") && hour==12 {hour=0}
        }
        guard (0...23).contains(hour), (0...59).contains(minute) else {return (nil,false,false)}
        var d=cal.dateComponents([.year,.month,.day],from:now);d.hour=hour;d.minute=minute
        var unit:Calendar.Component = .day
        let num=t.captures(#"(?:(20\d\d)[年./-]\s*)?(\d{1,2})\s*[月/.-]\s*(\d{1,2})(?:日|号|\b)"#)
        let month=t.captures(#"\b(jan|feb|mar|apr|may|jun|jul|aug|sep|oct|nov|dec)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s+(20\d\d))?"#)
        var exact=false
        if let c=num {
            d.month=Int(c[2]);d.day=Int(c[3]);unit = .year
            if let y=Int(c[1]) { d.year=y;exact=true }
        } else if let m=month, let idx=["jan","feb","mar","apr","may","jun","jul","aug","sep","oct","nov","dec"].firstIndex(of:m[1]) {
            d.month=idx+1;d.day=Int(m[2]);unit = .year
            if let y=Int(m[3]) { d.year=y;exact=true }
        } else if let idx=["sun|周日|星期日|週日|星期天","mon|周一|星期一|週一","tue|周二|星期二|週二","wed|周三|星期三|週三","thu|周四|星期四|週四","fri|周五|星期五|週五","sat|周六|星期六|週六"].firstIndex(where:{t.captures(#"\b"# + $0) != nil}) {
            let diff=(idx+1-cal.component(.weekday,from:now)+7)%7
            let day=cal.date(byAdding:.day,value:diff,to:now)!
            d=cal.dateComponents([.year,.month,.day],from:day);d.hour=hour;d.minute=minute;unit = .weekOfYear
        } else if t.contains("tomorrow") || t.contains("明天") {
            d=cal.dateComponents([.year,.month,.day],from:cal.date(byAdding:.day,value:1,to:now)!);d.hour=hour;d.minute=minute
        } else if clock==nil && !t.contains("today") && !t.contains("今天") {return (nil,false,false)}
        guard d.isValidDate(in:cal),var at=cal.date(from:d) else {return (nil,false,false)}
        if !exact && (clock==nil ? cal.startOfDay(for:now)>at : now>at) {at=cal.date(byAdding:unit,value:1,to:at) ?? at}
        guard abs(at.timeIntervalSince(now)) <= 86400*60 else {return (nil,false,false)}
        return (at,clock==nil,false)
    }
    static func parse(_ text:String, service:Service, now:Date=Date(), source:String="官方用量页") -> Snapshot? {
        guard service.web else {return nil}
        let lines = text.lowercased().replacingOccurrences(of:"％",with:"%").components(separatedBy:.newlines).map{$0.trimmingCharacters(in:.whitespaces)}.filter{!$0.isEmpty && $0.count<260}
        let pct=#"(?<![\d.])(\d{1,3}(?:\.\d+)?)\s*%"#
        let reset=#"resets?\b|refreshes\b|重置|重設|恢复|重設於|刷新"#
        let marker=#"current session|本次会话|当前会话|当前时段|本次工作階段|目前的工作階段|5[- ]?hour|五小时|5 小时|每周|週用量|本周|每週|weekly|all models|所有模型|全部模型|sonnet only|fable only|opus only|usage limit|included usage|套餐用量|使用上限"#
        var rows=[Bucket]()
        for i in lines.indices {
            guard let p=lines[i].captures(pct),let value=Double(p[1]),value<=100 else {continue}
            var before=[String](),after=[String]()
            for line in lines[..<i].suffix(5).reversed() {
                if line.captures(pct) != nil {break}
                before.insert(line,at:0)
                if line.captures(marker) != nil {break}
            }
            for line in lines.dropFirst(i+1).prefix(3) {
                if line.captures("extra usage|additional usage|prepaid|top.up|spending|额外用量|额外使用|预付|context window|上下文|discount") != nil || line.captures(pct) != nil || (line.captures(marker) != nil && line.captures(reset)==nil) {break}
                after.append(line)
            }
            let near=before+[lines[i]]+after
            let chunk=near.joined(separator:" ")
            guard chunk.captures(marker) != nil || (service == .grok && chunk.captures(reset) != nil) else {continue}
            if chunk.captures("extra usage|additional usage|prepaid|top.up|spending|额外用量|额外使用|预付|context window|上下文|discount") != nil {continue}
            let left=lines[i].captures("left|remaining|available|剩余|可用|剩餘|还剩") != nil || ((before.last ?? "")+" "+(after.first ?? "")).captures(#"^(剩余|remaining|剩餘|还剩)\s|\s(remaining|left|剩余|剩餘)$"#) != nil
            guard left || chunk.captures("used|consumed|已使用|已用|已消耗|已使用量|使用了|已耗") != nil else {continue}
            var tag = "每周"
            if chunk.captures("session|会话|时段|工作階段|5[- ]?hour|五小时|5 小时") != nil {tag="5 小时"}
            else if chunk.contains("sonnet") {tag="Sonnet · 每周"}
            else if chunk.contains("fable") {tag="Fable · 每周"}
            else if chunk.contains("opus") {tag="Opus · 每周"}
            if rows.contains(where:{$0.name==tag}) {continue}
            let resetIndex=near.firstIndex(where:{$0.captures(reset) != nil})
            var info:(Date?,Bool,Bool)=(nil,false,false)
            if let ix=resetIndex {
                let raw=near[ix...].prefix(2).joined(separator:" ")
                info=date(raw,now:now)
            }
            rows.append(Bucket(name:tag,left:left ? value:100-value,reset:info.0,dayOnly:info.1,estimated:info.2))
        }
        return rows.isEmpty ? nil : Snapshot(provider:service,source:source,cells:rows,updated:now)
    }
}
