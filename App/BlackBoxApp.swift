import SwiftUI

@main
struct BlackBoxApp: App {
    var body: some Scene {
        Window("Black Box", id: "workspace") {
            Workspace()
                .frame(minWidth: 920, minHeight: 620)
                .environment(\.locale, Locale(identifier: "en_US"))
        }
        .defaultSize(width: 1120, height: 740)
        .commands { SidebarCommands() }
    }
}
