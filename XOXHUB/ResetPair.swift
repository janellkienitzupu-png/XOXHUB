import SwiftUI

let forecastTint=Color(red:1,green:0.77,blue:0.39)

private struct ResetLine:View {
    let symbol:String
    let title:String
    let value:String
    let color:Color
    var body:some View {
        HStack(spacing:4) {
            Image(systemName:symbol).font(.system(size:10,weight:.semibold)).frame(width:11)
            Text(title).font(.system(size:10.5,weight:.medium))
            Spacer(minLength:1)
            Text(value).font(.system(size:12,weight:.semibold,design:.rounded)).monospacedDigit()
        }.foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.76).frame(height:15)
    }
}

extension PublicReset {
    var timeLabel:String {
        let zone=TimeZone.current.identifier=="Asia/Shanghai" ? "北京时间":"本地时间"
        return "预计 · "+zone
    }
    func countdown(_ now:Date)->String? {
        guard let end=activeDeadline(now) else{return nil}
        guard let start,start<end else{return ResetReading.clock(end,now)+(deadlineOnly==true ? " 内":"")}
        if now<start {return "距预计开始 "+ResetReading.clock(start,now)}
        return nil
    }
}
struct ForecastRow:View {
    @ObservedObject var store:Store
    let service:Service
    var detailed=false
    var body:some View {
        let notice=store.publicReset(service)
        let loading=store.publicLoading || !store.trackPublicResets
        let update=store.recentNotice(service)
        let failed=store.publicFailed || store.lastPollFailed || notice?.state == .failed
        let status=notice?.phase(store.now) ?? (failed ? "查询失败":loading ? "查询中":"待官方核实")
        let countdown=notice?.countdown(store.now)
        let active=notice?.pending(store.now)==true
        let recentReset=update?.kind == .automatic
        let confirmed=recentReset && notice?.state == PublicReset.State.none && store.now.timeIntervalSince(update?.published ?? .distantPast)<86400
        let phase=failed && !active ? "查询失败":confirmed ? "已重置":recentReset && status=="暂无预告" ? "下次未公布":status
        let helpText=notice?.pacificDay==true ? "原帖只给相对日期，按美国太平洋时间估算。按本机时区显示范围，是否到账请看个人用量。":"仅展示可核验的官方预告，实际恢复以个人用量为准。"
        VStack(spacing:1) {
            ResetLine(symbol:"bolt.fill",title:"官方额外重置",value:countdown ?? phase,
                      color:active || recentReset ? forecastTint:Color(white:0.78))
            HStack(spacing:2) {
                if active,let notice {
                    if notice.end != nil {
                        Text(failed ? "上次核实":notice.timeLabel)
                        Spacer(minLength:2)
                        Text(notice.rangeText)
                    } else {
                        Text("尚未公布具体时刻或时区")
                        Spacer(minLength:1)
                    }
                } else if failed {
                    Text("正在自动重试")
                    Spacer(minLength:1)
                    if let checked=store.publicSchedule?.sites[service.radarID]?.checked {Text(fmt(checked,"HH:mm")+" 已查官网")}
                } else if notice?.state == .weekUpdated {
                    Text("个人周周期已提前更新")
                    Spacer(minLength:1)
                    Text("官方待确认")
                } else if let update {
                    let suffix=detailed && update.preservesWeek ? " · 周期不变":""
                    Text((confirmed && service == .codex ? "下次时间未公布":update.title)+suffix).foregroundStyle(recentReset ? forecastTint:Color(white:0.82))
                    Spacer(minLength:1)
                    Text(fmt(update.published,"M/d HH:mm")+(confirmed ? " 公告":" 发布"))
                } else {
                    Text(status=="待官方核实" ? "核实后显示时间":loading && notice==nil ? "查询官方公告":"有新预告时显示时间")
                    Spacer(minLength:1)
                    if let checked=store.publicSchedule?.sites[service.radarID]?.checked {
                        Text(fmt(checked,"HH:mm")+" 已查官网")
                    } else if !loading {Text("自动重试中")}
                }
            }.font(.system(size:10)).monospacedDigit().foregroundStyle(Color(white:0.68))
                .lineLimit(1).minimumScaleFactor(0.76).frame(height:12)
        }.help(helpText)
    }
}

struct ResetPair:View {
    @ObservedObject var store:Store
    let service:Service
    var body:some View {
        let account=store.values[service]
        let weekly=account?.weekly
        let agent=Agent.builtin(service)
        let value=ResetReading(agent:agent,store:store,bucket:weekly)
        let weeklyClock=weekly != nil || account==nil ? value.time:"未提供周限额"
        let first=account?.primary
        VStack(spacing:3) {
            ForecastRow(store:store,service:service)
            Color.white.opacity(0.12).frame(height:0.5)
            VStack(spacing:1) {
                ResetLine(symbol:"calendar",title:"个人周重置",value:weeklyClock,color:service.tint)
                if let first,!first.isWeekly {
                    ResetLine(symbol:"clock",title:first.name.replacingOccurrences(of:"Gemini · ",with:"")+"重置",
                              value:ResetReading(agent:agent,store:store).time,color:Color(white:0.83))
                } else {
                    HStack(spacing:2) {
                        Text(agent.title+(weekly.flatMap{$0.expired(store.now) ? nil:" · 剩余 "+$0.percent} ?? ""))
                        Spacer(minLength:0)
                        Text(value.deadline)
                    }.font(.system(size:10)).monospacedDigit().foregroundStyle(Color(white:0.68))
                        .lineLimit(1).minimumScaleFactor(0.78).frame(height:12)
                }
            }
        }.padding(.horizontal,13).padding(.bottom,4).frame(width:miniSize.width,height:countdownHeight)
            .overlay(alignment:.top){Color.white.opacity(0.12).frame(height:0.5).padding(.horizontal,12)}
    }
}
