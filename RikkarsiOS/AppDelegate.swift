//
//  AppDelegate.swift
//  RikkarsiOS
//
//  Created by mac on 2026/12/15.
//

import UIKit
import UserNotifications
import IQKeyboardManagerSwift
import IQKeyboardToolbarManager

@main
class AppDelegate: UIResponder, UIApplicationDelegate {



    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        StudioBackup.discardInterruptedTransfers()
        UNUserNotificationCenter.current().delegate = self
        IQKeyboardManager.shared.isEnabled = true
        IQKeyboardManager.shared.keyboardDistance = 12
        IQKeyboardToolbarManager.shared.isEnabled = true
        IQKeyboardToolbarManager.shared.disabledToolbarClasses += [ChatViewController.self, GlobalSearchViewController.self, ModelPicker.self, ImageGenerationViewController.self]
        if !IQKeyboardManager.shared.disabledDistanceHandlingClasses.contains(where: { $0 == ChatViewController.self }) {
            IQKeyboardManager.shared.disabledDistanceHandlingClasses.append(ChatViewController.self)
        }
        IQKeyboardManager.shared.disabledDistanceHandlingClasses.append(ImageGenerationViewController.self)
#if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-testing-chat") {
            try? AppDatabase.shared.resetAndSeedForChatUITest()
            if ProcessInfo.processInfo.arguments.contains("--album-samples") {
                try? seedTestAlbum()
            }
        }
#endif
        return true
    }

#if DEBUG
    private func seedTestAlbum() throws {
        let root = StudioLibrary.sampleRoot
        try? FileManager.default.removeItem(at: root)
        UserDefaults.standard.removeObject(forKey: "images.grouped")
        var album = try StudioLibrary(root: root)
        for (asset, prompt, model) in [
            ("StudioIdea0", "山湖与帆船", "Grok Imagine"),
            ("StudioIdea2", "星夜露营", "GPT Image"),
            ("StudioIdea1", "海边列车", "GPT Image"),
            ("StudioMoon", "山湖与帆船", "Grok Imagine")
        ] {
            if let data = UIImage(named: asset)?.preparingThumbnail(of: CGSize(width: 650, height: 650))?.pngData() {
                _ = try album.add(data, prompt: prompt, model: model)
            }
        }
    }
#endif

    // MARK: UISceneSession Lifecycle

    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession, options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        // Called when a new scene session is being created.
        // Use this method to select a configuration to create the new scene with.
        return UISceneConfiguration(name: "Default Configuration", sessionRole: connectingSceneSession.role)
    }

    func application(_ application: UIApplication, didDiscardSceneSessions sceneSessions: Set<UISceneSession>) {
        // Called when the user discards a scene session.
        // If any sessions were discarded while the application was not running, this will be called shortly after application:didFinishLaunchingWithOptions.
        // Use this method to release any resources that were specific to the discarded scenes, as they will not return.
    }


}

