import SwiftUI

struct AgentAvatar: View {
    let face: AgentFace
    var waiting = false
    var active = false
    var body: some View {
        Canvas { ctx, size in
            let side = min(size.width,size.height)
            ctx.translateBy(x:(size.width-side)/2,y:(size.height-side)/2)
            ctx.scaleBy(x:side/64,y:side/64)
            let tone: Color = waiting ? .orange : .cyan
            func oval(_ x:Double, _ y:Double, _ w:Double, _ h:Double, _ color:Color) {
                ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:w,height:h)), with:.color(color))
            }
            func pixel(_ x:Int, _ y:Int, _ w:Int, _ h:Int, _ color:Color) {
                ctx.fill(Path(CGRect(x:x*4,y:y*4,width:w*4,height:h*4)),with:.color(color))
            }
            switch face {
            case .glyphs:
                for (i,c) in [Color.blue,.orange,.green].enumerated() { oval(Double(i*20+3),25,14,14,c.opacity(active || waiting || i == 0 ? 1 : 0.55)) }
            case .pixel:
                pixel(5,3,7,1,.indigo); pixel(3,4,10,4,.blue); pixel(4,8,8,1,.indigo)
                pixel(6,5,1,2,.white); pixel(10,5,1,2,.white); pixel(4,10,4,3,.blue); pixel(7,9,5,4,tone); pixel(9,12,3,2,.white)
            case .creatures:
                ctx.fill(Path(roundedRect:CGRect(x:9,y:11,width:46,height:44),cornerRadius:15),with:.linearGradient(Gradient(colors:[tone,.blue]),startPoint:CGPoint(x:16,y:14),endPoint:CGPoint(x:44,y:56)))
                oval(22,25,5,9,.black); oval(37,25,5,9,.black)
            case .firefly:
                oval(24,30,25,29,tone.opacity(0.20)); oval(27,35,17,22,waiting ? .yellow : .mint)
                ctx.fill(Path(ellipseIn:CGRect(x:10,y:29,width:24,height:19)),with:.linearGradient(Gradient(colors:[.indigo,.blue]),startPoint:CGPoint(x:12,y:34),endPoint:CGPoint(x:32,y:42)))
                ctx.fill(Path(ellipseIn:CGRect(x:30,y:30,width:23,height:18)),with:.linearGradient(Gradient(colors:[.blue,tone]),startPoint:CGPoint(x:31,y:30),endPoint:CGPoint(x:52,y:46)))
                ctx.fill(Path(roundedRect:CGRect(x:10,y:10,width:43,height:20),cornerRadius:10),with:.linearGradient(Gradient(colors:[.blue.opacity(0.9),Color(red:0.10,green:0.12,blue:0.26)]),startPoint:CGPoint(x:10,y:10),endPoint:CGPoint(x:38,y:26)))
                oval(20,18,4,active || waiting ? 6 : 3,.white); oval(38,18,4,active || waiting ? 6 : 3,.white)
                oval(48,5,6,6,tone)
            }
        }.accessibilityLabel(face.rawValue)
    }
}

struct HaloArt: View {
    let style: HaloStyle
    let color: Color
    var thickness: Double = 1
    var reach: CGFloat = 0.7
    var velvet = false
    var phase: Double = 0
    var island = false

