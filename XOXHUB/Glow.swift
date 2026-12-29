import AppKit
import SwiftUI

// The outline is rendered behind the opaque content, on a mouse-transparent surface.
// The same path and gradient are used for the preview and for live windows.
enum Rim:Equatable {
    case island,toast
    static let margin:CGFloat=24
    static let period:Double=6
    func frame(around core:CGRect)->CGRect {
        let m=Self.margin
        return CGRect(x:core.minX-m,y:core.minY-m,width:core.width+2*m,height:core.height+(self == .toast ? 2*m:m))
    }
    func path(size:CGSize)->Path {
        let rect=CGRect(origin:.zero,size:size)
        switch self{
        case .island:return IslandShape(openTop:true).path(in:rect)
        case .toast:return RoundedRectangle(cornerRadius:20,style:.continuous).path(in:rect)
        }
    }
}

struct LightField:View {
    let rim:Rim
    let phase:Double
    let style:LightingStyle
    // Map distance travelled on a wide rectangle to an angular stop. This keeps
    // highlights moving along the long edges as well as the short ones.
    static func angle(_ turn:Double,_ size:CGSize)->Double {
        let w=Double(size.width),h=Double(size.height)
        let t=(turn-floor(turn))*2*(w+h)
        let x:Double,y:Double
        if t<h/2 {x=w/2;y=t}
        else if t<h/2+w {x=w/2-(t-h/2);y=h/2}
        else if t<1.5*h+w {x = -w/2;y=h/2-(t-h/2-w)}
        else if t<1.5*h+2*w {x = -w/2+(t-1.5*h-w);y = -h/2}
        else {x=w/2;y=t-2*(w+h)}
        let a=atan2(y,x)
        return floor(turn)+(a<0 ? a+2*Double.pi:a)/(2*Double.pi)
    }
    static func paint(_ phase:Double,_ size:CGSize,bright:Bool)->GraphicsContext.Shading {
        let root=angle(phase,size)
        let dim=bright ? Color(red:0.40,green:0.43,blue:0.68).opacity(0.30):Color(red:0.25,green:0.10,blue:0.84).opacity(0.05)
        let gold=Color(red:1,green:0.55,blue:0.10)
        let amber=Color(red:1,green:0.24,blue:0.04)
        let rose=Color(red:1,green:0.15,blue:0.42)
        let violet=Color(red:0.62,green:0.17,blue:1)
        let blue=Color(red:0.13,green:0.32,blue:1)
        let peach=bright ? Color(red:1,green:0.96,blue:0.81):gold
        let lilac=bright ? Color(red:0.99,green:0.88,blue:1):Color(red:0.88,green:0.32,blue:1)
        let stops:[(Double,Color)]=[
            (0,dim),(0.065,rose.opacity(0.42)),(0.13,rose),(0.18,amber),(0.216,gold),(0.25,peach),
            (0.289,bright ? Color(red:1,green:0.75,blue:0.84):rose),(0.34,rose),(0.405,violet.opacity(0.66)),
            (0.48,dim),(0.545,dim),(0.615,blue.opacity(0.70)),(0.672,blue),(0.715,violet),
            (0.75,lilac),(0.786,bright ? Color(red:0.68,green:0.84,blue:1):violet),
            (0.84,blue),(0.912,blue.opacity(0.43)),(1,dim)
        ]
        let gradient=Gradient(stops:stops.map {d,color in
            .init(color:color,location:max(0,min(1,angle(phase+d,size)-root)))
        })
        return .conicGradient(gradient,center:CGPoint(x:size.width/2,y:size.height/2),angle:.radians(root*2*Double.pi))
    }
    var body:some View {
        Canvas {context,area in
            let m=Rim.margin
            let size=CGSize(width:area.width-2*m,height:area.height-(rim == .island ? m:2*m))
            guard size.width>0,size.height>0 else{return}
            context.translateBy(x:m,y:rim == .island ? 0:m)
            let outline=rim.path(size:size)
            let color=shading(size,bright:false)
            let line=shading(size,bright:true)
            func radiance(_ radius:CGFloat,_ width:CGFloat,_ opacity:Double) {
                var bloom=context
                bloom.opacity=opacity
                bloom.addFilter(.blur(radius:radius))
                bloom.stroke(outline,with:color,style:StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round))
            }
            switch style {
            case .pearl:
                radiance(4,6,0.57)
                radiance(1.4,3.5,0.92)
            case .neon:
                radiance(7,12,0.78)
                radiance(2.5,5,0.88)
            case .ice,.amber:
                radiance(8,13,style == .ice ? 0.56:0.52+0.13*cos(phase*2*Double.pi))
                radiance(2.5,4,0.74)
            }
            context.stroke(outline,with:line,style:StrokeStyle(lineWidth:style == .pearl ? 2.35:2.2,lineCap:.round,lineJoin:.round))
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct MovingGlow:View {
    let rim:Rim
    let style:LightingStyle
    @ObservedObject var motion:EntranceMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        if rim == .toast {field.modifier(ToastEnvelope(time:motion.elapsed))}
        else {field.modifier(NotchDrop(time:motion.elapsed,margin:Rim.margin))}
    }
    @ViewBuilder private var field:some View {
        if reduceMotion {
            LightField(rim:rim,phase:0.12,style:style)
        } else {
            TimelineView(.animation(minimumInterval:1.0/30)){tick in
                let time=tick.date.timeIntervalSinceReferenceDate
                LightField(rim:rim,phase:time.truncatingRemainder(dividingBy:Rim.period)/Rim.period,style:style)
            }
        }
    }
}

final class HaloWindow {
    let rim:Rim
    let motion:EntranceMotion
    private(set) var window:Floating?
    private(set) var style:LightingStyle = .pearl
    init(_ rim:Rim){self.rim=rim;motion=EntranceMotion(rim)}
    func update(_ owner:Floating?,enabled:Bool,style:LightingStyle = .pearl) {
        guard let owner,owner.isVisible,enabled else {
            stop();owner?.hasShadow=true;return
        }
        owner.hasShadow=false
        let rect=rim.frame(around:owner.frame)
        self.style=style
        if let win=window {
            if let host=win.contentView as? Content<MovingGlow>,host.rootView.style != style {
                host.rootView=MovingGlow(rim:rim,style:style,motion:motion)
            }
            win.setFrame(rect,display:true)
            return
        }
        let win=Floating(rect)
        win.hasShadow=false;win.ignoresMouseEvents=true;win.acceptsMouseMovedEvents=false
        win.setAccessibilityElement(false)
        let host=Content(rootView:MovingGlow(rim:rim,style:style,motion:motion))
        host.sizingOptions=[];host.frame=NSRect(origin:.zero,size:rect.size)
        win.contentView=host
        win.setFrame(rect,display:false)
        owner.addChildWindow(win,ordered:.below)
        window=win
    }
    func stop() {
        guard let win=window else{return}
        win.parent?.removeChildWindow(win)
        win.orderOut(nil);win.contentView=nil
        window=nil
    }
}
