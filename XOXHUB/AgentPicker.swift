import AppKit
import SwiftUI

// A single mouse sequence must fire either a click or a hold, never both.
// AppKit owns tracking so updates of the SwiftUI countdown cannot restart the timer.
final class PressSurface:NSView {
    var tap:(()->Void)?
    var hold:(()->Void)?
    var start:CGPoint?
    var timer:Timer?
    static let delay:TimeInterval=0.55
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func resetCursorRects(){addCursorRect(bounds,cursor:.pointingHand)}
    override func mouseDown(with event:NSEvent){begin(convert(event.locationInWindow,from:nil))}
    override func mouseDragged(with event:NSEvent){moved(convert(event.locationInWindow,from:nil))}
    override func mouseUp(with event:NSEvent){finish(convert(event.locationInWindow,from:nil))}
    override func rightMouseDown(with event:NSEvent){cancel();hold?()}
    override func viewWillMove(toWindow newWindow:NSWindow?){if newWindow==nil{cancel()}}
    override func accessibilityPerformPress()->Bool {tap?();return true}
    override func accessibilityPerformShowMenu()->Bool {hold?();return true}
    func begin(_ point:CGPoint) {
        cancel();start=point
        let t=Timer(timeInterval:Self.delay,repeats:false){[weak self] _ in
            guard let self,self.start != nil else{return}
            self.cancel();self.hold?()
        }
        timer=t;RunLoop.main.add(t,forMode:.common)
    }
    func moved(_ point:CGPoint){
        if let start,(!bounds.contains(point) || hypot(point.x-start.x,point.y-start.y)>10){cancel()}
    }
    func cancel(){timer?.invalidate();timer=nil;start=nil}
    func finish(_ point:CGPoint){
        moved(point)
        let valid=start != nil
        cancel()
        if valid {tap?()}
    }
}

// Keep native mouse targets above the SwiftUI host, whose internal hit testing
// can swallow a non-key panel's first mouse-down. Other buttons remain SwiftUI controls.
final class IslandContainer:NSView {
    let store:Store
    let inset:CGFloat
    let host:Content<Island>
    let targets=(0..<Lineup.capacity).map{_ in PressSurface(frame:.zero)}
    init(frame:NSRect,store:Store,inset:CGFloat,motion:EntranceMotion){
        self.store=store;self.inset=inset
        host=Content(rootView:Island(store:store,inset:inset,motion:motion))
        super.init(frame:frame)
        host.sizingOptions=[]
        host.frame=bounds;host.autoresizingMask=[.width,.height]
        addSubview(host)
        for (index,view) in targets.enumerated(){
            view.setAccessibilityElement(true)
            view.setAccessibilityRole(.button)
            view.setAccessibilityHelp("轻点打开，长按或右键替换、移除")
            view.tap={ [weak store] in store?.selectTile(index) }
            view.hold={ [weak store] in store?.edit(index) }
            addSubview(view)
        }
        place()
    }
    required init?(coder:NSCoder){fatalError("init(coder:) unavailable")}
    override func layout(){super.layout();place()}
    func place(){
        let row=store.lineup.row
        for (i,view) in targets.enumerated(){
            guard !store.expanded,let cell=row.columns.first(where:{$0.id==i}) else{
                view.cancel();view.isHidden=true;continue
            }
            view.isHidden=false
            let bottom=bounds.maxY-inset-(miniSize.height-2+row.height)/2
            view.frame=NSRect(x:bounds.midX+cell.left,y:bottom,width:cell.width,height:row.height)
            let agent=store.lineup.slots[i]
            view.setAccessibilityLabel(agent.service.map{TileReading($0,store:store).hint} ?? (agent == .empty ? "添加智能体":agent.title))
        }
    }
}

