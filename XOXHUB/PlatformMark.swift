import SwiftUI

// Keep the glyphs crisp at menu-bar scale, including on external displays.
struct PlatformMark:View {
    let service:Service
    var side:CGFloat=18
    private static let knot:Path = {
        var turn=Path()
        turn.move(to:CGPoint(x:0,y:19/sqrt(3.0)))
        turn.addLine(to:CGPoint(x:-19,y:0))
        turn.addLine(to:CGPoint(x:-19,y:-15.45))
        turn.addArc(center:CGPoint(x:-4,y:-15.45),radius:15,startAngle:.degrees(180),endAngle:.degrees(316.3),clockwise:false)
        var path=Path()
        for i in 0..<6 {path.addPath(turn,transform:CGAffineTransform(rotationAngle:CGFloat(i) * .pi / 3))}
        return path
    }()
    var body:some View {
        Canvas {context,size in
            context.scaleBy(x:size.width/24,y:size.height/24)
            func point(_ x:CGFloat,_ y:CGFloat)->CGPoint {CGPoint(x:x,y:y)}
            switch service {
            case .codex:
                // Draw the six turns at native resolution, down to the 13 pt tile.
                let tile=Path(roundedRect:CGRect(x:0.25,y:0.25,width:23.5,height:23.5),cornerRadius:6.25,style:.continuous)
                context.fill(tile,with:.linearGradient(Gradient(colors:[.white,Color(white:0.965)]),startPoint:point(12,2),endPoint:point(12,24)))
                context.translateBy(x:12,y:12)
                context.scaleBy(x:23.5/82,y:23.5/82)
                let knot=Self.knot
                let width:CGFloat=side<17 ? 4.65:side<24 ? 4.15:3.85
                let line=StrokeStyle(lineWidth:width,lineCap:.round,lineJoin:.round)
                let ink=Gradient(colors:[Color(red:0.32,green:0.34,blue:0.42),Color(red:0.14,green:0.16,blue:0.22),Color(red:0.08,green:0.10,blue:0.15)])
                context.stroke(knot,with:.linearGradient(ink,startPoint:point(0,-31),endPoint:point(0,30)),style:line)
                if side>=24 {
                    let sheen=Gradient(colors:[Color.white.opacity(0.27),Color.white.opacity(0.03)])
                    context.stroke(knot,with:.linearGradient(sheen,startPoint:point(0,-29),endPoint:point(0,7)),
                                   style:StrokeStyle(lineWidth:1.45,lineCap:.round,lineJoin:.round))
                }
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