    var body: some View {
        Canvas { ctx,size in
            let w=size.width, h=size.height
            guard w>10,h>4 else { return }
            let inset: CGFloat = 3
            let left = max(inset,(1-reach)*w*0.3)
            let right = w-left
            let y = min(h-3,max(4,h*0.70))
            let r = min(12,y*0.6)
            var line = Path()
            if island {
                line = Path(roundedRect:CGRect(x:left,y:inset,width:right-left,height:max(2,h-2*inset)),cornerRadius:h/2)
            } else {
                line.move(to:CGPoint(x:0,y:inset))
                line.addLine(to:CGPoint(x:left-r,y:inset))
                line.addQuadCurve(to:CGPoint(x:left,y:r+inset),control:CGPoint(x:left,y:inset))
                line.addLine(to:CGPoint(x:left,y:y-r))
                line.addQuadCurve(to:CGPoint(x:left+r,y:y),control:CGPoint(x:left,y:y))
                line.addLine(to:CGPoint(x:right-r,y:y))
                line.addQuadCurve(to:CGPoint(x:right,y:y-r),control:CGPoint(x:right,y:y))
                line.addLine(to:CGPoint(x:right,y:r+inset))
                line.addQuadCurve(to:CGPoint(x:right+r,y:inset),control:CGPoint(x:right,y:inset))
                line.addLine(to:CGPoint(x:w,y:inset))
            }
            let width = CGFloat(max(0.4,thickness))
            if velvet {
                ctx.drawLayer { layer in layer.addFilter(.blur(radius:3));layer.stroke(line,with:.color(.black.opacity(0.95)),lineWidth:width*6) }
            }
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius:style == .volume || style == .nimbus ? 6 : 2.5))
                layer.stroke(line,with:.color(color.opacity(0.9)),lineWidth:width*(style == .volume ? 8 : 4))
            }
            switch style {
            case .pixel:
                ctx.stroke(line,with:.color(color),style:StrokeStyle(lineWidth:width*2.6,lineCap:.butt,dash:[4,2],dashPhase:phase*12))
            case .prism:
                ctx.stroke(line,with:.linearGradient(Gradient(colors:[.cyan,.white,.purple,.mint,color]),startPoint:.zero,endPoint:CGPoint(x:w,y:h)),lineWidth:width*2)
            case .bio, .rays, .nimbus:
                let count = style == .nimbus ? 95 : 48
                for i in 0..<count {
                    let u=Double(i)/Double(count-1)
                    let jitter=sin(Double(i)*53.31+phase*4)
                    let x=left+(right-left)*u
                    let glow=style == .nimbus ? 2.4+3.0*abs(jitter) : 0.7+1.3*abs(jitter)
                    let py=y+jitter*(style == .nimbus ? 4 : 2)
                    if style == .rays {
                        var ray=Path();ray.move(to:CGPoint(x:x,y:py-2));ray.addLine(to:CGPoint(x:x-4,y:py+4+abs(jitter)*3))
                        ctx.stroke(ray,with:.color(color.opacity(0.4)),lineWidth:width)
                    } else {
                        ctx.fill(Path(ellipseIn:CGRect(x:x,y:py-glow/2,width:glow*2,height:glow)),with:.color(color.opacity(0.2+0.45*abs(jitter))))
                    }
                }
                ctx.stroke(line,with:.color(color.opacity(0.8)),lineWidth:width)
            case .classic, .volume: ctx.stroke(line,with:.color(color),lineWidth:width*1.6)
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct WaveArt: View {
    let motion: StateMotion
    let color: Color
    let progress: Double
    var anchor: UnitPoint = .top
    var body: some View {
        Canvas { ctx,s in
            let t = min(1,max(0,progress)), origin=CGPoint(x:s.width*anchor.x,y:s.height*anchor.y)
            let fade=sin(.pi*min(1,t+0.025))
            switch motion {
            case .wave, .portal:
                let count = motion == .portal ? 5 : 1
                for i in 0..<count {
                    let p=max(0,t-Double(i)*0.046)
                    let x=(0.05+p*1.25)*s.width, y=(0.03+p*1.32)*s.height
                    let rect=CGRect(x:origin.x-x,y:origin.y-y,width:2*x,height:2*y)
                    let shape: Path = motion == .portal ? Path(roundedRect:rect,cornerRadius:max(4,p*70)) : Path(ellipseIn:rect)
                    ctx.stroke(shape,with:.color(color.opacity(0.72*fade/(1+Double(i)*0.4))),lineWidth:motion == .portal ? 1.5 : 3)
                }
            case .comet:
                for i in 0..<32 {
                    let p=max(0,t-Double(i)*0.004)
                    for direction in [-1.0,1.0] {
                        let x=origin.x+direction*p*s.width*0.65, y=origin.y+sin(p * .pi)*s.height*0.49
                        let d=2+4*(1-Double(i)/32)
                        ctx.fill(Path(ellipseIn:CGRect(x:x,y:y,width:d,height:d)),with:.color(color.opacity(fade*(1-Double(i)/32))))
                    }
                }
            case .aurora:
                for i in 0..<6 {
                    var curve=Path()
                    for n in 0...70 {
                        let x=Double(n)/70
                        let y=origin.y+(0.12+0.18*sin(x*7+t*5+Double(i)*0.2))*s.height*t+s.height*t*0.3
                        let p=CGPoint(x:x*s.width,y:y)
                        if n==0 {curve.move(to:p)} else {curve.addLine(to:p)}
                    }
                    ctx.drawLayer { layer in layer.addFilter(.blur(radius:2));layer.stroke(curve,with:.color((i.isMultiple(of:2) ? color : .mint).opacity(fade*0.36)),lineWidth:4) }
                }
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct ArrivalArt: View {
    let motion: DropMotion
    let progress: Double
    var thumbnail: NSImage?
    var filename = ""
    var body: some View {
        GeometryReader { geo in
            let t=min(1,max(0,progress)), travel=sin(.pi*t)
            let wobble = motion == .bungee ? sin(t*18)*exp(-4*t) : 0
            ZStack {
                if motion == .wave { WaveArt(motion:.wave,color:.cyan,progress:t) }
                VStack(spacing:3) {
                    if let thumbnail { Image(nsImage:thumbnail).resizable().scaledToFit().frame(maxHeight:54) }
                    else {Image(systemName:motion == .saucer ? "sparkles" : "doc.fill").font(.system(size:17))}
                    if !filename.isEmpty {Text(filename).font(.caption2).lineLimit(1)}
                }
                .padding(6).frame(minWidth:26)
                .background(motion == .polaroid ? Color.white : Color.indigo.opacity(0.75),in:RoundedRectangle(cornerRadius:motion == .bubble ? 30 : 5))
                .foregroundStyle(motion == .polaroid ? .black : .white)
                .overlay { if motion == .bubble {Circle().stroke(LinearGradient(colors:[.pink,.cyan,.yellow],startPoint:.top,endPoint:.bottom),lineWidth:2)} }
                .rotationEffect(.degrees(motion == .polaroid ? -12+20*t : motion == .saucer ? sin(t*10)*15 : 0))
                .rotation3DEffect(.degrees(motion == .trapdoor ? 65*(1-travel) : 0),axis:(x:1,y:0,z:0))
                .scaleEffect(x:motion == .bubble ? 0.65+0.55*travel : 1,y:motion == .blind ? max(0.06,travel) : 1,anchor:.top)
                .position(x:geo.size.width*(motion == .saucer ? 0.5+0.24*sin(t*2 * .pi) : 0.5),y:geo.size.height*(0.12+0.5*travel+0.28*wobble))
                .opacity(min(1,travel*5))
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}
