import SquatCore
import SwiftUI

enum Palette {
    static let background = Color(red: 0.05, green: 0.06, blue: 0.08)
    static let card = Color.white.opacity(0.06)
    static let hit = Color(red: 0.72, green: 1.0, blue: 0.32)
    static let miss = Color(red: 1.0, green: 0.62, blue: 0.25)
    static let alert = Color(red: 1.0, green: 0.36, blue: 0.36)
    static let figure = Color.white
    static let faint = Color.white.opacity(0.35)
}

/// Side-on stick figure of you, posed from your thigh angle (phone) and head tilt (AirPods).
struct StickFigureView: View {
    var thighAngle: Double
    var headTilt: Double
    var targetAngle: Double
    var showGhost = true

    var body: some View {
        Canvas { context, size in
            let pose = SquatPose.make(thighAngle: thighAngle, headTilt: headTilt)
            let ghost = SquatPose.make(thighAngle: targetAngle)

            // World window, in figure units (about a metre each).
            let world = CGRect(x: -0.75, y: -0.08, width: 1.6, height: 1.85)
            let scale = min(size.width / world.width, size.height / world.height)
            let offsetX = (size.width - world.width * scale) / 2
            func p(_ q: Point2) -> CGPoint {
                CGPoint(x: offsetX + (q.x - world.minX) * scale,
                        y: size.height - (q.y - world.minY) * scale)
            }
            let hit = thighAngle >= targetAngle
            let progress = min(1, thighAngle / targetAngle)
            let thighColor = hit ? Palette.hit : Palette.figure.opacity(0.55 + 0.45 * progress)

            // Floor.
            var floor = Path()
            floor.move(to: p(Point2(world.minX + 0.1, 0)))
            floor.addLine(to: p(Point2(world.maxX - 0.1, 0)))
            context.stroke(floor, with: .color(Palette.faint), lineWidth: 2)

            // Target depth: a ghost of you at your goal, and the knee-height line.
            if showGhost {
                context.stroke(limbs(ghost, p), with: .color(Palette.faint.opacity(0.45)),
                               style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round, dash: [2, 7]))
                var line = Path()
                line.move(to: p(Point2(pose.knee.x - 0.65, pose.knee.y)))
                line.addLine(to: p(Point2(pose.knee.x + 0.12, pose.knee.y)))
                context.stroke(line, with: .color(hit ? Palette.hit.opacity(0.7) : Palette.faint),
                               style: StrokeStyle(lineWidth: 1.5, dash: [6, 6]))
                let label = Text("PARALLEL").font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(hit ? Palette.hit : Palette.faint)
                context.draw(label, at: p(Point2(pose.knee.x - 0.65, pose.knee.y - 0.03)), anchor: .topLeading)
            }

            // Arc at the knee showing the thigh angle from vertical.
            let r = 0.16 * scale
            var arc = Path()
            arc.addArc(center: p(pose.knee), radius: r,
                       startAngle: .degrees(-90), endAngle: .degrees(-90 - thighAngle), clockwise: true)
            context.stroke(arc, with: .color(thighColor.opacity(0.8)), lineWidth: 3)

            let body = StrokeStyle(lineWidth: max(6, scale * 0.045), lineCap: .round, lineJoin: .round)
            context.stroke(limbs(pose, p, includeThigh: false), with: .color(Palette.figure), style: body)
            var thigh = Path()
            thigh.move(to: p(pose.knee))
            thigh.addLine(to: p(pose.hip))
            context.stroke(thigh, with: .color(thighColor), style: body)

            let headCenter = p(pose.headCenter)
            let hr = pose.headRadius * scale
            context.fill(Path(ellipseIn: CGRect(x: headCenter.x - hr, y: headCenter.y - hr, width: hr * 2, height: hr * 2)),
                         with: .color(Palette.figure))
            // AirPod, so you can see which way the head is facing.
            let ear = CGRect(x: headCenter.x - hr * 0.25, y: headCenter.y - hr * 0.15, width: hr * 0.4, height: hr * 0.55)
            context.fill(Path(roundedRect: ear, cornerRadius: hr * 0.2), with: .color(Palette.background.opacity(0.6)))

            // Phone in the front pocket.
            let pocket = Point2(pose.knee.x + (pose.hip.x - pose.knee.x) * 0.6, pose.knee.y + (pose.hip.y - pose.knee.y) * 0.6)
            let pc = p(pocket)
            let phone = Path(roundedRect: CGRect(x: -0.025 * scale, y: -0.06 * scale, width: 0.05 * scale, height: 0.12 * scale),
                             cornerRadius: 0.012 * scale)
            var phoneContext = context
            phoneContext.translateBy(x: pc.x, y: pc.y)
            phoneContext.rotate(by: .degrees(-thighAngle))
            phoneContext.fill(phone, with: .color(thighColor))
            phoneContext.stroke(phone, with: .color(Palette.background), lineWidth: 2)

            let hipPoint = p(pose.hip)
            context.fill(Path(ellipseIn: CGRect(x: hipPoint.x - 7, y: hipPoint.y - 7, width: 14, height: 14)),
                         with: .color(thighColor))
        }
        .accessibilityElement()
        .accessibilityLabel("Squat figure, thigh at \(Int(thighAngle)) degrees")
    }

    private func limbs(_ pose: SquatPose, _ p: (Point2) -> CGPoint, includeThigh: Bool = true) -> Path {
        var path = Path()
        path.move(to: p(pose.toe))
        path.addLine(to: p(pose.ankle))
        path.addLine(to: p(pose.knee))
        if includeThigh {
            path.addLine(to: p(pose.hip))
        } else {
            path.move(to: p(pose.hip))
        }
        path.addLine(to: p(pose.shoulder))
        path.addLine(to: p(pose.hand))
        if !includeThigh { return path }
        // Ghost gets a head outline too.
        let c = pose.headCenter
        let r = pose.headRadius
        path.move(to: p(Point2(c.x + r, c.y)))
        for i in 1...24 {
            let a = Double(i) / 24 * 2 * .pi
            path.addLine(to: p(Point2(c.x + cos(a) * r, c.y + sin(a) * r)))
        }
        return path
    }
}

#Preview {
    VStack {
        StickFigureView(thighAngle: 0, headTilt: 0, targetAngle: 90)
        StickFigureView(thighAngle: 95, headTilt: 10, targetAngle: 90)
    }
    .background(Palette.background)
}
