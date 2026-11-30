//
//  KoeStandardFlickKeys.swift
//  KoeStyle: フリック（日本語かな・英字・数字）の左の列を iOS 標準のキーボードと同じにする。
//  上から「→（カーソルを右へ）」「↺（直前の変換を取り消す）」「切り替え（ABC → ☆123 → あいう）」「絵文字」。
//  azooKey の元の並び（☆123 / ABC / あいう / カーソル）は使わない
//

import CustardKit
import Foundation

extension CustardInterfaceCustomKey {
    /// 「→」: カーソルを右へ（長押しで続けて）
    static let koeStandardNext = CustardInterfaceCustomKey(
        design: .init(label: .systemImage("arrow.right"), color: .special),
        press_actions: [.moveCursor(1)],
        longpress_actions: .init(repeat: [.moveCursor(1)]),
        variations: []
    )

    /// 「↺」: 直前の変換を取り消す（取り消せるものが無ければ何もしない）。
    /// Custard に取り消しの操作が無いので、キーボード本体（KeyboardViewController.openApp）が azooKey://koe/undo を受け取って行う
    static let koeStandardUndo = CustardInterfaceCustomKey(
        design: .init(label: .systemImage("arrow.counterclockwise"), color: .special),
        press_actions: [.launchApplication(.init(scheme: .azooKey, target: "koe/undo"))],
        longpress_actions: .none,
        variations: []
    )

    /// 絵文字（Face ID の iPhone では、地球儀は画面の下に iOS が出す）
    static let koeStandardEmoji = CustardInterfaceCustomKey(
        design: .init(label: .systemImage("face.smiling"), color: .special),
        press_actions: [.moveTab(.system(.emoji_tab))],
        longpress_actions: .none,
        variations: []
    )
}

extension Custard {
    /// 左の列を iOS 標準と同じにする
    /// - Parameters:
    ///   - modeKey: 切り替えキー（日本語では ABC、英字では ☆123、数字では あいう）
    ///   - needsGlobe: 地球儀キーが要る端末（ホームボタンのある iPhone）なら、絵文字の代わりに地球儀
    ///   - nextCandidate: 空白を入力中「次候補」にするか（日本語かなは iOS と同じく常に。英字・数字で常にすると単語の間に空白を入れられない）
    func koeStandardFlick(modeKey: CustardInterfaceSystemKey, needsGlobe: Bool, nextCandidate: Bool) -> Custard {
        var custard = self
        var interface = custard.interface
        interface.keys[.gridFit(.init(x: 0, y: 0))] = .custom(.koeStandardNext)
        interface.keys[.gridFit(.init(x: 0, y: 1))] = .custom(.koeStandardUndo)
        interface.keys[.gridFit(.init(x: 0, y: 2))] = .system(modeKey)
        interface.keys[.gridFit(.init(x: 0, y: 3))] = needsGlobe ? .system(.changeKeyboard) : .custom(.koeStandardEmoji)
        if nextCandidate {
            interface.keys[.gridFit(.init(x: 4, y: 1))] = .system(.nextCandidate)
        }
        custard.interface = interface
        return custard
    }
}
