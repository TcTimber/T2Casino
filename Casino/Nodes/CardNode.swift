import SpriteKit

/// A draggable, tappable card sprite.
/// The GameScene creates one CardNode per card and manages drag-to-table interactions.
final class CardNode: SKSpriteNode {

    let card: Card
    var isFaceUp: Bool = true { didSet { updateAppearance() } }
    var isSelected: Bool = false { didSet { updateSelectionHalo() } }
    var isHighlighted: Bool = false { didSet { updateHighlight() } }

    private let haloNode: SKShapeNode
    static let cardSize = CGSize(width: 70, height: 100)
    private static let cornerRadius: CGFloat = 8

    var onDropReceived: ((CardNode) -> Void)?

    init(card: Card, faceUp: Bool = true) {
        self.card = card
        self.haloNode = SKShapeNode(rectOf: CardNode.cardSize, cornerRadius: CardNode.cornerRadius)

        let texture = CardNode.renderTexture(card: card, faceUp: faceUp)
        super.init(texture: texture, color: .clear, size: CardNode.cardSize)

        self.isFaceUp = faceUp
        self.name = card.id.uuidString
        self.isUserInteractionEnabled = false

        haloNode.fillColor = .clear
        haloNode.strokeColor = .clear
        haloNode.lineWidth = 3
        haloNode.zPosition = 1
        addChild(haloNode)
    }

    required init?(coder aDecoder: NSCoder) { fatalError("Not used") }

    // MARK: - Rendering

    private static func renderTexture(card: Card, faceUp: Bool) -> SKTexture {
        let size = cardSize
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { ctx in
            let rect = CGRect(origin: .zero, size: size)
            let path = UIBezierPath(roundedRect: rect.insetBy(dx: 1, dy: 1), cornerRadius: cornerRadius)

            if faceUp {
                drawFace(card: card, in: rect, path: path, context: ctx)
            } else {
                drawBack(in: rect, path: path, context: ctx)
            }
        }
        return SKTexture(image: image)
    }

    private static func drawFace(card: Card, in rect: CGRect, path: UIBezierPath, context: UIGraphicsImageRendererContext) {
        UIColor.white.setFill()
        path.fill()
        UIColor(white: 0.75, alpha: 1).setStroke()
        path.lineWidth = 1.5
        path.stroke()

        let color: UIColor = card.suit.isRed ? .systemRed : .black
        let rankStr = card.rank.displayName
        let suitStr = card.suit.symbol

        let cornerFont = UIFont.systemFont(ofSize: 14, weight: .bold)
        let cornerAttrs: [NSAttributedString.Key: Any] = [.font: cornerFont, .foregroundColor: color]

        let cornerText = "\(rankStr)\n\(suitStr)"
        let cornerPara = NSMutableParagraphStyle()
        cornerPara.alignment = .center
        var attrs = cornerAttrs
        attrs[.paragraphStyle] = cornerPara

        let cornerNS = NSAttributedString(string: cornerText, attributes: attrs)
        cornerNS.draw(in: CGRect(x: 4, y: 4, width: 24, height: 36))

        let centerFont = UIFont.systemFont(ofSize: 28, weight: .semibold)
        let centerAttrs: [NSAttributedString.Key: Any] = [.font: centerFont, .foregroundColor: color]
        let centerText = "\(rankStr)\(suitStr)"
        let centerSize = (centerText as NSString).size(withAttributes: centerAttrs)
        let centerRect = CGRect(
            x: (rect.width - centerSize.width) / 2,
            y: (rect.height - centerSize.height) / 2,
            width: centerSize.width,
            height: centerSize.height
        )
        (centerText as NSString).draw(in: centerRect, withAttributes: centerAttrs)
    }

    private static func drawBack(in rect: CGRect, path: UIBezierPath, context: UIGraphicsImageRendererContext) {
        UIColor(red: 0.15, green: 0.25, blue: 0.55, alpha: 1).setFill()
        path.fill()
        UIColor(red: 0.1, green: 0.18, blue: 0.4, alpha: 1).setStroke()
        path.lineWidth = 1.5
        path.stroke()

        let insetPath = UIBezierPath(roundedRect: rect.insetBy(dx: 6, dy: 6), cornerRadius: 4)
        UIColor(red: 0.85, green: 0.75, blue: 0.45, alpha: 0.6).setStroke()
        insetPath.lineWidth = 1.5
        insetPath.stroke()

        let diamond = UIBezierPath()
        let cx = rect.midX, cy = rect.midY
        let dx: CGFloat = 12, dy: CGFloat = 16
        diamond.move(to: CGPoint(x: cx, y: cy - dy))
        diamond.addLine(to: CGPoint(x: cx + dx, y: cy))
        diamond.addLine(to: CGPoint(x: cx, y: cy + dy))
        diamond.addLine(to: CGPoint(x: cx - dx, y: cy))
        diamond.close()
        UIColor(red: 0.85, green: 0.75, blue: 0.45, alpha: 0.7).setFill()
        diamond.fill()
    }

    private func updateAppearance() {
        texture = CardNode.renderTexture(card: card, faceUp: isFaceUp)
    }

    // MARK: - Visual State

    private func updateSelectionHalo() {
        haloNode.strokeColor = isSelected ? .yellow : .clear
        if isSelected {
            let pulse = SKAction.sequence([
                SKAction.fadeAlpha(to: 0.5, duration: 0.4),
                SKAction.fadeAlpha(to: 1.0, duration: 0.4)
            ])
            haloNode.run(SKAction.repeatForever(pulse), withKey: "pulse")
        } else {
            haloNode.removeAction(forKey: "pulse")
            haloNode.alpha = 1
        }
    }

    private func updateHighlight() {
        haloNode.strokeColor = isHighlighted ? UIColor.systemGreen.withAlphaComponent(0.8) : .clear
    }

    // MARK: - Animations

    func flip(faceUp: Bool, duration: TimeInterval = 0.25) {
        let scaleDown = SKAction.scaleX(to: 0, duration: duration / 2)
        let scaleUp   = SKAction.scaleX(to: 1, duration: duration / 2)
        let swap = SKAction.run { [weak self] in self?.isFaceUp = faceUp }
        run(SKAction.sequence([scaleDown, swap, scaleUp]))
    }

    func fly(to destination: CGPoint, duration: TimeInterval = 0.3, completion: (() -> Void)? = nil) {
        let move = SKAction.move(to: destination, duration: duration)
        move.timingMode = .easeOut
        run(move) { completion?() }
    }

    func shake() {
        let dx: CGFloat = 6
        let shake = SKAction.sequence([
            SKAction.moveBy(x: -dx, y: 0, duration: 0.05),
            SKAction.moveBy(x:  dx, y: 0, duration: 0.05),
            SKAction.moveBy(x: -dx, y: 0, duration: 0.05),
            SKAction.moveBy(x:  dx, y: 0, duration: 0.05),
            SKAction.moveBy(x: 0,   y: 0, duration: 0)
        ])
        run(shake)
    }
}
