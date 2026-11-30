//
//  Compatibility.swift
//  PCMxMaxGod
//
//  iOS 15 → 27 in one binary.
//
//  The deployment target is 15.0, so everything newer than that has to be
//  guarded at runtime. There are only a few places where the API moved, and
//  they are collected here rather than scattered through the views — a
//  compatibility shim is much easier to audit when it is one file.
//
//  What actually differs across 15…27 for this app:
//
//    UIScreen.main                      deprecated in 16, still works
//    RPSystemBroadcastPickerView        iOS 12+, unchanged
//    RPBroadcastSampleHandler           iOS 12+, unchanged
//    VTCompressionSession               iOS 8+, unchanged
//    NWConnection (Network.framework)   iOS 12+, unchanged
//    UIApplication.connectedScenes      iOS 13+, unchanged
//
//  So the video path is version-independent. The differences that matter are
//  cosmetic (screen bounds accessor) and permission-related (local network
//  prompt arrives in 14, so all supported versions have it).
//

import SwiftUI
import UIKit

enum Compat {

    // ---------------------------------------------------------------- screen

    /// Pixel size of the main screen, without touching the deprecated
    /// `UIScreen.main` on versions where a scene-based accessor exists.
    static func screenPixelSize() -> CGSize {
        let bounds = screenBounds()
        let scale = screenScale()
        return CGSize(width: bounds.width * scale, height: bounds.height * scale)
    }

    static func screenBounds() -> CGRect {
        if #available(iOS 16.0, *) {
            // The scene's screen is the correct one on iPad with external
            // displays; UIScreen.main would return the wrong one.
            if let screen = activeWindowScene()?.screen {
                return screen.bounds
            }
            return UIScreen.main.bounds
        }
        return UIScreen.main.bounds
    }

    static func screenScale() -> CGFloat {
        if #available(iOS 16.0, *) {
            if let screen = activeWindowScene()?.screen {
                return screen.scale
            }
        }
        return UIScreen.main.scale
    }

    static func activeWindowScene() -> UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes
        for scene in scenes {
            if let windowScene = scene as? UIWindowScene,
               windowScene.activationState == .foregroundActive {
                return windowScene
            }
        }
        for scene in scenes {
            if let windowScene = scene as? UIWindowScene {
                return windowScene
            }
        }
        return nil
    }

    static func rootViewController() -> UIViewController? {
        guard let scene = activeWindowScene() else { return nil }
        for window in scene.windows where window.isKeyWindow {
            return window.rootViewController
        }
        return scene.windows.first?.rootViewController
    }

    // ------------------------------------------------------------- appearance

    /// Dark mode. `preferredColorScheme` covers 15+, but the window itself
    /// needs the style set for the launch screen and the picker sheet.
    static func applyDarkAppearance() {
        if #available(iOS 15.0, *) {
            for scene in UIApplication.shared.connectedScenes {
                guard let windowScene = scene as? UIWindowScene else { continue }
                for window in windowScene.windows {
                    window.overrideUserInterfaceStyle = .dark
                }
            }
        }
    }

    // ---------------------------------------------------------------- device

    static func machineIdentifier() -> String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { raw -> String in
            let bytes = raw.prefix(while: { $0 != 0 })
            return String(decoding: bytes, as: UTF8.self)
        }
    }

    static func systemVersion() -> String {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        return "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
    }

    /// Human-readable summary used in the status line and the HELLO message.
    static func summary() -> String {
        "\(UIDevice.current.name) · iOS \(systemVersion()) · \(machineIdentifier())"
    }

    // ------------------------------------------------------------------ misc

    /// Whether this build can drive the device from the PC side.
    ///
    /// It cannot, on any version: the app can only push video out. Control
    /// is the PC's job, via WDA (iOS 15–16) or CoreDevice HID (17+). This
    /// property exists so the UI can tell the user the truth instead of
    /// showing a dead button.
    static var controlNeedsPcSide: Bool { true }

    static func controlHint() -> String {
        let major = ProcessInfo.processInfo.operatingSystemVersion.majorVersion
        if major >= 17 {
            return "iOS \(major): PC dùng CoreDevice HID để điều khiển"
        }
        return "iOS \(major): PC dùng WDA để điều khiển"
    }
}
