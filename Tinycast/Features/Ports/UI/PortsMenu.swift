import AppKit

/// The CPU menu's Listening Ports submenu: one row per port, each with its own actions.
@MainActor
enum PortsMenu {
    static func menuItem(core: AppCore) -> NSMenuItem {
        let ports = ListeningPorts.rows(PortScanner.scan(), home: NSHomeDirectory())
        let submenu = NSMenu()
        if ports.isEmpty {
            let none = NSMenuItem(title: "No Listening Ports", action: nil, keyEquivalent: "")
            none.isEnabled = false
            submenu.addItem(none)
        }
        for port in ports {
            submenu.addItem(row(port, core: core))
        }
        let item = NSMenuItem(title: "Listening Ports", action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    private static func row(_ port: ListeningPort, core: AppCore) -> NSMenuItem {
        let name = ProcessControl.name(of: port.pid)
        let item = NSMenuItem(title: ":\(port.port) \(name)", action: nil, keyEquivalent: "")
        item.attributedTitle = title(port, name: name)
        item.toolTip = port.addresses.joined(separator: ", ")
        let actions = NSMenu()
        if let url = port.url {
            actions.addItem(action("Open in Browser", core: core) { _ in NSWorkspace.shared.open(url) })
            actions.addItem(action("Copy URL", core: core) { _ in
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(url.absoluteString, forType: .string)
            })
        }
        if let directory = port.directory, port.folder != nil {
            actions.addItem(action("Show Folder in Finder", core: core) { _ in
                NSWorkspace.shared.open(URL(fileURLWithPath: directory, isDirectory: true))
            })
        }
        actions.addItem(.separator())
        actions.addItem(stop(port, name: name, force: false, core: core))
        actions.addItem(stop(port, name: name, force: true, core: core))
        item.submenu = actions
        return item
    }

    /// The pid is checked again first, because the menu can stay open while the server exits.
    private static func stop(
        _ port: ListeningPort, name: String, force: Bool, core: AppCore
    ) -> NSMenuItem {
        let item = action(force ? "Force Stop \(name)" : "Stop \(name)", core: core) { core in
            guard PortScanner.holds(port) else {
                core.showMessage("\(name) no longer listens on :\(port.port)", tone: .danger)
                return
            }
            let sent = force ? ProcessControl.forceQuit(port.pid) : ProcessControl.quit(port.pid)
            if !sent { core.showMessage("Could not stop \(name)", tone: .danger) }
        }
        if force {
            item.keyEquivalentModifierMask = .option
            item.isAlternate = true
        }
        return item
    }

    /// The port and name, then the folder in the secondary colour, as ":3000 node  ~/dev/shop".
    private static func title(_ port: ListeningPort, name: String) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let text = NSMutableAttributedString(
            string: ":\(port.port)",
            attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular)])
        text.append(NSAttributedString(string: " \(name)", attributes: [.font: font]))
        if let folder = port.folder {
            text.append(
                NSAttributedString(
                    string: "  \(folder)",
                    attributes: [.font: font, .foregroundColor: NSColor.secondaryLabelColor]))
        }
        return text
    }

    private static func action(
        _ title: String, core: AppCore, run: @escaping @MainActor (AppCore) -> Void
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(MenuAction.run), keyEquivalent: "")
        let target = MenuAction { [unowned core] in run(core) }
        item.target = target
        item.representedObject = target
        return item
    }
}
