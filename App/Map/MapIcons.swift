import FlightCore
import SwiftUI
import UIKit

/// Symbols drawn in code so they stay sharp and match the palette.
enum MapIcons {
    static func all() -> [String: UIImage] {
        let blue = UIColor(Ink.airport), dark = UIColor(Ink.bg), white = UIColor(Ink.text)
        return [
            "airport": disc(blue, runway: true), "airport-small": ring(UIColor(Ink.muted)), "airport-tower": disc(UIColor(Ink.ok), runway: true),
            "airport-military": disc(UIColor(Ink.muted), runway: true), "airport-glider": letter("G", blue), "airport-heliport": letter("H", blue),
            "airport-closed": draw(22) { c, s in
                UIColor(Ink.warning).setStroke()
                c.setLineWidth(3)
                c.move(to: CGPoint(x: 4, y: 4)); c.addLine(to: CGPoint(x: s - 4, y: s - 4))
                c.move(to: CGPoint(x: s - 4, y: 4)); c.addLine(to: CGPoint(x: 4, y: s - 4))
                c.strokePath()
            },
            "navaid": draw(20) { c, s in
                let p = UIBezierPath()
                for i in 0..<6 {
                    let a = Double(i) * .pi / 3, q = CGPoint(x: s / 2 + cos(a) * 8, y: s / 2 + sin(a) * 8)
                    i == 0 ? p.move(to: q) : p.addLine(to: q)
                }
                p.close(); dark.setFill(); p.fill()
                p.lineWidth = 2; UIColor(red: 0.73, green: 0.65, blue: 1, alpha: 1).setStroke(); p.stroke()
                UIColor(red: 0.73, green: 0.65, blue: 1, alpha: 1).setFill()
                c.fillEllipse(in: CGRect(x: s / 2 - 1.5, y: s / 2 - 1.5, width: 3, height: 3))
            },
            "point": triangle(UIColor(Ink.muted), filled: false), "point-compulsory": triangle(UIColor(Ink.muted), filled: true),
            "obstacle": draw(16) { c, s in
                UIColor(Ink.caution).setStroke()
                c.setLineWidth(2)
                c.addLines(between: [CGPoint(x: 3, y: s - 2), CGPoint(x: s / 2, y: 3), CGPoint(x: s - 3, y: s - 2)])
                c.strokePath()
            },
            "stop": draw(20) { c, s in
                dark.setFill(); c.fillEllipse(in: CGRect(x: 2, y: 2, width: s - 4, height: s - 4))
                white.setStroke(); c.setLineWidth(3); c.strokeEllipse(in: CGRect(x: 4, y: 4, width: s - 8, height: s - 8))
            },
            "ownship": ownship(),
            "traffic-0": arrow(UIColor(Ink.text), filled: false), "traffic-1": arrow(UIColor(Ink.caution), filled: true), "traffic-2": arrow(UIColor(Ink.warning), filled: true),
            "traffic-0-still": diamond(UIColor(Ink.text), filled: false), "traffic-1-still": diamond(UIColor(Ink.caution), filled: true), "traffic-2-still": diamond(UIColor(Ink.warning), filled: true),
        ]
    }

    static func icon(for a: Airport) -> String {
        switch a.kind {
        case .closed: "airport-closed"
        case .glider: "airport-glider"
        case .heliport, .heliportMilitary: "airport-heliport"
        case .military: "airport-military"
        default: a.hasTower ? "airport-tower" : "airport"
        }
    }

