import SwiftUI

enum InterfaceLanguage: String, CaseIterable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"
    case traditionalChinese = "zh-Hant"

    var locale: Locale { Locale(identifier: rawValue) }

    // 部分原生窗口和菜单控件会沿用系统语言，需要显式读取应用所选的本地化资源。
    func string(_ key: String) -> String {
        guard let url = Bundle.main.url(forResource: rawValue, withExtension: "lproj"),
              let bundle = Bundle(url: url) else { return key }
        return bundle.localizedString(forKey: key, value: key, table: nil)
    }

    // 使用各语言的自称，切换后仍能找到熟悉的选项。
    var name: String {
        switch self {
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        case .traditionalChinese: "繁體中文"
        }
    }
}

struct LanguagePicker: View {
    @Binding var language: InterfaceLanguage
    let title: String

    var body: some View {
        Picker(selection: $language) {
            ForEach(InterfaceLanguage.allCases, id: \.self) { option in
                Text(verbatim: option.name).tag(option)
            }
        } label: {
            Label(title, systemImage: "globe")
        }
        .pickerStyle(.menu)
    }
}
