//
//  AzooKeySpecificTheme.swift
//  azooKey
//
//  Created by β α on 2023/07/20.
//  Copyright © 2023 DevEn3. All rights reserved.
//

import Foundation
import KeyboardThemes
import KeyboardViews
import SwiftUI

public enum AzooKeySpecificTheme: ApplicationSpecificTheme {
    public enum ApplicationColor: ApplicationSpecificColor {
        case normalKeyColor
        case highlightedKeyColor
        case specialKeyColor
        case backgroundColor
        case nativeSpecialKeyColor
        case koeNativeKeyColor        // koe: iOS 26 の純正キーボードのキー（文字キーも特殊キーも同じ色）
        case koeNativePushedKeyColor  // koe: 同じく押したとき

        public var color: Color {
            switch self {
            case .backgroundColor:
                Design.colors.backGroundColor
            case .normalKeyColor:
                Design.colors.normalKeyColor
            case .specialKeyColor:
                Design.colors.specialKeyColor
            case .highlightedKeyColor:
                Design.colors.highlightedKeyColor
            case .nativeSpecialKeyColor:
                Design.colors.nativeSpecialKeyColor
            case .koeNativeKeyColor:
                Color("KoeNativeKeyColor")
            case .koeNativePushedKeyColor:
                Color("KoeNativePushedKeyColor")
            }
        }
    }

}

public typealias AzooKeyTheme = ThemeData<AzooKeySpecificTheme>

public extension AzooKeyTheme {
    static let base: Self = Self(
        backgroundColor: .color(Color(.displayP3, red: 0.839, green: 0.843, blue: 0.862)),
        picture: .none,
        textColor: .color(Color(.displayP3, white: 0, opacity: 1)),
        textFont: .regular,
        resultTextColor: .color(Color(.displayP3, white: 0, opacity: 1)),
        resultBackgroundColor: .color(Color(.displayP3, red: 0.839, green: 0.843, blue: 0.862)),
        borderColor: .color(Color(white: 0, opacity: 1)),
        borderWidth: 0,
        normalKeyFillColor: .color(Color(.displayP3, white: 1, opacity: 1)),
        specialKeyFillColor: .color(Color(.displayP3, red: 0.804, green: 0.808, blue: 0.835)),
        pushedKeyFillColor: .color(Color(.displayP3, red: 0.929, green: 0.929, blue: 0.945)),
        suggestKeyFillColor: nil,
        suggestLabelTextColor: .color(Color(.displayP3, white: 0, opacity: 1)),
        keyShadow: nil
    )
}

extension AzooKeySpecificTheme: ApplicationSpecificKeyboardViewExtensionLayoutDependentDefaultThemeProvidable {
    public static let native = AzooKeyTheme(
        backgroundColor: .dynamic(.clear),
        picture: .none,
        textColor: .dynamic(.primary),
        textFont: .regular,
        resultTextColor: .dynamic(.primary),
        resultBackgroundColor: .dynamic(.clear),
        borderColor: .dynamic(.clear),
        borderWidth: 1,
        // koe: iOS 26 の純正に合わせる（文字キーと特殊キーを同じ色に・影なし）。元は白の softLight と特殊キーの別色・影
        normalKeyFillColor: .system(.koeNativeKeyColor),
        specialKeyFillColor: .system(.koeNativeKeyColor),
        pushedKeyFillColor: .system(.koeNativePushedKeyColor),
        suggestKeyFillColor: nil,
        suggestLabelTextColor: nil,
        keyShadow: nil
    )

    public static let `default` = AzooKeyTheme(
        backgroundColor: .system(.backgroundColor),
        picture: .none,
        textColor: .dynamic(.primary),
        textFont: .regular,
        resultTextColor: .dynamic(.primary),
        resultBackgroundColor: .system(.backgroundColor),
        borderColor: .color(.init(white: 0, opacity: 0)),
        borderWidth: 1,
        normalKeyFillColor: .system(.normalKeyColor),
        specialKeyFillColor: .system(.specialKeyColor),
        pushedKeyFillColor: .system(.highlightedKeyColor),
        suggestKeyFillColor: nil,
        suggestLabelTextColor: nil,
        keyShadow: nil
    )
}
