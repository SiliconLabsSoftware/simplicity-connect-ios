//
//  SILESLDisplayImagePopupViewModel.swift
//  BlueGecko
//
//  Created by Kamil Czajka on 30.3.2023.
//  Copyright © 2023 SiliconLabs. All rights reserved.
//

import Foundation

class SILESLDisplayImagePopupViewModel {
    let maxImageIndex: UInt
    let imageSlot0: URL?
    let imageSlot1: URL?
    let onCancel: () -> ()
    let onDisplayImage: (UInt, SILESLCommandSchedule) -> ()
    var selectedImageIndex: UInt = 0
    var selectedSchedule: SILESLCommandSchedule = .immediate
    
    init(maxImageIndex: UInt,
         imageSlot0: URL?,
         imageSlot1: URL?,
         selectedImageIndex: UInt = 0,
         onCancel: @escaping () -> (),
         onDisplayImage: @escaping (UInt, SILESLCommandSchedule) -> ()) {
        self.maxImageIndex = maxImageIndex
        self.imageSlot0 = imageSlot0
        self.imageSlot1 = imageSlot1
        self.selectedImageIndex = min(selectedImageIndex, maxImageIndex)
        self.onCancel = onCancel
        self.onDisplayImage = onDisplayImage
    }
}
