//
//  ArrowOverlayView.swift
//  boxarrow
//
//  On-screen wayfinder: arrow with depth points to the box, or U-turn when facing away.
//

import UIKit

/// A view that shows either a direction arrow (with depth) or a U-turn signal when the target is behind you.
final class ArrowOverlayView: UIView {

    private let arrowSize: CGFloat = 64
    private let margin: CGFloat = 52

    // Arrow with depth: shadow + main shape
    private let arrowShadowLayer = CAShapeLayer()
    private let arrowMainLayer = CAShapeLayer()
    private let arrowContainer = CALayer()

    // U-turn: SF Symbol with shadow for depth
    private let uturnShadowView = UIImageView()
    private let uturnMainView = UIImageView()
    private let uturnLabel = UILabel()
    private let uturnStack = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        isUserInteractionEnabled = false
        backgroundColor = .clear

        // Arrow: shadow for depth
        arrowShadowLayer.fillColor = UIColor.black.withAlphaComponent(0.35).cgColor
        arrowShadowLayer.strokeColor = nil
        arrowShadowLayer.lineJoin = .round
        arrowShadowLayer.lineCap = .round
        arrowContainer.addSublayer(arrowShadowLayer)

        arrowMainLayer.fillColor = UIColor.systemOrange.cgColor
        arrowMainLayer.strokeColor = UIColor.white.cgColor
        arrowMainLayer.lineWidth = 2.5
        arrowMainLayer.lineJoin = .round
        arrowMainLayer.lineCap = .round
        arrowContainer.addSublayer(arrowMainLayer)

        layer.addSublayer(arrowContainer)

        // U-turn: SF Symbol with shadow
        let config = UIImage.SymbolConfiguration(pointSize: 52, weight: .bold)
        let uturnImage = UIImage(systemName: "arrow.uturn.backward", withConfiguration: config)
        uturnShadowView.image = uturnImage
        uturnShadowView.tintColor = UIColor.black.withAlphaComponent(0.4)
        uturnShadowView.contentMode = .scaleAspectFit
        uturnMainView.image = uturnImage
        uturnMainView.tintColor = .systemOrange
        uturnMainView.contentMode = .scaleAspectFit

        uturnLabel.text = "Turn around"
        uturnLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        uturnLabel.textColor = .white
        uturnLabel.layer.shadowColor = UIColor.black.cgColor
        uturnLabel.layer.shadowOffset = CGSize(width: 1, height: 1)
        uturnLabel.layer.shadowRadius = 2
        uturnLabel.layer.shadowOpacity = 0.8

        uturnStack.axis = .vertical
        uturnStack.alignment = .center
        uturnStack.spacing = 4
        uturnStack.addArrangedSubview(uturnMainView)
        uturnStack.addArrangedSubview(uturnLabel)
        uturnStack.isHidden = true
        addSubview(uturnShadowView)
        addSubview(uturnStack)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let center = CGPoint(x: bounds.midX, y: bounds.maxY - margin)

        // Arrow container: centered at bottom, with anchor for rotation
        arrowContainer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        arrowContainer.bounds = CGRect(x: 0, y: 0, width: arrowSize * 1.2, height: arrowSize * 1.2)
        arrowContainer.position = center
        updateArrowPath()

        // U-turn stack: icon + label, with shadow behind for depth
        let shadowOffset: CGFloat = 4
        let stackSize = CGSize(width: 100, height: 80)
        let stackFrame = CGRect(x: center.x - stackSize.width / 2, y: center.y - stackSize.height / 2, width: stackSize.width, height: stackSize.height)
        uturnStack.frame = stackFrame
        uturnShadowView.frame = stackFrame.offsetBy(dx: shadowOffset, dy: shadowOffset)
    }

    /// Wayfinding arrow: stem + arrowhead, with shadow for depth.
    private func updateArrowPath() {
        let w: CGFloat = arrowSize * 0.5
        let h: CGFloat = arrowSize
        let stemWidth: CGFloat = 14
        let headHeight: CGFloat = h * 0.5
        let shadowOffset: CGFloat = 4

        // Path in local coords: tip at top (y negative), base at bottom
        let path = UIBezierPath()
        // Arrowhead (triangle)
        path.move(to: CGPoint(x: 0, y: -h / 2))
        path.addLine(to: CGPoint(x: -w / 2, y: -h / 2 + headHeight))
        path.addLine(to: CGPoint(x: -stemWidth / 2, y: -h / 2 + headHeight))
        path.addLine(to: CGPoint(x: -stemWidth / 2, y: h / 2))
        path.addLine(to: CGPoint(x: stemWidth / 2, y: h / 2))
        path.addLine(to: CGPoint(x: stemWidth / 2, y: -h / 2 + headHeight))
        path.addLine(to: CGPoint(x: w / 2, y: -h / 2 + headHeight))
        path.close()

        arrowMainLayer.path = path.cgPath
        arrowMainLayer.bounds = path.bounds.insetBy(dx: -shadowOffset, dy: -shadowOffset)
        arrowMainLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        arrowMainLayer.position = CGPoint(x: arrowContainer.bounds.midX, y: arrowContainer.bounds.midY)

        var shadowTransform = CGAffineTransform(translationX: shadowOffset, y: shadowOffset)
        arrowShadowLayer.path = path.cgPath.copy(using: &shadowTransform)
        arrowShadowLayer.bounds = arrowMainLayer.bounds
        arrowShadowLayer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
        arrowShadowLayer.position = arrowMainLayer.position
    }

    /// Point the arrow toward the given screen point (target in front or off-screen).
    func pointToward(screenPoint: CGPoint) {
        arrowContainer.isHidden = false
        uturnStack.isHidden = true
        uturnShadowView.isHidden = true
        let center = CGPoint(x: bounds.midX, y: bounds.maxY - margin)
        let dx = screenPoint.x - center.x
        let dy = screenPoint.y - center.y
        let angle = atan2(dx, -dy)
        arrowContainer.transform = CATransform3DMakeRotation(angle, 0, 0, 1)
    }

    /// Show the U-turn signal (target is behind you — turn around).
    func showUTurn() {
        arrowContainer.isHidden = true
        uturnShadowView.isHidden = false
        uturnStack.isHidden = false
    }

    /// Show or hide the entire wayfinder (e.g. when no anchor).
    func setVisible(_ visible: Bool) {
        isHidden = !visible
    }
}
