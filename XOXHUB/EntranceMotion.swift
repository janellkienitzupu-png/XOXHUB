import SwiftUI

// One finite clock drives both the panel and its mouse-transparent halo.
// Changing styles or repositioning the current notification never restarts it.
final class EntranceMotion:ObservableObject {
    static let toastDuration=0.84
    let duration:Double
    @Published private(set) var elapsed:Double
    private var timer:Timer?

    init(_ rim:Rim) {
        duration=rim == .toast ? Self.toastDuration:NotchDrop.duration
        elapsed=duration
    }
    func prepare(reduced:Bool) {
        stop()
        elapsed=reduced ? duration:0
    }
    func play() {
        guard elapsed==0,timer==nil else{return}
        let start=ProcessInfo.processInfo.systemUptime
        let timer=Timer(timeInterval:1/60.0,repeats:true){[weak self] timer in
            guard let self else{timer.invalidate();return}
            self.elapsed=min(self.duration,ProcessInfo.processInfo.systemUptime-start)
            if self.elapsed>=self.duration {self.stop()}
        }
        self.timer=timer
        RunLoop.main.add(timer,forMode:.common)
    }
    func stop(){timer?.invalidate();timer=nil}
    deinit {timer?.invalidate()}
}

// Move only the artwork. The mouse targets and the trigger at the top of
// the screen stay fixed throughout the descent and the three soft rebounds.
struct NotchDrop:ViewModifier {
    static let landing=0.19
    static let rebounds:[(seconds:Double,height:CGFloat)]=[(0.19,5.5),(0.15,3),(0.12,1.5)]
    static let duration=rebounds.reduce(landing){$0+$1.seconds}
    let time:Double
    var margin:CGFloat=0
    var isContent=false
    static func distance(_ t:Double)->CGFloat {
        if t>=duration {return 0}
        if t<landing {
            let u=max(0,t/landing)
            let down=u*u*(3-2*u)+u*(1-u)*(0.42*(1-u)-0.65*u)
            return miniSize.height*(1-down)
        }
        var start=landing
        for beat in rebounds {
            let end=start+beat.seconds
            if t<end {
                // Zero velocity at both ends keeps the shorter bounces smooth.
                let wave=sin(.pi*(t-start)/beat.seconds)
                return beat.height*wave*wave
            }
            start=end
        }
        return 0
    }
    func body(content:Self.Content)->some View {
        let alpha=isContent ? (time-0.073)/0.092:time/0.085
        let lift=Self.distance(time)
        let widening=time>=Self.landing ? lift*0.0024:0
        return content.modifier(TopAnchoredDrop(lift:lift,margin:margin,widening:widening))
            .opacity(max(0,min(1,alpha)))
    }
}

// Keep the upper corners attached to the edge. Exclude the glow's bottom
// padding when mapping the bottom edge so it lands on the same pixel.
private struct TopAnchoredDrop:GeometryEffect {
    let lift:CGFloat
    let margin:CGFloat
    let widening:CGFloat
    func effectValue(size:CGSize)->ProjectionTransform {
        let scale=max(0.001,1-lift/max(1,size.height-margin))
        // Let the sides bulge slightly as the panel compresses, keeping its
        // center aligned with the camera and the separate halo.
        return ProjectionTransform(CGAffineTransform(a:1+widening,b:0,c:0,d:scale,tx:-size.width*widening/2,ty:0))
    }
}

// These poses fit inside the existing 296 × 74 click target. Scale and rotate
// around the common center of the toast and the padded glow window.
struct ToastPose {
    let x:Double,y:Double,tilt:Double,lift:Double
    private static let keys:[(Double,ToastPose)]=[
        (0,    .init(x:0.76, y:0.52, tilt:-1.1, lift:-9)),
        (0.12, .init(x:0.995,y:0.81, tilt:0.61, lift:0.9)),
        (0.21, .init(x:0.947,y:0.984,tilt:-0.2, lift:0)),
        (0.31, .init(x:0.998,y:0.933,tilt:0.18, lift:0.3)),
        (0.40, .init(x:0.988,y:0.994,tilt:-0.06,lift:0)),
        (0.49, .init(x:1,    y:1,    tilt:0,    lift:0))
    ]
    static func at(_ time:Double)->Self {
        var (start,a)=keys[0]
        for (end,b) in keys.dropFirst() {
            if time<end {
                let u=max(0,(time-start)/(end-start))
                let p=start==0 ? 1-pow(1-u,3):u*u*(3-2*u)
                func mix(_ l:Double,_ r:Double)->Double {l+(r-l)*p}
                return Self(x:mix(a.x,b.x),y:mix(a.y,b.y),tilt:mix(a.tilt,b.tilt),lift:mix(a.lift,b.lift))
            }
            (start,a)=(end,b)
        }
        return a
    }
}

struct ToastEnvelope:ViewModifier {
    let time:Double
    func body(content:Self.Content)->some View {
        let pose=ToastPose.at(time)
        content.scaleEffect(x:pose.x,y:pose.y).rotationEffect(.degrees(pose.tilt))
            .offset(y:pose.lift).opacity(min(1,time/0.10))
    }
}

struct ToastRise {
    let opacity:Double
    let offset:CGFloat
    init(_ age:Double) {
        let t=min(1,max(0,age/0.255))
        let fade=min(1,t*2.75)
        opacity=fade*fade*(3-2*fade)
        offset=7*cos(2 * .pi * t)*(1-t)*(1-t)
    }
}
struct FloatingMark:ViewModifier {
    let age:Double
    func body(content:Self.Content)->some View {
        let rise=ToastRise(age)
        content.scaleEffect(1-0.035*rise.offset).offset(y:1.35*rise.offset).opacity(rise.opacity)
    }
}

// Animate the shaped glyphs in place, preserving wrapping, kerning and
// truncation. All rows advance left to right, with a short offset per row.
@available(macOS 15.0,*)
private struct ToastWave:TextRenderer {
    let age:Double
    var displayPadding:EdgeInsets {EdgeInsets(top:4,leading:0,bottom:8,trailing:0)}
    func draw(layout:Text.Layout,in ctx:inout GraphicsContext) {
        for (row,line) in layout.enumerated() {
            if age>=0.60 {ctx.draw(line);continue}
            var x:CGFloat=0
            for run in line {
                for glyph in run {
                    let rise=ToastRise(age-Double(row)*0.025-min(0.30,Double(x)*0.00132))
                    x+=glyph.typographicBounds.width
                    guard rise.opacity>0 else{continue}
                    var copy=ctx
                    copy.opacity*=rise.opacity
                    copy.translateBy(x:0,y:rise.offset)
                    copy.draw(glyph)
                }
            }
        }
    }
}

extension View {
    @ViewBuilder func toastWave(_ age:Double)->some View {
        if #available(macOS 15.0,*) {
            self.textRenderer(ToastWave(age:age))
        } else {
            let rise=ToastRise(age)
            self.offset(y:rise.offset).opacity(rise.opacity)
        }
    }
}
