//
//  DetectionOverlayView.swift
//  ObjectDetection-CoreML
//
//  Draws bounding boxes and labels over the camera preview.
//  Expects detections with rects in normalized [0,1] coordinates.
//

import UIKit

final class DetectionOverlayView: UIView {

    var detections: [Detection] = [] {
        didSet { setNeedsDisplay() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isOpaque = false
        backgroundColor = .clear
    }

    override func draw(_ rect: CGRect) {
        guard let ctx = UIGraphicsGetCurrentContext() else { return }

        let boxColor = UIColor.systemGreen
        let textColor = UIColor.white
        let font = UIFont.systemFont(ofSize: 12, weight: .bold)

        for d in detections {
            // Convert normalized [0,1] to view coordinates
            let x = d.rect.origin.x * bounds.width
            let y = d.rect.origin.y * bounds.height
            let w = d.rect.width * bounds.width
            let h = d.rect.height * bounds.height
            let boxRect = CGRect(x: x, y: y, width: w, height: h)

            ctx.setStrokeColor(boxColor.cgColor)
            ctx.setLineWidth(3)
            ctx.stroke(boxRect)

            let label = "\(d.label) \(Int(d.confidence * 100))%"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: textColor
            ]
            let size = (label as NSString).size(withAttributes: attrs)
            let textRect = CGRect(x: boxRect.minX, y: boxRect.minY - size.height - 4, width: size.width + 8, height: size.height + 4)
            if textRect.minY < 0 {
                // Draw label below box if no room above
                let below = CGRect(x: boxRect.minX, y: boxRect.maxY + 2, width: textRect.width, height: textRect.height)
                ctx.setFillColor(UIColor.systemGreen.withAlphaComponent(0.9).cgColor)
                ctx.fill(below)
                (label as NSString).draw(at: CGPoint(x: below.minX + 4, y: below.minY + 2), withAttributes: attrs)
            } else {
                ctx.setFillColor(UIColor.systemGreen.withAlphaComponent(0.9).cgColor)
                ctx.fill(textRect)
                (label as NSString).draw(at: CGPoint(x: textRect.minX + 4, y: textRect.minY + 2), withAttributes: attrs)
            }
        }
    }
}
