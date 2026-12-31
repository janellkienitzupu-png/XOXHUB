import SwiftUI

let countdownHeight:CGFloat=74
let linkCountdownHeight:CGFloat=42
let toastSize=CGSize(width:296,height:74)

struct ResetReading {
    let title:String
    let time:String
    let deadline:String
    init(service:Service,store:Store) {self.init(agent:.builtin(service),store:store)}
    init(agent:Agent,store:Store) {
        self.init(agent:agent,store:store,bucket:agent.service.flatMap{store.values[$0]?.primary} ?? agent.shortcut?.amount)
    }
    init(agent:Agent,store:Store,bucket:Bucket?) {
        let now=store.now
        if agent == .empty {title="空位";deadline="";time="点击添加智能体";return}
        if let link=agent.shortcut,link.reset==nil {
            title=link.url.host ?? link.name;deadline=""
            time=link.remaining==nil ? "点击打开 · 长按编辑":"手动记录 · 长按编辑";return
        }
        title=bucket?.name ?? agent.title
        guard let b=bucket,let date=b.reset else {
            guard let service=agent.service,bucket==nil else {time="官方未提供重置时间";deadline="";return}

            time=store.busy.contains(service) ? "正在同步" : store.errors[service] == nil ? "点击图标连接账号":"请检查连接"
            deadline="";return
        }
        if b.expired(now) {time=agent.service==nil ? "长按更新记录":"等待官方更新";deadline="";return}
        if b.dayOnly {time="时间待定";deadline=fmt(date,"M月d日");return}
        let prefix=(agent.service.map({store.stale($0)})==true ? "上次记录 " : "")+(b.estimated ? "约 " : "")
        time=prefix+Self.clock(date,now)
        deadline=(Calendar.current.isDate(date,inSameDayAs:now) ? "今天 " : fmt(date,"M/d "))+fmt(date,"HH:mm")
    }
    static func clock(_ date:Date,_ now:Date)->String {
        let seconds=max(0,Int(ceil(date.timeIntervalSince(now))))
        let days=seconds/86400
        return (days>0 ? "\(days)天 ":"")+String(format:"%02d:%02d:%02d",seconds/3600%24,seconds/60%60,seconds%60)
    }
}
struct HoverClock:View {
    @ObservedObject var store:Store
    let agent:Agent
    @ViewBuilder var body:some View {
        if let service=agent.service {
            ResetPair(store:store,service:service)
        } else {linkClock}
    }
    @ViewBuilder private var linkClock:some View {
        let value=ResetReading(agent:agent,store:store)
        let timed=agent.service != nil || agent.shortcut?.reset != nil
        let dense=store.lineup.active.count>4
        let heading=dense && value.title != agent.title ? agent.title+" · "+value.title:value.title
        VStack(spacing:3) {
            HStack(spacing:4) {
                Text(heading).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength:1)
                Text(value.deadline.isEmpty && agent.service != nil ? "长按替换":value.deadline).monospacedDigit().fixedSize()
            }.font(.system(size:10.5)).foregroundStyle(Color(white:0.69))
            HStack(spacing:4) {
                Image(systemName:timed ? "clock.arrow.circlepath":"link").font(.system(size:10,weight:.semibold))
                Text(timed ? "下次重置":agent == .empty ? "首页":"链接").font(.system(size:10.5,weight:.medium))
                Spacer(minLength:0)
                Text(value.time).monospacedDigit().font(.system(size:12.5,weight:.semibold,design:.rounded))
            }.foregroundStyle(agent.service?.tint ?? Color(white:0.90)).lineLimit(1).minimumScaleFactor(0.78)
        }.padding(.horizontal,14).padding(.bottom,6).frame(width:miniSize.width,height:linkCountdownHeight)
            .overlay(alignment:.top){ Color.white.opacity(0.12).frame(height:0.5).padding(.horizontal,12) }
            .accessibilityElement(children:.combine)
    }
}
struct Toast:View {
    let event:Event
    let test:Bool
    @ObservedObject var motion=EntranceMotion(.toast)
    let action:()->Void
    var body:some View {
        let t=motion.elapsed
        return Button(action:action) {
            HStack(alignment:.center,spacing:12){
                AgentMark(agent:event.agent,side:26)
                    .modifier(FloatingMark(age:t-0.055))
                VStack(alignment:.leading,spacing:event.displayThread == nil ? 4:2){
                    HStack(spacing:5) {
                        Text(event.source).fontWeight(.semibold).foregroundStyle(.white).toastWave(t-0.125).layoutPriority(1)
                        Spacer(minLength:1)
                        if test { Text("测试").font(.system(size:10)).foregroundStyle(Color(white:0.60)).toastWave(t-0.41) }
                        Group {
                            if event.resetAlert == true {
                                Image(systemName:"bolt.fill").font(.system(size:11))
                            } else if event.needsApproval {
                                Image(systemName:"hand.raised.fill").font(.system(size:11))
                            } else if event.service == .codex && event.displayThread != nil {
                                Circle().fill(Color(red:0.09,green:0.55,blue:1)).frame(width:7,height:7)
                            } else {Image(systemName:"checkmark.circle.fill").font(.system(size:11))}
                        }.modifier(FloatingMark(age:t-0.47))
                        Text(event.headline).font(.system(size:10.5)).toastWave(t-0.515)
                    }.font(.system(size:12)).lineLimit(1).foregroundStyle(event.needsApproval || event.resetAlert == true ? Color(red:1,green:0.74,blue:0.39):Color(red:0.54,green:0.93,blue:0.76))
                    if let thread=event.displayThread {
                        Text(thread).font(.system(size:13,weight:.semibold)).foregroundStyle(.white)
                            .lineLimit(1).truncationMode(.middle).toastWave(t-0.165)
                        Text(event.notificationText).font(.system(size:11)).foregroundStyle(Color(white:0.77))
                            .lineLimit(2).toastWave(t-0.207).frame(maxWidth:.infinity,alignment:.leading)
                    } else {
                        Text(event.notificationText).font(.system(size:12.5,weight:.medium)).foregroundStyle(Color(white:0.95))
                            .lineLimit(2).multilineTextAlignment(.leading).toastWave(t-0.18).frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
            }.padding(.horizontal,15).frame(width:toastSize.width,height:toastSize.height)
                .background(RoundedRectangle(cornerRadius:20,style:.continuous).fill(Color(white:0.035)))
                .overlay(RoundedRectangle(cornerRadius:20,style:.continuous).strokeBorder(Color.white.opacity(0.10),lineWidth:0.75))
                .modifier(ToastEnvelope(time:t))
                .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel([event.source,event.displayProject,event.displayThread,event.headline,event.info].compactMap{$0}.joined(separator:"，"))
    }
}
