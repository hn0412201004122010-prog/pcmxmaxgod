//
//  BroadcastControl.swift
//  PCMxMaxGod
//
//  Starting a ReplayKit broadcast.
//
//  There is no public API to begin a broadcast programmatically — Apple only
//  lets the user confirm through RPSystemBroadcastPickerView. So the flow is:
//
//    1. put the picker in the view tree
//    2. find its button and send a touch event (this is what every mirroring
//       app does; the alternative is asking the user to open Control Center)
//    3. the sheet appears, the user taps "Start Broadcast"
//    4. the extension takes over and streams
//
//  Step 2 is the fragile one: it reaches into the picker's subviews. It is
//  wrapped here so the fragility lives in one place and the fallback (open
//  Control Center yourself) is one line away.
//

import SwiftUI
import ReplayKit
import UIKit

enum BroadcastControl {

    /// Open the system broadcast sheet.
    ///
    /// Returns false when the picker has no button to tap, which means the
    /// caller should tell the user to start the broadcast from Control Center.
    @discardableResult
    static func openSheet(preferredExtension: String,
                          showsMicrophone: Bool) -> Bool {
        guard let host = topViewController() else { return false }

        // The picker has to be in a window before its button exists, so it is
        // added off-screen, tapped, and removed on the next runloop pass.
        let size = CGSize(width: 44, height: 44)
        let picker = RPSystemBroadcastPickerView(frame: CGRect(origin: .zero, size: size))
        picker.preferredExtension = preferredExtension
        picker.showsMicrophoneButton = showsMicrophone
        picker.backgroundColor = .clear
        picker.alpha = 0.02

        host.view.addSubview(picker)
        picker.center = CGPoint(x: host.view.bounds.midX,
                                y: host.view.bounds.maxY + 200)

        // The picker builds its button lazily; one layout pass is enough.
        picker.setNeedsLayout()
        picker.layoutIfNeeded()

        guard let button = findButton(in: picker) else {
            picker.removeFromSuperview()
            return false
        }

        button.sendActions(for: .touchUpInside)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            picker.removeFromSuperview()
        }
        return true
    }

    private static func findButton(in view: UIView) -> UIButton? {
        for subview in view.subviews {
            if let button = subview as? UIButton { return button }
            if let nested = findButton(in: subview) { return nested }
        }
        return nil
    }

    private static func topViewController() -> UIViewController? {
        guard let scene = Compat.activeWindowScene() else { return nil }
        var controller = scene.windows.first(where: { $0.isKeyWindow })?.rootViewController
            ?? scene.windows.first?.rootViewController
        while let presented = controller?.presentedViewController {
            controller = presented
        }
        return controller
    }
}

/// The dark disc from the FluxOS screen, with the picker laid over it.
struct BroadcastDiscButton: View {
    var preferredExtension: String
    var showsMicrophone: Bool
    var isActive: Bool
    var onTapped: (Bool) -> Void          // true when the sheet opened

    var body: some View {
        ZStack {
            Circle()
                .fill(Color(red: 0.10, green: 0.12, blue: 0.22))
                .frame(width: 118, height: 118)

            Circle()
                .strokeBorder(
                    isActive
                        ? Color(red: 0.97, green: 0.44, blue: 0.44).opacity(0.9)
                        : Color(red: 0.20, green: 0.30, blue: 0.55).opacity(0.8),
                    lineWidth: 2
                )
                .frame(width: 118, height: 118)

            Circle()
                .fill(isActive
                      ? Color(red: 0.97, green: 0.44, blue: 0.44)
                      : Color.white)
                .frame(width: 44, height: 44)
        }
        .contentShape(Circle())
        .onTapGesture {
            let opened = BroadcastControl.openSheet(
                preferredExtension: preferredExtension,
                showsMicrophone: showsMicrophone
            )
            onTapped(opened)
        }
    }
}
