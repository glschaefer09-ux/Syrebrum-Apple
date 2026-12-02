// swift-tools-version: 5.9

// Swift Playgrounds app manifest for the Syrebrum iPad app.
// Open Syrebrum.swiftpm in Swift Playgrounds on the iPad to build and run.
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "Syrebrum",
    platforms: [
        .iOS("17.0")
    ],
    products: [
        .iOSApplication(
            name: "Syrebrum",
            targets: ["AppModule"],
            bundleIdentifier: "com.chefcoindevelopers.syrebrum",
            displayVersion: "1.0",
            bundleVersion: "1",
            appIcon: .asset("AppIcon"),
            accentColor: .presetColor(.teal),
            supportedDeviceFamilies: [
                .pad,
                .phone
            ],
            supportedInterfaceOrientations: [
                .portrait,
                .landscapeRight,
                .landscapeLeft,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ],
            capabilities: [
                // The paired computer is reached by its LAN address; iPadOS asks
                // the owner once before the app may talk on the local network.
                .localNetwork(purposeString: "Syrebrum talks to your own computer on your Wi-Fi."),
                .outgoingNetworkConnections()
            ],
            // Allows plain http to the computer on the local network (ATS).
            additionalInfoPlistContentFilePath: "Info.plist"
        )
    ],
    targets: [
        .executableTarget(
            name: "AppModule",
            path: ".",
            // AppIcon.xcassets must stay IN the target: the icon named in
            // appIcon: .asset("AppIcon") is looked up in the target's
            // asset catalogs, and excluding it fails the build with
            // "None of the input catalogs contained ... AppIcon".
            exclude: ["Info.plist"],
            resources: [
                .process("AppIcon.xcassets")
            ]
        )
    ]
)