struct AgentMark:View {
    let agent:Agent
    let side:CGFloat
    var body:some View {
        Group {
            switch agent {
            case .builtin(let s):PlatformMark(service:s,side:side)
            case .empty:
                Image(systemName:"plus").font(.system(size:side*0.66,weight:.medium)).foregroundStyle(.white.opacity(0.73))
                    .frame(width:side,height:side)
                    .overlay(RoundedRectangle(cornerRadius:5).stroke(.white.opacity(0.45),style:StrokeStyle(lineWidth:1,dash:[2,1.5])))
            case .link(let item):
                if item.url.host=="gemini.google.com" {
                    Image(systemName:"sparkle").resizable().scaledToFit()
                        .foregroundStyle(LinearGradient(colors:[.pink,.purple,.blue,.cyan],startPoint:.topTrailing,endPoint:.bottomLeading))
                } else {
                    Text(String(item.name.prefix(1)).uppercased()).font(.system(size:side*0.7,weight:.bold,design:.rounded)).foregroundStyle(.white)
                        .frame(width:side,height:side)
                        .background(RoundedRectangle(cornerRadius:side*0.31).fill(LinearGradient(colors:[item.color,item.color.opacity(0.75)],startPoint:.topLeading,endPoint:.bottomTrailing)))
                }
            }
        }.frame(width:side,height:side).accessibilityHidden(true)
    }
}

struct AgentTile:View {
    @ObservedObject var store:Store
    let index:Int
    let row:HomeRow
    let width:CGFloat
    var body:some View {
        let agent=store.lineup.slots[index]
        let count=row.columns.count
        let status=agent.service.map{TileReading($0,store:store)}
        let record=agent.shortcut?.amount
        let manual=record?.left != nil && record?.expired(store.now)==false
        let amount=status?.isAmount ?? manual
        let low=status?.low ?? (manual && (record?.left ?? 100)<=15)
        let selected=store.editing==index
        let hover=store.hoveredIndex==index
        let iconDepth=HoverRelief(active:hover,lean:store.hoverLean,tint:agent.tint,count:count,icon:true)
        let textDepth=HoverRelief(active:hover,lean:store.hoverLean,tint:low ? .orange:agent.tint,count:count,icon:false)
        let value=status?.value ?? (manual ? record?.percent ?? "" : record?.expired(store.now)==true ? "待更新":"链接 ↗")
        let mark=AgentMark(agent:agent,side:row.iconSize)
            .modifier(iconDepth)
            .modifier(HoverJelly(active:hover))
            .overlay(alignment:.topTrailing){
                if status?.stale==true || manual {
                    Image(systemName:manual ? "pencil":"clock.fill").font(.system(size:count<=2 ? 9:8,weight:.semibold))
                        .foregroundStyle(Color.orange).padding(count<=2 ? 1:0).background(Circle().fill(.black))
                        .offset(x:count<=2 ? 3:(count>5 ? 7:10),y:count<=2 ? -2:0)
                }
            }
        let label=Text(agent.title)
            .font(.system(size:[0,15,11.5,10.5,9.5,9,8.5,8,8][count],weight:.medium))
            .fontWidth(agent.service == .agy && (count==2 || count>=4) ? .condensed:.standard)
            .minimumScaleFactor(agent.service == .agy ? 0.60:0.8)
            .foregroundStyle(Color(white:hover ? 0.97:count==1 ? 0.9:0.74))
            .modifier(textDepth)
        let size:CGFloat = amount ? [0,22,16,14,13,12,11,10.5,10][count]:[0,14,12,11,10.5,10,9.5,9,8.5][count]
        let reading=Text(value)
            .font(.system(size:size,weight:amount ? .semibold:.medium,design:.rounded))
            .foregroundStyle(low ? .orange : (amount ? .white:Color(white:0.62)))
            .monospacedDigit()
            .modifier(textDepth)
        Group {
            if agent == .empty {
                HStack(spacing:8){
                    mark
                    Text("添加智能体").font(.system(size:13,weight:.medium))
                }.foregroundStyle(Color(white:0.85))
            } else if count==1 {
                HStack(spacing:10) {
                    mark
                    label
                    Spacer(minLength:0)
                    reading.layoutPriority(1)
                }.padding(.horizontal,10)
            } else if count==2 {
                HStack(spacing:7) {
                    mark
                    VStack(alignment:.leading,spacing:1) {
                        label
                        reading
                    }.frame(width:51,alignment:.leading)
                }
            } else if count>=7 {
                VStack(spacing:5) {
                    mark
                    Group {
                        if amount {
                            HStack(alignment:.firstTextBaseline,spacing:0){
                                Text(String(value.dropLast())).font(.system(size:count==8 ? 9:10,weight:.semibold,design:.rounded)).monospacedDigit()
                                Text("%").font(.system(size:7,weight:.semibold))
                            }.fontWidth(.condensed).foregroundStyle(low ? Color.orange:Color.white)
                        } else if value=="链接 ↗" {
                            Image(systemName:"arrow.up.right").font(.system(size:9,weight:.semibold)).foregroundStyle(Color(white:0.68))
                        } else {
                            Text(["待连接":"连接","待更新":"更新","待检查":"检查","同步中":"同步"][value] ?? value)
                                .font(.system(size:9)).foregroundStyle(Color(white:0.67))
                        }
                    }.minimumScaleFactor(0.72).frame(width:width-1,height:14).modifier(textDepth)
                }
            } else {
                VStack(spacing:count==3 ? 0:1) {
                    mark
                    label.minimumScaleFactor(agent.service == .agy ? 0.60:0.68).frame(width:width-2,height:count==3 ? 12:11)
                    reading.frame(height:count==3 ? 16:15)
                }
            }
        }.lineLimit(1).minimumScaleFactor(0.8).frame(width:width,height:row.height)
            .background {
                if hover {HoverSurface(tint:agent.tint).transition(.opacity)}
                else if selected {RoundedRectangle(cornerRadius:9).fill(agent.tint.opacity(0.25))}
            }
            .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(selected ? agent.tint.opacity(0.82):.clear,lineWidth:1))
            .accessibilityHidden(true)
    }
}

