import XCTest
@testable import SyrebrumKit

final class PairingTests: XCTestCase {
    func testParsesPhoneLink() {
        let p = Pairing.parse(link: " http://192.168.1.5:5580/phone/index.html#code=ABC123 \n")
        XCTAssertEqual(p?.host, "192.168.1.5")
        XCTAssertEqual(p?.port, 5580)
        XCTAssertEqual(p?.code, "ABC123")
        XCTAssertEqual(p?.base, "http://192.168.1.5:5580")
    }

    func testDefaultPortAndShortPaths() {
        XCTAssertEqual(Pairing.parse(link: "http://10.0.0.2/phone/#code=x")?.port, 5580)
        XCTAssertNotNil(Pairing.parse(link: "http://10.0.0.2:5580/phone#code=x"))
    }

    func testParsesDeepLink() {
        let inner = "http%3A%2F%2F100.64.0.5%3A5580%2Fphone%2Findex.html%23code%3DXYZ"
        let p = Pairing.parse(link: "syrebrum://pair?url=\(inner)")
        XCTAssertEqual(p?.host, "100.64.0.5")
        XCTAssertEqual(p?.code, "XYZ")
    }

    func testRejectsLinksThatAreNotPhoneLinks() {
        XCTAssertNil(Pairing.parse(link: ""))
        XCTAssertNil(Pairing.parse(link: "http://192.168.1.5:5580/phone/index.html"))          // no code
        XCTAssertNil(Pairing.parse(link: "http://192.168.1.5:5580/phone/index.html#code="))    // empty code
        XCTAssertNil(Pairing.parse(link: "http://192.168.1.5:5580/admin#code=x"))              // wrong page
        XCTAssertNil(Pairing.parse(link: "ftp://192.168.1.5/phone/index.html#code=x"))
        XCTAssertNil(Pairing.parse(link: "syrebrum://other?url=http://10.0.0.1/phone/#code=x"))
        XCTAssertNil(Pairing.parse(link: "http://8.8.8.8:5580/phone/index.html#code=x"))       // public IP
    }

    func testPrivateAddressesAreAccepted() {
        for host in ["localhost", "app.localhost", "127.0.0.1", "10.1.2.3", "172.16.0.1",
                     "172.31.255.255", "192.168.0.20", "100.64.0.1", "100.127.255.255",
                     "::1", "fd7a:115c:a1e0::1", "fe80::1", "[fd00::1]"] {
            XCTAssertTrue(Pairing.isLoopbackOrPrivateIP(host), host)
        }
    }

    /// Public hosts that merely look like private addresses must be refused.
    func testLookalikeAndPublicHostsAreRefused() {
        for host in ["10.0.0.1.example.com", "127.example.com", "127.0.0.1.example.com",
                     "192.168.1.1.example.com", "fdexample.com", "fcbarcelona.com",
                     "feed.example.com", "example.com", "172.32.0.1", "172.15.0.1",
                     "100.63.0.1", "100.128.0.1", "192.169.0.1", "11.0.0.1",
                     "10.0.0", "10.0.0.1.2", "10.0.0.256", "10..0.1", "1e1.0.0.1",
                     "2001:db8::1", "fd00::zz", ""] {
            XCTAssertFalse(Pairing.isLoopbackOrPrivateIP(host), host)
        }
        XCTAssertNil(Pairing.parse(link: "http://10.0.0.1.example.com/phone/index.html#code=x"))
        XCTAssertNil(Pairing.parse(link: "http://fdexample.com/phone/index.html#code=x"))
    }
}

final class HubConfigurationTests: XCTestCase {
    func testUnconfigured() {
        let c = HubConfiguration()
        XCTAssertFalse(c.isConfigured)
        XCTAssertNil(c.baseURL)
        XCTAssertNil(c.phonePageURL(pairingCode: "x"))
    }

    func testURLs() {
        let c = HubConfiguration(host: "192.168.0.20")
        XCTAssertEqual(c.baseURL?.absoluteString, "http://192.168.0.20:5580")
        XCTAssertEqual(c.phonePageURL?.absoluteString, "http://192.168.0.20:5580/phone/index.html")
        XCTAssertEqual(c.mobileAPIBaseURL?.absoluteString, "http://192.168.0.20:5580/api/mobile")
        XCTAssertEqual(c.phonePageURL(pairingCode: "ABC")?.absoluteString,
                       "http://192.168.0.20:5580/phone/index.html#code=ABC")
        XCTAssertEqual(c.phonePageURL(pairingCode: nil)?.absoluteString,
                       "http://192.168.0.20:5580/phone/index.html")
    }

