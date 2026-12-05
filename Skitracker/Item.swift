//
//  Item.swift
//  Skitracker
//
//  Created by Raphael Winderl on 05.12.26.
//

import Foundation
import SwiftData

@Model
final class Item {
    var timestamp: Date
    
    init(timestamp: Date) {
        self.timestamp = timestamp
    }
}
