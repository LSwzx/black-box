import SwiftUI

@main
struct BlackBoxApp: App {
    @AppStorage("interfaceLanguage") private var language: InterfaceLanguage = .english

    @State private var route = Navigation()

    var body: some Scene {
        Window("Black Box", id: "workspace") {
            Workspace(language: $language, route: route)
                .frame(minWidth: 920, minHeight: 620)
                .environment(\.locale, language.locale)
        }
        .defaultSize(width: 1240, height: 780)
        .commands {
            SidebarCommands()
            CommandGroup(replacing: .newItem) {
                Button(language.string("Create Experiment")) { route.show(.builder) }
                    .keyboardShortcut("n")
            }
            CommandGroup(after: .appSettings) {
                // 即使侧栏已收起或误选了不熟悉的语言，仍能从菜单找到切换入口。
                LanguagePicker(language: $language, title: "Language / 语言 / 語言")
            }
        }
    }
}
