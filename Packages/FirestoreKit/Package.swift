// swift-tools-version:6.2
import PackageDescription

// Firebase 13 ships Firestore behind the "Firestore" package trait. Xcode projects can't
// switch traits on in code, so this small package does it and re-exports Firestore.
let package = Package(
    name: "FirestoreKit",
    platforms: [.iOS("26.0")],
    products: [
        .library(name: "FirestoreKit", targets: ["FirestoreKit"]),
    ],
    dependencies: [
        .package(url: "https://github.com/firebase/firebase-ios-sdk.git", from: "13.1.1", traits: ["Firestore"]),
    ],
    targets: [
        .target(
            name: "FirestoreKit",
            dependencies: [.product(name: "FirebaseFirestore", package: "firebase-ios-sdk")]
        ),
    ]
)
