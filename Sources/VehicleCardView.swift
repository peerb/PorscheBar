import AppKit

/// Custom NSView displayed as the first item in the status bar menu.
/// Shows the vehicle image with angle switcher, name, and key stats.
class VehicleCardView: NSView {

    static let cardWidth:    CGFloat = 340
    static let imageHeight:  CGFloat = 150
    static let buttonRowH:   CGFloat = 24
    static let totalHeight:  CGFloat = 240

    private let imageView      = NSImageView()
    private let segmentedControl = NSSegmentedControl()
    private let nameLabel      = NSTextField(labelWithString: "")
    private let statsLabel     = NSTextField(labelWithString: "")
    private var highlighted    = false

    private var currentVin: String = ""
    private var angleImages: [String: NSImage] = [:]
    /// Ordered angle keys matching the segmented control's segment indices.
    private var availableAngleKeys: [String] = []
    private var selectedAngle: String = ""

    private static let angleLabels: [(key: String, title: String)] = [
        ("frontView", "Front"),
        ("sideView",  "Side"),
        ("rearView",  "Rear"),
        ("topView",   "Top"),
    ]

    private static func anglePreferenceKey(for vin: String) -> String {
        "imageAngle_\(vin)"
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setup()
    }
    required init?(coder: NSCoder) { fatalError() }

    private func setup() {
        let inset:   CGFloat = 14
        let nameH:   CGFloat = 18
        let statsH:  CGFloat = 16
        let gap:     CGFloat = 6
        let bottomPad: CGFloat = 10

        imageView.frame = NSRect(x: 0,
                                 y: Self.totalHeight - Self.imageHeight,
                                 width: Self.cardWidth,
                                 height: Self.imageHeight)
        imageView.imageScaling  = .scaleProportionallyDown
        imageView.imageAlignment = .alignTop
        imageView.wantsLayer = true
        imageView.layer?.masksToBounds = true
        addSubview(imageView)

        // Segmented control sits below the image with spacing
        let segInset: CGFloat = 40
        let segY = Self.totalHeight - Self.imageHeight - Self.buttonRowH - 6
        segmentedControl.frame = NSRect(x: segInset, y: segY,
                                        width: Self.cardWidth - segInset * 2, height: Self.buttonRowH)
        segmentedControl.segmentStyle = .automatic
        segmentedControl.trackingMode = .selectOne
        segmentedControl.controlSize = .small
        segmentedControl.font = NSFont.systemFont(ofSize: 10)
        segmentedControl.target = self
        segmentedControl.action = #selector(segmentChanged(_:))
        addSubview(segmentedControl)

        let nameY = bottomPad + statsH + gap
        nameLabel.frame = NSRect(x: inset, y: nameY,
                                 width: Self.cardWidth - inset * 2, height: nameH)
        nameLabel.font = NSFont.systemFont(ofSize: 13, weight: .semibold)
        nameLabel.lineBreakMode = .byTruncatingTail
        addSubview(nameLabel)

        statsLabel.frame = NSRect(x: inset, y: bottomPad,
                                  width: Self.cardWidth - inset * 2, height: statsH)
        statsLabel.font = NSFont.systemFont(ofSize: 11, weight: .regular)
        statsLabel.lineBreakMode = .byTruncatingTail
        addSubview(statsLabel)

        refreshColors()
    }

    // MARK: - Configuration

    /// Update the card with vehicle data from the API client.
    func configure(vehicle: PCVehicleListItem, vin: String) {
        let client = PorscheAPIClient.shared
        currentVin = vin

        let year = vehicle.year
        nameLabel.stringValue = year.isEmpty ? vehicle.displayName : "\(year) \(vehicle.displayName)"
        statsLabel.stringValue = formatStats(vehicle: vehicle, vin: vin, client: client)

        loadAngleImages(for: vin, from: client)
        refreshColors()
    }

    private func loadAngleImages(for vin: String, from client: PorscheAPIClient) {
        angleImages = client.vehicleImages[vin] ?? [:]
        let available = Self.angleLabels.filter { angleImages[$0.key] != nil }
        availableAngleKeys = available.map(\.key)
        selectedAngle = resolveSelectedAngle(for: vin)
        imageView.image = angleImages[selectedAngle]
        buildSegments(available: available)
    }

    private func resolveSelectedAngle(for vin: String) -> String {
        let saved = UserDefaults.standard.string(forKey: Self.anglePreferenceKey(for: vin))
        if let saved, angleImages[saved] != nil { return saved }
        return availableAngleKeys.first ?? ""
    }

    // MARK: - Segmented Control

    private func buildSegments(available: [(key: String, title: String)]) {
        guard available.count > 1 else {
            segmentedControl.isHidden = true
            return
        }
        segmentedControl.isHidden = false
        segmentedControl.segmentCount = available.count

        for (i, (key, title)) in available.enumerated() {
            segmentedControl.setLabel(title, forSegment: i)
            segmentedControl.setWidth(0, forSegment: i) // auto-size
            if key == selectedAngle {
                segmentedControl.selectedSegment = i
            }
        }
    }

    @objc private func segmentChanged(_ sender: NSSegmentedControl) {
        let index = sender.selectedSegment
        guard index >= 0, index < availableAngleKeys.count else { return }

        let angle = availableAngleKeys[index]
        guard let img = angleImages[angle] else { return }

        selectedAngle = angle
        imageView.image = img
        UserDefaults.standard.set(angle, forKey: Self.anglePreferenceKey(for: currentVin))
    }

    // MARK: - Stats Formatting

    private func formatStats(vehicle: PCVehicleListItem, vin: String, client: PorscheAPIClient) -> String {
        var parts: [String] = []

        if vehicle.isElectric {
            if let soc = client.lastSOC { parts.append("\u{1F50B} \(soc)%") }
            if let range = client.lastRange { parts.append(range) }
        }
        if let km = client.mileageKm[vin] {
            let formatted = NumberFormatter.localizedString(from: NSNumber(value: km), number: .decimal)
            parts.append("\(formatted) km")
        }
        if let locked = client.isLocked[vin] {
            parts.append(locked ? "\u{1F512} Locked" : "\u{1F513} Unlocked")
        }

        return parts.joined(separator: "   ")
    }

    // MARK: - Highlight

    /// Toggle the highlight state (called by NSMenuDelegate).
    func setHighlighted(_ on: Bool) {
        guard on != highlighted else { return }
        highlighted = on
        needsDisplay = true
        refreshColors()
    }

    private func refreshColors() {
        if highlighted {
            nameLabel.textColor  = .selectedMenuItemTextColor
            statsLabel.textColor = .selectedMenuItemTextColor
        } else {
            nameLabel.textColor  = .labelColor
            statsLabel.textColor = .secondaryLabelColor
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        if highlighted {
            NSColor.selectedContentBackgroundColor.setFill()
            bounds.fill()
        }
        super.draw(dirtyRect)
    }
}
