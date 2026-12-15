import AzooKeyUtils
import KeyboardViews

enum AppLaunchTasks {
    @MainActor
    static func performInitialSetup() {
        SemiStaticStates.shared.setup()
        SharedStore.setInitialAppVersion()
        SharedStore.setLastAppVersion()

        var messageManager = MessageManager()
        messageManager.getMessagesContainerAppShouldMakeWhichDone().forEach {
            messageManager.done($0.id)
        }

        if let initialVersion = SharedStore.initialAppVersion, initialVersion > .azooKey_v2_2_2 {
            KeepDeprecatedShiftKeyBehavior.value = false
        }

        if let initialVersion = SharedStore.initialAppVersion,
           initialVersion >= .azooKey_v3_1,
           UseShiftKey.get() == nil {
            UseShiftKey.value = true
        }

        // koe: 1.1 純正のキーボードに合わせる（一度だけ）。ライブ変換をオフに戻し、入力中の文字を下線付き（純正と同じ）にする。
        // あとで設定の「キーボード」でライブ変換を入れ直した人の選択は、2 回目からは変えない
        let koeNativeInputKey = "koe.nativeInput.v1_1"
        if !SharedStore.userDefaults.bool(forKey: koeNativeInputKey) {
            LiveConversionInputMode.value = false
            MarkedTextSettingKey.value = .enabled
            SharedStore.userDefaults.set(true, forKey: koeNativeInputKey)
        }
    }

    @MainActor
    static func performMaintenance() async {
        do {
            try await HotfixDictionaryV1.updateIfRequired()
        } catch {
            print(error)
        }
        UserDictionaryMigrationRunner.runIfNeeded()
    }
}
