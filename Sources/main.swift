import AppKit

class AppDelegate: NSObject, NSApplicationDelegate {
    var statusItem: NSStatusItem?
    let refreshController = RefreshController()
    var isShowingCredentials: Bool = false

    // Weak refs so the NSMenuDelegate can toggle highlight on the card
    weak var cardMenuItem: NSMenuItem?
    weak var cardView: VehicleCardView?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        refreshController.delegate = self
        setupStatusItem()
        refreshController.startUp()
    }

    // MARK: - Status item

    func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.image = makeBatteryIcon(percent: 0)
            button.imagePosition = .imageOnly
            button.title = ""
        }
        NotificationCenter.default.addObserver(self, selector: #selector(rebuildMenu),
                                               name: .vehicleImagesUpdated, object: nil)
        rebuildMenu()
    }

    // MARK: - Menu

    @objc func rebuildMenu() {
        let menu = NSMenu()
        menu.delegate = self

        let client      = PorscheAPIClient.shared
        let selectedVin = UserDefaults.standard.string(forKey: Keys.selectedVin) ?? client.vin ?? ""
        let vehicles    = client.vehicles

        addVehicleCard(to: menu, vehicles: vehicles, selectedVin: selectedVin)
        addRefreshAction(to: menu)
        addVehicleSwitcher(to: menu, vehicles: vehicles, selectedVin: selectedVin)
        addErrorDisplay(to: menu)
        addIntervalPicker(to: menu)
        addSettingsAndQuit(to: menu)

        statusItem?.menu = menu
    }

    private func addVehicleCard(to menu: NSMenu, vehicles: [PCVehicleListItem], selectedVin: String) {
        guard let vehicle = vehicles.first(where: { $0.vin == selectedVin }) ?? vehicles.first else { return }
        let card = VehicleCardView(frame: NSRect(x: 0, y: 0,
                                                 width: VehicleCardView.cardWidth,
                                                 height: VehicleCardView.totalHeight))
        card.configure(vehicle: vehicle, vin: vehicle.vin)
        let cardItem = NSMenuItem()
        cardItem.view = card
        menu.addItem(cardItem)
        cardMenuItem = cardItem
        cardView     = card
    }

    private func addRefreshAction(to menu: NSMenu) {
        menu.addItem(.separator())
        if refreshController.isRefreshing {
            let item = NSMenuItem(title: "Refreshing\u{2026}", action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        } else {
            menu.addItem(NSMenuItem(title: "Refresh Now", action: #selector(refreshNow), keyEquivalent: "r"))
        }
    }

    private func addVehicleSwitcher(to menu: NSMenu, vehicles: [PCVehicleListItem], selectedVin: String) {
        guard vehicles.count > 1 else { return }
        let subMenu = NSMenu(title: "Vehicle")
        for v in vehicles {
            let item = NSMenuItem(title: v.displayName, action: #selector(selectVehicle(_:)), keyEquivalent: "")
            item.representedObject = v.vin
            item.state = (v.vin == selectedVin) ? .on : .off
            item.image = vehicleIcon(for: v.vin)
            subMenu.addItem(item)
        }
        let switchItem = NSMenuItem(title: "Switch Vehicle", action: nil, keyEquivalent: "")
        switchItem.submenu = subMenu
        menu.addItem(switchItem)
    }

    private func addErrorDisplay(to menu: NSMenu) {
        guard !refreshController.lastError.isEmpty else { return }
        menu.addItem(.separator())
        let errItem = NSMenuItem(title: "\u{26A0} \(refreshController.lastError)", action: nil, keyEquivalent: "")
        errItem.isEnabled = false
        menu.addItem(errItem)
    }

    private func addIntervalPicker(to menu: NSMenu) {
        let intervals: [(String, TimeInterval)] = [
            ("1 minute",   60),
            ("2 minutes", 120),
            ("5 minutes", 300),
            ("10 minutes", 600),
            ("15 minutes", 900),
            ("30 minutes", 1800),
        ]
        let intervalMenu = NSMenu(title: "Refresh Interval")
        for (title, seconds) in intervals {
            let item = NSMenuItem(title: title, action: #selector(setRefreshInterval(_:)), keyEquivalent: "")
            item.tag = Int(seconds)
            item.state = (refreshController.refreshInterval == seconds) ? .on : .off
            intervalMenu.addItem(item)
        }
        let intervalItem = NSMenuItem(title: "Refresh Interval", action: nil, keyEquivalent: "")
        intervalItem.submenu = intervalMenu
        menu.addItem(intervalItem)
    }

    private func addSettingsAndQuit(to menu: NSMenu) {
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Set Credentials\u{2026}", action: #selector(showCredentials), keyEquivalent: ","))
        menu.addItem(NSMenuItem(title: "Sign Out", action: #selector(signOut), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit PorscheBar", action: #selector(quitApp), keyEquivalent: "q"))
    }

    // MARK: - Menu Actions

    @objc func refreshNow() { refreshController.authenticateAndRefresh() }
    @objc func showCredentials() { showCredentialsWindow() }

    @objc func selectVehicle(_ sender: NSMenuItem) {
        guard let vin = sender.representedObject as? String else { return }
        refreshController.selectVehicle(vin: vin)
        rebuildMenu()
    }

    @objc func setRefreshInterval(_ sender: NSMenuItem) {
        refreshController.setRefreshInterval(TimeInterval(sender.tag))
        rebuildMenu()
    }

    @objc func signOut() {
        refreshController.signOut()
        statusItem?.button?.image = makeBatteryIcon(percent: 0)
        rebuildMenu()
    }

    @objc func quitApp() { NSApp.terminate(nil) }

    // MARK: - Modal Dialogs

    private func runModal(_ body: @escaping () -> Void) {
        DispatchQueue.main.async {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            body()
            NSApp.setActivationPolicy(.accessory)
        }
    }

    private func appIcon() -> NSImage? {
        NSImage(contentsOfFile: Bundle.main.resourcePath! + "/AppIcon.icns")
    }

    func showCredentialsWindow() {
        guard !isShowingCredentials else { return }
        isShowingCredentials = true

        runModal {
            let (email, password) = self.presentCredentialsDialog()
            self.isShowingCredentials = false
            guard let email, let password else { return }
            self.refreshController.saveCredentials(email: email, password: password)
        }
    }

    private func presentCredentialsDialog() -> (String?, String?) {
        let alert = NSAlert()
        alert.messageText = "Porsche ID Sign In"
        alert.informativeText = "Enter your Porsche ID credentials. They are stored securely in Keychain and protected by Touch ID."
        alert.alertStyle = .informational
        alert.icon = appIcon()

        let emailField = NSTextField(frame: NSRect(x: 0, y: 34, width: 300, height: 24))
        emailField.placeholderString = "Email (Porsche ID)"
        emailField.contentType = .username

        let passwordField = NSSecureTextField(frame: NSRect(x: 0, y: 4, width: 300, height: 24))
        passwordField.placeholderString = "Password"
        passwordField.contentType = .password

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 62))
        container.addSubview(emailField)
        container.addSubview(passwordField)
        alert.accessoryView = container
        alert.addButton(withTitle: "Sign In")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return (nil, nil) }

        let email    = emailField.stringValue.trimmingCharacters(in: .whitespaces)
        let password = passwordField.stringValue
        guard !email.isEmpty, !password.isEmpty else { return (nil, nil) }
        return (email, password)
    }

    func promptForCaptcha(svg: String) async -> String? {
        await withCheckedContinuation { continuation in
            runModal {
                let code = self.presentCaptchaDialog(svg: svg)
                continuation.resume(returning: code)
            }
        }
    }

    private func presentCaptchaDialog(svg: String) -> String? {
        let alert = NSAlert()
        alert.messageText = "Porsche Security Check"
        alert.informativeText = "Enter the characters shown in the image below."
        alert.alertStyle = .informational
        alert.icon = appIcon()

        let imageView = NSImageView(frame: NSRect(x: 0, y: 34, width: 300, height: 60))
        imageView.imageScaling = .scaleProportionallyUpOrDown
        if let img = imageFromDataURI(svg) {
            imageView.image = img
        } else {
            let errorLabel = NSTextField(labelWithString: "Could not load captcha image")
            errorLabel.frame = NSRect(x: 0, y: 34, width: 300, height: 60)
            errorLabel.alignment = .center
            errorLabel.textColor = .secondaryLabelColor
            imageView.addSubview(errorLabel)
        }

        let codeField = NSTextField(frame: NSRect(x: 0, y: 4, width: 300, height: 24))
        codeField.placeholderString = "Enter characters from image"

        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 98))
        container.addSubview(imageView)
        container.addSubview(codeField)
        alert.accessoryView = container
        alert.addButton(withTitle: "Verify")
        alert.addButton(withTitle: "Cancel")

        guard alert.runModal() == .alertFirstButtonReturn else { return nil }
        let code = codeField.stringValue.trimmingCharacters(in: .whitespaces)
        return code.isEmpty ? nil : code
    }
}

// MARK: - RefreshControllerDelegate

extension AppDelegate: RefreshControllerDelegate {
    func refreshControllerDidUpdate(_ controller: RefreshController) {
        rebuildMenu()
    }

    func refreshController(_ controller: RefreshController, didUpdateBattery percent: Int, range: String?) {
        statusItem?.button?.image = makeBatteryIcon(percent: percent, range: range)
    }

    func refreshControllerNeedsCredentials(_ controller: RefreshController) {
        showCredentialsWindow()
    }

    func refreshControllerPromptCaptcha(_ controller: RefreshController, svg: String) async -> String? {
        await promptForCaptcha(svg: svg)
    }
}

// MARK: - NSMenuDelegate (card highlight tracking)

extension AppDelegate: NSMenuDelegate {
    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        cardView?.setHighlighted(item != nil && item === cardMenuItem)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