struct AgentPicker:View {
    @ObservedObject var store:Store
    let index:Int
    let accent=Color(red:1,green:0.82,blue:0.65)
    var body:some View {
        let current=store.lineup.slots[index]
        let options=store.lineup.choices
        VStack(spacing:0){
            HStack(spacing:6){
                Text(current == .empty ? "添加智能体":"替换 "+current.title).fontWeight(.semibold).lineLimit(1).minimumScaleFactor(0.78)
                Spacer(minLength:1)
                if current != .empty {
                    if let blank=store.lineup.vacancy {
                        Button("＋ 添加"){store.edit(blank)}.foregroundStyle(accent)
                            .fixedSize().accessibilityLabel("添加智能体")
                    }
                    Button("移除"){store.put(.empty,at:index)}.foregroundStyle(Color(red:1,green:0.47,blue:0.45))
                }
                Button{store.edit(nil)}label:{Image(systemName:"xmark.circle.fill").font(.system(size:14)).foregroundStyle(.gray).frame(width:20,height:25)}
                    .accessibilityLabel("取消")
            }.padding(.leading,6).frame(height:28)
            ForEach(0..<(options.count+3)/4,id:\.self){row in
                HStack(spacing:0){
                    ForEach(row*4..<min(row*4+4,options.count),id:\.self){i in
                        let option=options[i]
                        Button{store.put(option,at:index)}label:{
                            VStack(spacing:3){
                                AgentMark(agent:option,side:16)
                                Text(option.title).font(.system(size:9.5,weight:.medium)).fontWidth(option.service == .agy ? .condensed:.standard).lineLimit(1).minimumScaleFactor(0.78)
                            }.frame(width:50,height:38)
                        }.buttonStyle(Rollover()).help(option.service == nil ? "添加网页链接，可手填额度":"显示内置智能体")
                    }
                    Spacer(minLength:0)
                }.frame(height:40)
            }
            HStack(spacing:4) {
                Button{store.customize(index,existing:false)}label:{
                    Label("自定义链接",systemImage:"plus").frame(height:23).padding(.horizontal,6)
                }.buttonStyle(Rollover()).foregroundStyle(accent)
                if current.shortcut != nil {
                    Button{store.customize(index,existing:true)}label:{
                        Label("编辑",systemImage:"pencil").frame(height:23).padding(.horizontal,3)
                    }.buttonStyle(Rollover()).foregroundStyle(accent)
                }
                Spacer(minLength:0)
                Button{store.expand(true);store.page=3}label:{
                    Image(systemName:"gearshape").font(.system(size:12)).frame(width:23,height:23)
                }.buttonStyle(Rollover()).foregroundStyle(.white.opacity(0.8)).accessibilityLabel("设置")
            }.frame(height:30)
        }.font(.system(size:11.5)).padding(.bottom,6).frame(width:200,height:store.pickerHeight)
            .overlay(alignment:.top){Color.white.opacity(0.15).frame(height:0.5)}
    }
}
