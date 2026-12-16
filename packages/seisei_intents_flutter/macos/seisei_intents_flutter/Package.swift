// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "seisei_intents_flutter",
    platforms: [
        .macOS("10.15")
    ],
    products: [
        .library(name: "seisei-intents-flutter", targets: ["seisei_intents_flutter"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "seisei_intents_flutter",
            dependencies: []
        )
    ]
)
