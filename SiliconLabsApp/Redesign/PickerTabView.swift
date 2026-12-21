//
//  PickerTabView.swift
//  BlueGecko
//
//  Created by Hubert Drogosz on 23/06/2022.
//  Copyright © 2022 SiliconLabs. All rights reserved.
//

import SwiftUI
import Combine
import Introspect

struct PickerTabView: View {
    @State var pickerTagChosen = 0
    @ObservedObject var floatingButtonSetting : FloatingButtonSettings = FloatingButtonSettings()
    @ObservedObject var connectionsVM = SILBrowserConnectionsViewModel.sharedInstance()
    
    let title : String
    let pickableViews : [any PickerTabSubview]
    /// Fired when the segmented control changes tabs (e.g. Reliability → IOP).
    var onPickerChanged: ((Int) -> Void)? = nil
    
    var chosenSubview : any PickerTabSubview {
        pickableViews[pickerTagChosen]
    }
    var chosenView : AnyView {
        AnyView(erasing: chosenSubview)
    }
    
    var body: some View {
        NavBarViewWithButtons(title: title, lineColor: .white, innerView: {
            ViewWithFloatingButton(buttonTitle: floatingButtonSetting.text, buttonPresented: floatingButtonSetting.isPresented, buttonAction:
                                    chosenSubview.floatingButtonAction, buttonColor: floatingButtonSetting.color
            , mainBody: {
                VStack(spacing: 0) {
                    if !floatingButtonSetting.hidesTopPicker {
                        VStack(spacing: 0) {
                            Picker("Picker", selection: $pickerTagChosen) {
                                ForEach(0..<pickableViews.count, id: \.self) { i in
                                    Text(pickableViews[i].title.uppercased()).tag(i)
                                }
                            }
                            .font(.custom("Stolzl-Medium", size: 11))
                            .padding()
                            .pickerStyle(SegmentedPickerStyle())
                            .onReceive(Just(pickerTagChosen)) { x in
                                chosenSubview.setFloatingButton(settings: floatingButtonSetting)
                            }
                            .onChange(of: pickerTagChosen) { newValue in
                                onPickerChanged?(newValue)
                            }

                            if !chosenSubview.hidesPickerDivider {
                                Rectangle()
                                    .fill(Color.appPrimaryBrand)
                                    .frame(height: 1)
                            }
                        }
                        .background(Color.appNavigationPrimary)
                    }

                    chosenView
                        .onAppear {
                            chosenSubview.setFloatingButton(settings: floatingButtonSetting)
                        }
                }
            })
        }, trailingInNavBar: {
            HStack {
                ForEach(chosenSubview.buttons) { button in
                    Button(action: {
                        button.action()
                    }) {
                        button.image.foregroundColor(.white)
                    }
                }
            }
        }).introspectTabBarController { uiTabBarController in
            uiTabBarController.setTabBarVisible(
                visible: !floatingButtonSetting.hidesTabBar,
                animated: true,
                controllerHeight: floatingButtonSetting.controllerHeight
            )
        }
        // Keeping commented code for future referance for tabbar hide.
//        { uiTabBarController in
//            uiTabBarController.setTabBarVisible(visible: floatingButtonSetting.isPresented,
//                                                animated: true,
//                                                controllerHeight: floatingButtonSetting.controllerHeight)
//        }
    }
}

struct PickerTabView_Previews: PreviewProvider {
    static var previews: some View {
        PickerTabView(title: "Configure", pickableViews: [AdvertiserView(), GattConfiguratorView()])
    }
}

protocol PickerTabSubview : View {
    func floatingButtonAction()
    func setFloatingButton(settings: FloatingButtonSettings)
    
    var buttons: [NavBarButton] { get }
    var title : String { get }
    var hidesPickerDivider: Bool { get }
}

extension PickerTabSubview {
    var hidesPickerDivider: Bool { false }
}

@objc public class FloatingButtonSettings : NSObject, ObservableObject {
    var text: String = ""
    var isPresented: Bool = false
    var color : UIColor = .appPrimaryBrand
    /// Hide INTEROPERABILITY / RELIABILITY (or similar) segment under the nav title.
    var hidesTopPicker: Bool = false
    /// Hide the app bottom tab bar (Demo / Test / Scan / …).
    var hidesTabBar: Bool = false
    @IBOutlet weak var controllerHeight: NSLayoutConstraint?
    
    @objc func setButtonText(_ text: String) {
        if text != self.text {
            self.text = text
            self.objectWillChange.send()
        }
    }
    
    @objc func setPresented(_ presented: Bool) {
        if presented != self.isPresented {
            self.isPresented = presented
            self.objectWillChange.send()
        }
    }
    
    @objc func setColor(_ color: UIColor) {
        if color != self.color {
            self.color = color
            self.objectWillChange.send()
        }
    }

    @objc func setHidesTopPicker(_ hides: Bool) {
        if hides != hidesTopPicker {
            hidesTopPicker = hides
            objectWillChange.send()
        }
    }

    @objc func setHidesTabBar(_ hides: Bool) {
        if hides != hidesTabBar {
            hidesTabBar = hides
            objectWillChange.send()
        }
    }
}

public struct NavBarButton : Identifiable {
    public var id : String
    let image : Image
    let action : () -> ()
}