    private static func draw(_ size: CGFloat, _ body: @escaping (CGContext, CGFloat) -> Void) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { body($0.cgContext, size) }
    }

    private static func disc(_ color: UIColor, runway: Bool) -> UIImage {
        draw(24) { c, s in
            UIColor(Ink.bg).setFill(); c.fillEllipse(in: CGRect(x: 1, y: 1, width: s - 2, height: s - 2))
            color.setFill(); c.fillEllipse(in: CGRect(x: 3, y: 3, width: s - 6, height: s - 6))
            UIColor(Ink.bg).setStroke(); c.setLineWidth(3.5); c.setLineCap(.round)
            c.move(to: CGPoint(x: 8, y: s - 8)); c.addLine(to: CGPoint(x: s - 8, y: 8)); c.strokePath()
        }
    }

    private static func ring(_ color: UIColor) -> UIImage {
        draw(16) { c, s in
            UIColor(Ink.bg).setFill(); c.fillEllipse(in: CGRect(x: 1, y: 1, width: s - 2, height: s - 2))
            color.setStroke(); c.setLineWidth(2); c.strokeEllipse(in: CGRect(x: 3, y: 3, width: s - 6, height: s - 6))
        }
    }

    private static func letter(_ text: String, _ color: UIColor) -> UIImage {
        draw(24) { c, s in
            UIColor(Ink.bg).setFill(); c.fillEllipse(in: CGRect(x: 1, y: 1, width: s - 2, height: s - 2))
            color.setStroke(); c.setLineWidth(2); c.strokeEllipse(in: CGRect(x: 3, y: 3, width: s - 6, height: s - 6))
            let a: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: 12, weight: .heavy), .foregroundColor: color]
            let size = (text as NSString).size(withAttributes: a)
            (text as NSString).draw(at: CGPoint(x: (s - size.width) / 2, y: (s - size.height) / 2), withAttributes: a)
        }
    }

    private static func triangle(_ color: UIColor, filled: Bool) -> UIImage {
        draw(16) { _, s in
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s / 2, y: 2)); p.addLine(to: CGPoint(x: s - 2, y: s - 3)); p.addLine(to: CGPoint(x: 2, y: s - 3)); p.close()
            (filled ? color : UIColor(Ink.bg)).setFill(); p.fill()
            color.setStroke(); p.lineWidth = 2; p.stroke()
        }
    }

    /// Other aircraft, pointing along its track.
    private static func arrow(_ color: UIColor, filled: Bool) -> UIImage {
        outline([(15, 3), (26, 26), (15, 20), (4, 26)], color, filled)
    }

    /// Other aircraft without a known track.
    private static func diamond(_ color: UIColor, filled: Bool) -> UIImage {
        outline([(15, 4), (26, 15), (15, 26), (4, 15)], color, filled)
    }

    private static func outline(_ points: [(CGFloat, CGFloat)], _ color: UIColor, _ filled: Bool) -> UIImage {
        draw(30) { _, _ in
            let p = UIBezierPath()
            for (i, q) in points.enumerated() { i == 0 ? p.move(to: CGPoint(x: q.0, y: q.1)) : p.addLine(to: CGPoint(x: q.0, y: q.1)) }
            p.close(); p.lineJoinStyle = .round
            UIColor(Ink.bg).setStroke(); p.lineWidth = 6; p.stroke()
            (filled ? color : UIColor(Ink.bg)).setFill(); p.fill()
            color.setStroke(); p.lineWidth = 2.5; p.stroke()
        }
    }

    private static func ownship() -> UIImage {
        draw(48) { _, s in
            let half: [(CGFloat, CGFloat)] = [(0, 3), (3, 10), (3, 18), (21, 27), (21, 31), (3, 27), (2, 38), (8, 42), (8, 45), (0, 43)]
            let p = UIBezierPath()
            p.move(to: CGPoint(x: s / 2, y: 3))
            for q in half.dropFirst() { p.addLine(to: CGPoint(x: s / 2 + q.0, y: q.1)) }
            for q in half.reversed() { p.addLine(to: CGPoint(x: s / 2 - q.0, y: q.1)) }
            p.close()
            UIColor(Ink.text).setFill(); UIColor(Ink.bg).setStroke()
            p.lineWidth = 2.5; p.lineJoinStyle = .round; p.fill(); p.stroke()
        }
    }
}
