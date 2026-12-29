import SwiftUI

// Run one damped squash and rebound on entry. Opposing scale factors keep
// the mark's area constant and the rotation stays centered in its own slot.
struct JellyBounce:GeometryEffect {
    static let duration:TimeInterval=0.38
    var progress:CGFloat
    var intensity:CGFloat=1
    var animatableData:CGFloat {
        get{progress}
        set{progress=newValue}
    }
    static func pulse(_ t:CGFloat)->CGFloat {
        guard t>0 && t<1 else{return 0}
        return 0.115*sin(4 * .pi * t)*(1-t)*(1-t)
    }
    func effectValue(size:CGSize)->ProjectionTransform {
        let wave=Self.pulse(progress)*intensity
        guard wave != 0 else{return ProjectionTransform(CGAffineTransform.identity)}
        let x=size.width/2,y=size.height/2
        let stretch=1+wave
        let transform=CGAffineTransform(translationX:x,y:y)
            .rotated(by:-0.55*wave)
            .scaledBy(x:stretch,y:1/stretch)
            .translatedBy(x:-x,y:-y)
        return ProjectionTransform(transform)
    }
}

struct HoverJelly:ViewModifier {
    let active:Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content:Self.Content)->some View {
        let play=active && !reduceMotion
        content.animation(play ? .linear(duration:JellyBounce.duration):nil) { mark in
            mark.modifier(JellyBounce(progress:play ? 1:0))
        }
    }
}

// Surface and relief are purely visual. The AppKit targets and the countdown
// stay on the same grid even when the foreground tilts towards the pointer.
struct HoverSurface:View {
    let tint:Color
    var body:some View {
        let shape=RoundedRectangle(cornerRadius:9,style:.continuous)
        shape.fill(LinearGradient(colors:[tint.opacity(0.32),tint.opacity(0.14),tint.opacity(0.08)],startPoint:.topLeading,endPoint:.bottomTrailing))
            .overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.52),tint.opacity(0.22),tint.opacity(0.06)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.7))
            .allowsHitTesting(false)
    }
}

// Orthographic projection of a pitched, yawed face. Keeping the transform
// affine lets small text and vector marks render at the display's native scale.
private struct HoverTilt:GeometryEffect {
    var yaw:CGFloat
    var animatableData:CGFloat {
        get{yaw}
        set{yaw=newValue}
    }
    func effectValue(size:CGSize)->ProjectionTransform {
        let pitch=yaw*0.68
        let a=cos(yaw),c=sin(yaw)*sin(pitch),d=cos(pitch)
        return ProjectionTransform(CGAffineTransform(a:a,b:0,c:c,d:d,tx:((1-a)*size.width-c*size.height)/2,ty:(1-d)*size.height/2))
    }
}

struct HoverRelief:ViewModifier {
    let active:Bool
    let lean:CGFloat
    let tint:Color
    let count:Int
    let icon:Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content:Self.Content)->some View {
        let position=active && !reduceMotion ? lean:0
        let extent:CGFloat=icon ? (count==3 ? 1.3:1.7):(count>5 ? 0.6:1)
        let lift:CGFloat=icon ? (count==3 ? 0.65:1.35):0.5
        let zoom:CGFloat=icon ? (count==3 ? 1.035:1.10):1
        // The small type stays parallel to the display for sharp stems.
        let angle:CGFloat=active && icon && !reduceMotion ? 0.25+position*0.16:0
        content
            .overlay {
                if active {
                    LinearGradient(colors:[.white.opacity(icon ? 0.55:0.4),.clear,.clear,.black.opacity(icon ? 0.15:0.09)],startPoint:.topLeading,endPoint:.bottomTrailing)
                        .mask(content).allowsHitTesting(false)
                }
            }
            .background {
                if active {
                    // A continuous, darkened side wall follows the original
                    // silhouette, including holes in glyphs and custom logos.
                    ZStack {
                        tint.overlay(.black.opacity(0.68)).mask(content)
                            .offset(x:extent*0.32,y:extent)
                        tint.overlay(.black.opacity(0.38)).mask(content)
                            .offset(x:extent*0.16,y:extent*0.5)
                    }.allowsHitTesting(false)
                }
            }
            .compositingGroup()
            .shadow(color:active ? .black.opacity(0.85):.clear,radius:active ? extent:0,x:0.45,y:active ? extent*1.55:0)
            // Only interpolate local transforms. The panel itself grows by a
            // countdown row on entry, and must not animate the anchor with it.
            .animation(reduceMotion ? nil:.easeOut(duration:0.12)) { face in
                face.modifier(HoverTilt(yaw:angle)).offset(x:icon ? position:0)
            }
            .animation(reduceMotion ? nil:.spring(duration:0.2,bounce:0.14)) { face in
                face.scaleEffect(active && !reduceMotion ? zoom:1).offset(y:active ? -lift:0)
            }
    }
}
