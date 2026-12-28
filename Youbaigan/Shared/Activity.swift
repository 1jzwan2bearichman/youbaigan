#if os(iOS)
    import ActivityKit
    import Foundation
    struct PayoffAttributes: ActivityAttributes {
        struct ContentState: Codable, Hashable {
            let target: Date
            let label: String
        }
    }
#endif
