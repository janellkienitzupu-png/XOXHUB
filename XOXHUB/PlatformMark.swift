import SwiftUI

// Keep the glyphs crisp at menu-bar scale, including on external displays.
struct PlatformMark:View {
    let service:Service
    var side:CGFloat=18
    var body:some View {
        Canvas {context,size in
            context.scaleBy(x:size.width/24,y:size.height/24)
            func point(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:x,y:y)}
            switch service {
            case .codex:
                let background=Path(roundedRect:CGRect(x:0.5,y:0.5,width:23,height:23),cornerRadius:7,style:.continuous)
                context.fill(background,with:.linearGradient(Gradient(colors:[Color(red:0.22,green:0.8,blue:1),Color(red:0.07,green:0.37,blue:1)]),startPoint:point(5,1),endPoint:point(18,23)))
                var prompt=Path()
                prompt.move(to:point(6,7.8));prompt.addLine(to:point(10.3,12));prompt.addLine(to:point(6,16.2))
                prompt.move(to:point(12.8,16.2));prompt.addLine(to:point(18,16.2))
                context.stroke(prompt,with:.color(.white),style:StrokeStyle(lineWidth:2.35,lineCap:.round,lineJoin:.round))
            case .agy:
                let p=Path { p in
                    p.move(to:point(0.6,18))
                    p.addCurve(to:point(12,3.2),control1:point(6.7,16),control2:point(6,3.2))
                    p.addCurve(to:point(23.4,18),control1:point(18,3.2),control2:point(17.3,16))
                    p.addCurve(to:point(22.1,20.6),control1:point(24.5,18.7),control2:point(23.7,20.9))
                    p.addCurve(to:point(12,11.6),control1:point(16.5,20),control2:point(14.3,11.6))
                    p.addCurve(to:point(1.9,20.6),control1:point(9.7,11.6),control2:point(7.5,20))
                    p.addCurve(to:point(0.6,18),control1:point(0.3,20.9),control2:point(-0.5,18.7))
                }
                let spectrum=Gradient(colors:[.cyan,Color(red:0.23,green:0.48,blue:1),Color(red:0.62,green:0.44,blue:1),Color(red:1,green:0.34,blue:0.47),.orange])
                context.fill(p,with:.linearGradient(spectrum,startPoint:point(2,12),endPoint:point(22,12)))
            case .claude:
                context.translateBy(x:12,y:12)
                for i in 0..<13 {
                    context.rotate(by:.degrees(360.0/13))
                    let r:CGFloat=i%3==0 ? 10.6:11.7
                    let ray=Path { p in
                        p.move(to:point(-0.9,-1.45));p.addLine(to:point(r-0.2,-1.2))
                        p.addLine(to:point(r,1.15));p.addLine(to:point(-0.9,1.5));p.closeSubpath()
                    }
                    context.fill(ray,with:.color(Color(red:1,green:0.53,blue:0.32)))
                }
            case .grok:
                let arc=Path { p in
                    p.addArc(center:point(12,12),radius:9.55,startAngle:.degrees(-22),endAngle:.degrees(116),clockwise:false)
                    p.move(to:point(4.274,17.613))
                    p.addArc(center:point(12,12),radius:9.55,startAngle:.degrees(144),endAngle:.degrees(294),clockwise:false)
                }
                context.stroke(arc,with:.color(.white),style:StrokeStyle(lineWidth:2.6,lineCap:.round))
                let slash=Path { p in
                    p.move(to:point(0.5,23.5));p.addLine(to:point(10.1,10.1))
                    p.addLine(to:point(23.5,0.5));p.addLine(to:point(14.4,14.4));p.closeSubpath()
                }
                context.fill(slash,with:.color(.white))
            }
        }.frame(width:side,height:side).accessibilityHidden(true)
    }
}
