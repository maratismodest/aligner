//
//  AlignerWidgetBundle.swift
//  AlignerWidget
//
//  Created by marat on 22.11.26.
//

import WidgetKit
import SwiftUI

@main
struct AlignerWidgetBundle: WidgetBundle {
    var body: some Widget {
        AlignerStatusWidget()
        // Live Activities and controls exist only on iPhone and iPad.
        #if os(iOS)
        AlignerLiveActivity()
        AlignerControl()
        #endif
    }
}
