import SwiftUI

@main
struct BlackBoxApp: App {
    @AppStorage("interfaceLanguage") private var language: InterfaceLanguage = .english

    var body: some Scene {
        Window("Black Box", id: "workspace") {
            Workspace(language: $language)
                .frame(minWidth: 920, minHeight: 620)
                .environment(\.locale, language.locale)
        }
        .defaultSize(width: 1120, height: 740)
        .commands {
            SidebarCommands()
            CommandGroup(after: .appSettings) {
                // 即使侧栏已收起或误选了不熟悉的语言，仍能从菜单找到切换入口。
                LanguagePicker(language: $language, title: "Language / 语言 / 語言")
            }
        }
    }
}
