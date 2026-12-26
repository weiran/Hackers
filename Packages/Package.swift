//
//  Package.swift
//  Hackers
//
//  Copyright © 2025 Weiran Zhang. All rights reserved.
//

// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "HackersPackages",
    platforms: [
        .iOS(.v26)
    ],
    products: [
        .library(name: "Domain", targets: ["Domain"]),
        .library(name: "Networking", targets: ["Networking"]),
        .library(name: "Data", targets: ["Data"]),
        .library(name: "Shared", targets: ["Shared"]),
        .library(name: "DesignSystem", targets: ["DesignSystem"]),
        .library(name: "Authentication", targets: ["Authentication"]),
        .library(name: "Comments", targets: ["Comments"]),
        .library(name: "Feed", targets: ["Feed"]),
        .library(name: "Settings", targets: ["Settings"]),
        .library(name: "WhatsNew", targets: ["WhatsNew"])
    ],
    dependencies: [
        .package(url: "https://github.com/scinfu/SwiftSoup.git", from: "2.13.4")
    ],
    targets: [
        .target(
            name: "Domain",
            path: "Domain/Sources/Domain"
        ),
        .testTarget(
            name: "DomainTests",
            dependencies: ["Domain"],
            path: "Domain/Tests/DomainTests"
        ),
        .target(
            name: "Networking",
            path: "Networking/Sources/Networking"
        ),
        .testTarget(
            name: "NetworkingTests",
            dependencies: ["Networking"],
            path: "Networking/Tests/NetworkingTests"
        ),
        .target(
            name: "Data",
            dependencies: ["Domain", "Networking", "SwiftSoup"],
            path: "Data/Sources/Data"
        ),
        .testTarget(
            name: "DataTests",
            dependencies: ["Data"],
            path: "Data/Tests/DataTests"
        ),
        .target(
            name: "Shared",
            dependencies: ["Domain", "Data", "Networking"],
            path: "Shared/Sources/Shared"
        ),
        .testTarget(
            name: "SharedTests",
            dependencies: ["Shared"],
            path: "Shared/Tests/SharedTests"
        ),
        .target(
            name: "DesignSystem",
            dependencies: ["Domain", "Shared"],
            path: "DesignSystem/Sources/DesignSystem"
        ),
        .testTarget(
            name: "DesignSystemTests",
            dependencies: ["DesignSystem"],
            path: "DesignSystem/Tests/DesignSystemTests"
        ),
        .target(
            name: "Authentication",
            dependencies: ["Domain", "Shared", "DesignSystem"],
            path: "Features/Authentication/Sources/Authentication"
        ),
        .testTarget(
            name: "AuthenticationTests",
            dependencies: ["Authentication"],
            path: "Features/Authentication/Tests/AuthenticationTests"
        ),
        .target(
            name: "Comments",
            dependencies: ["Domain", "Shared", "DesignSystem"],
            path: "Features/Comments/Sources/Comments"
        ),
        .testTarget(
            name: "CommentsTests",
            dependencies: ["Comments", "DesignSystem", "Domain", "Shared"],
            path: "Features/Comments/Tests/CommentsTests"
        ),
        .target(
            name: "Feed",
            dependencies: ["Domain", "Shared", "DesignSystem"],
            path: "Features/Feed/Sources/Feed"
        ),
        .testTarget(
            name: "FeedTests",
            dependencies: ["Feed"],
            path: "Features/Feed/Tests/FeedTests"
        ),
        .target(
            name: "Settings",
            dependencies: ["Domain", "Shared", "DesignSystem", "Authentication", "WhatsNew"],
            path: "Features/Settings/Sources/Settings"
        ),
        .testTarget(
            name: "SettingsTests",
            dependencies: ["Settings"],
            path: "Features/Settings/Tests/SettingsTests"
        ),
        .target(
            name: "WhatsNew",
            dependencies: ["Domain", "Shared", "DesignSystem"],
            path: "Features/WhatsNew/Sources/WhatsNew"
        )
    ]
)
