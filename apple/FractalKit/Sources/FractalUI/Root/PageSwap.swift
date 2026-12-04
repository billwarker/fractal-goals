import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Changes the navigation stack the way the web's router changes pages: the new page is simply there, with no
/// sideways push (the grid and header stay put). The stack's push is UIKit's, so its animation is switched off
/// for this one change too, and back on once it's done (UI tests keep them off throughout).
@MainActor
func swapPage(_ change: () -> Void) {
    #if canImport(UIKit)
    UIView.setAnimationsEnabled(false)
    #endif
    var transaction = Transaction()
    transaction.disablesAnimations = true
    withTransaction(transaction, change)
    #if canImport(UIKit)
    DispatchQueue.main.async { if !UITestControl.enabled { UIView.setAnimationsEnabled(true) } }
    #endif
}
