import SwiftUI

// The non-key panel already tracks the pointer. Keep the toolbar's hit regions
// fixed while individual glyphs tilt, lift or squash inside them.
final class ToolbarPointer:ObservableObject {
    static let width:CGFloat=26
    static let height:CGFloat=24
    static let gap:CGFloat=1
    static let inset:CGFloat=10
    static let row:CGFloat=32
    static let icons=["gearshape","bell","calendar","arrow.clockwise"]
    static func center(_ index:Int)->CGFloat {
        let right=expandedSize.width/2-inset-width/2
        return index<0 ? -right:right-CGFloat(index)*(width+gap)
    }
    struct Focus:Equatable {let symbol:String;let lean:CGFloat}
    @Published private(set) var focus:Focus?
    func clear(){if focus != nil {focus=nil}}
    func track(x:CGFloat,y:CGFloat) {
        guard abs(y-Self.row/2)<=Self.height/2 else{clear();return}
        for index in -1..<Self.icons.count {
            let delta=x-Self.center(index)
            guard abs(delta)<=Self.width/2 else{continue}
            let target=Focus(symbol:index<0 ? "back":Self.icons[index],lean:(delta*16/Self.width).rounded()/8)
            if target != focus {focus=target}
            return
        }
        clear()
    }
}

private final class ToolInteraction:ObservableObject {
    @Published var presses=0
    @Published var localHover=false
}

private struct ToolFace:View {
    @EnvironmentObject var pointer:ToolbarPointer
    let name:String
    let selected:Bool
    let loading:Bool
    let presses:Int
    var body:some View {
        let focused=pointer.focus?.symbol==(name.hasPrefix("chevron") ? "back":name)
        ToolbarGlyph(name:name,selected:selected,loading:loading,presses:presses,hovered:focused,lean:focused ? pointer.focus?.lean ?? 0:0)
    }
}

private struct ToolbarGlyph:View {
    let name:String
    let selected:Bool
    let loading:Bool
    let presses:Int
    let hovered:Bool
    let lean:CGFloat
    var body:some View {
        let tint=selected ? Color(red:1,green:0.82,blue:0.65):Color(red:0.65,green:0.8,blue:1)
        let face=selected ? tint:hovered ? .white:Color(white:0.80)
        ZStack {
            if hovered {HoverSurface(tint:tint)}
            if loading {
                Circle().trim(from:0.07,to:0.79).stroke(tint,style:StrokeStyle(lineWidth:1.1,lineCap:.round))
                    .frame(width:20,height:20)
                    .modifier(LoadingRotation())
            }
            Image(systemName:name).font(.system(size:12,weight:.medium))
                .foregroundStyle(face)
                .frame(width:16,height:16)
                .modifier(HoverRelief(active:hovered,lean:lean*0.65,tint:tint,count:4,icon:true))
                .keyframeAnimator(initialValue:CGFloat.zero,trigger:presses) { content,progress in
                    content.modifier(JellyBounce(progress:progress,intensity:1.65))
                } keyframes:{ _ in
                    MoveKeyframe(0)
                    LinearKeyframe(1,duration:JellyBounce.duration)
                }
        }.frame(width:ToolbarPointer.width,height:ToolbarPointer.height).contentShape(Rectangle())
    }
}
private struct LoadingRotation:ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduced
    func body(content:Self.Content)->some View {
        TimelineView(.animation(minimumInterval:1/30,paused:reduced)){ time in
            let progress=time.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy:1)
            content.rotationEffect(.degrees(reduced ? 0:360*progress))
        }
    }
}

struct Tool:View {
    let icon:String
    let hint:String
    let active:Bool
    let loading:Bool
    let action:()->Void
    @StateObject private var interaction=ToolInteraction()
    let inCalendar:Bool
    @Environment(\.accessibilityReduceMotion) private var reduced
    init(_ icon:String,_ hint:String,_ active:Bool=false,loading:Bool=false,inCalendar:Bool=false,action:@escaping()->Void) {
        self.icon=icon;self.hint=hint;self.active=active;self.loading=loading;self.action=action;self.inCalendar=inCalendar
    }
    var body:some View {
        Button {
            if !reduced {interaction.presses+=1}
            action()
        } label:{
            if inCalendar {
                ToolbarGlyph(name:icon,selected:active,loading:false,presses:interaction.presses,hovered:interaction.localHover,lean:0)
                    .onHover{interaction.localHover=$0}
            } else {
                ToolFace(name:icon,selected:active,loading:loading,presses:interaction.presses)
            }
        }.buttonStyle(.plain).accessibilityLabel(hint).help(loading ? "正在同步":hint)
    }
}
