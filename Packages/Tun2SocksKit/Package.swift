// swift-tools-version: 5.7
import PackageDescription

let package = Package(
  name: "Tun2SocksKit",
  products: [
    .library(name: "Tun2SocksKit", targets: ["Tun2SocksKit"])
  ],
  targets: [
    .target(name: "Tun2SocksKit", dependencies: ["HevSocks5Tunnel", "Tun2SocksKitC"]),
    .target(name: "Tun2SocksKitC", publicHeadersPath: "."),
    .binaryTarget(name: "HevSocks5Tunnel", path: "HevSocks5Tunnel.xcframework")
  ]
)
