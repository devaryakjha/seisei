// swift-tools-version: 5.9

import PackageDescription

let package = Package(
    name: "seisei_intents_flutter",
    platforms: [
        .iOS("13.0")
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
