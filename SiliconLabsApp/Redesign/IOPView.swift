//
//  IOPView.swift
//  BlueGecko
//
//  Created by Hubert Drogosz on 05/10/2022.
//  Copyright © 2022 SiliconLabs. All rights reserved.
//

import SwiftUI

struct IOPView: UIViewControllerRepresentable, PickerTabSubview {
    /// Shared so SwiftUI re-creates of this struct still talk to the on-screen VC.
    private static let sharedController: SILIOPTestDeviceSelectorController = {
        let storyboard = UIStoryboard(name: "SILIOPTest", bundle: nil)
        return storyboard.instantiateViewController(withIdentifier: "SILIOPTestDeviceSelector") as! SILIOPTestDeviceSelectorController
    }()

    func makeUIViewController(context: Context) -> SILIOPTestDeviceSelectorController {
        Self.sharedController
    }

    func updateUIViewController(_ uiViewController: SILIOPTestDeviceSelectorController, context: Context) {
    }

    func floatingButtonAction() {
    }

    func setFloatingButton(settings: FloatingButtonSettings) {
        settings.setPresented(false)
        settings.setHidesTopPicker(false)
        settings.setHidesTabBar(false)
    }

    var buttons: [NavBarButton] {
        [NavBarButton(id: "Info button", image: Image(systemName: "questionmark.circle"), action: {
            Self.sharedController.presentInfoPopup(animated: true)
        })]
    }

    var title: String = "Interoperability Test"
}

struct IOPView_Previews: PreviewProvider {
    static var previews: some View {
        IOPView()
    }
}