    func testIPv6HostGetsBrackets() {
        let c = HubConfiguration(host: "fd00::1", port: 5580)
        XCTAssertEqual(c.baseURL?.absoluteString, "http://[fd00::1]:5580")
    }
}

final class LinkPolicyTests: XCTestCase {
    private func decide(_ s: String, hub: String? = "192.168.0.20") -> LinkPolicy.Decision {
        LinkPolicy.decision(for: URL(string: s)!, hubHost: hub)
    }

    func testHubPagesStayInside() {
        XCTAssertEqual(decide("http://192.168.0.20:5580/phone/index.html"), .allow)
    }

    func testWebMailAndPhoneOpenOutside() {
        XCTAssertEqual(decide("https://muse.ai"), .openExternally)
        XCTAssertEqual(decide("http://192.168.0.99/"), .openExternally)
        XCTAssertEqual(decide("mailto:a@example.com"), .openExternally)
        XCTAssertEqual(decide("tel:5551234"), .openExternally)
    }

    func testEverythingElseIsBlocked() {
        XCTAssertEqual(decide("file:///etc/passwd"), .cancel)
        XCTAssertEqual(decide("javascript:alert(1)"), .cancel)
        XCTAssertEqual(decide("intent://x"), .cancel)
        XCTAssertEqual(decide("syrebrum://pair"), .cancel)
    }
}

final class HeartbeatDecodingTests: XCTestCase {
    private func decode(_ json: String) throws -> HubClient.HeartbeatResponse {
        try JSONDecoder().decode(HubClient.HeartbeatResponse.self, from: Data(json.utf8))
    }

    func testFullAnswer() throws {
        let r = try decode(#"{"reregister":true,"revoked":false,"commands":[{"id":"7","action":"ping"}]}"#)
        XCTAssertTrue(r.reregister)
        XCTAssertFalse(r.revoked)
        XCTAssertEqual(r.commands.first?.knownCommand, .ping)
    }

    /// The hub may leave fields out; commands that did arrive must survive.
    func testMissingFieldsDoNotDropCommands() throws {
        let r = try decode(#"{"ok":true,"commands":[{"id":"1","action":"refresh"},{"id":"2","action":"sign_out"}]}"#)
        XCTAssertFalse(r.reregister)
        XCTAssertFalse(r.revoked)
        XCTAssertEqual(r.commands.map(\.action), ["refresh", "sign_out"])
        XCTAssertEqual(r.commands.last?.knownCommand, .signOut)
    }

    func testEmptyObjectAndRevokedOnly() throws {
        XCTAssertTrue(try decode("{}").commands.isEmpty)
        XCTAssertTrue(try decode(#"{"revoked":true}"#).revoked)
    }

    func testNumericCommandIdAndUnknownAction() throws {
        let r = try decode(#"{"commands":[{"id":42,"action":"reboot"}]}"#)
        XCTAssertEqual(r.commands.first?.id, "42")
        XCTAssertNil(r.commands.first?.knownCommand)
        XCTAssertEqual(DeviceCommand.unsupportedResult(action: "reboot"),
                       "not supported in this app version: reboot")
    }
}

/// The devices API contract, as the Android app and the hub have it.
final class DevicesAPITests: XCTestCase {
    func testHeartbeatAddressCarriesTheDeviceID() {
        let c = HubConfiguration(host: "192.168.0.20", port: 6580)
        XCTAssertEqual(HubClient.heartbeatURL(configuration: c, deviceID: "abc123def456")?.absoluteString,
                       "http://192.168.0.20:6580/api/mobile/abc123def456/heartbeat")
        XCTAssertNil(HubClient.heartbeatURL(configuration: c, deviceID: ""))
        XCTAssertNil(HubClient.heartbeatURL(configuration: HubConfiguration(), deviceID: "abc"))
    }

    func testRegisterAnswer() {
        func id(_ json: String) -> String? {
            HubClient.acceptedDeviceID(from: Data(json.utf8), proposed: "proposed0001")
        }
        XCTAssertEqual(id(#"{"ok":true,"device_id":"hubchosen001"}"#), "hubchosen001")
        XCTAssertEqual(id(#"{"ok":true}"#), "proposed0001")
        XCTAssertNil(id(#"{"ok":false,"error":"bad code"}"#))
        XCTAssertNil(id("not json"))
        XCTAssertNil(HubClient.acceptedDeviceID(from: nil, proposed: "x"))
    }
}
