import AppKit

/// Create a scaled vehicle icon (36x20) for use in the vehicle switcher menu.
/// Returns `nil` if no image is cached for this VIN.
func vehicleIcon(for vin: String) -> NSImage? {
    guard let img = PorscheAPIClient.shared.vehicleIcons[vin] else { return nil }
    guard let scaled = img.copy() as? NSImage else { return nil }
    scaled.size = NSSize(width: 36, height: 20)
    return scaled
}
