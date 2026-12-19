import CryptoKit
import Foundation
import Matter
import Network
import Testing

@testable import LumenKit

extension P256Keypair {
    /// Returns a new software key that exists only in memory.
    static func ephemeral() -> P256Keypair {
        P256Keypair(.software(P256.Signing.PrivateKey()))
    }
}

@Suite("Light math")
struct LightMathTests {
    @Test(arguments: [(2700.0, UInt16(370)), (6500.0, UInt16(154)), (4000.0, UInt16(250))])
    func kelvinToMireds(kelvin: Double, mireds: UInt16) {
        #expect(LightMath.mireds(fromKelvin: kelvin, clampedTo: 100...500) == mireds)
    }

    @Test func miredsAreClampedToDeviceRange() {
        #expect(LightMath.mireds(fromKelvin: 10_000, clampedTo: 153...370) == 153)
        #expect(LightMath.mireds(fromKelvin: 1_000, clampedTo: 153...370) == 370)
    }

    @Test func levelRangeDefaultsFollowTheLightingFeature() {
        #expect(LightMath.defaultLevelRange(lighting: true) == 1...254)
        #expect(LightMath.defaultLevelRange(lighting: false) == 0...254)
    }

    @Test func levelStaysAboveTheMinimumSoTheLightStaysOn() {
        let range: ClosedRange<UInt8> = 1...254
        #expect(LightMath.level(fromFraction: 0, in: range) == 2)
        #expect(LightMath.level(fromFraction: 1, in: range) == 254)
        #expect(LightMath.level(fromFraction: 2, in: range) == 254)
        #expect(abs(LightMath.fraction(fromLevel: 127, in: range) - 0.5) < 0.01)
    }

    @Test func levelFollowsTheDeviceRange() {
        let range: ClosedRange<UInt8> = 20...200
        #expect(LightMath.level(fromFraction: 0, in: range) == 21)
        #expect(LightMath.level(fromFraction: 0.5, in: range) == 100)
        #expect(LightMath.level(fromFraction: 1, in: range) == 200)
        #expect(LightMath.fraction(fromLevel: 200, in: range) == 1)
        #expect(LightMath.brightnessRange(for: range) == 21.0 / 200...1)
        #expect(LightMath.onLevels(in: 5...5) == 5...5)
    }

    @Test func coolnessSpansZeroToOne() {
        #expect(LightMath.coolness(mireds: 370, in: 153...370) == 0)
        #expect(LightMath.coolness(mireds: 153, in: 153...370) == 1)
    }

    @Test func transitionTimeIsInTenthsOfSecond() {
        #expect(LightMath.transitionTime(seconds: 0.4) == 4)
        #expect(LightMath.transitionTime(seconds: -1) == 0)
    }

    @Test func startUpBehaviorRoundTrips() {
        for behavior in StartUpBehavior.allCases {
            #expect(StartUpBehavior(matterValue: behavior.matterValue?.rawValue) == behavior)
        }
    }

    @Test func startUpBehaviorReadsEverySpecValue() {
        #expect(StartUpBehavior(matterValue: MTROnOffStartUpOnOff.off.rawValue) == .off)
        #expect(StartUpBehavior(matterValue: MTROnOffStartUpOnOff.on.rawValue) == .on)
        #expect(StartUpBehavior(matterValue: MTROnOffStartUpOnOff.toggle.rawValue) == .toggle)
        #expect(StartUpBehavior(matterValue: nil) == .previous)
    }
}

@Suite("Setup codes")
struct SetupCodeTests {
    // Matter SDK test vectors: passcode 20202021, discriminator 3840.
    @Test func normalizesManualCodeWithSeparators() throws {
        let code = try #require(SetupCode(" 3497-011-2332 "))
        #expect(code.payload == "34970112332")
        #expect(MTRSetupPayload(payload: code.payload)?.setupPasscode == 20_202_021)
    }

    @Test func acceptsQRPayload() throws {
        let code = try #require(SetupCode("MT:-24J0AFN00KA0648G00"))
        let payload = try #require(MTRSetupPayload(payload: code.payload))
        #expect(payload.setupPasscode == 20_202_021)
        #expect(payload.discriminator == 3840)
    }

    @Test(arguments: ["", "123", "hello world", "1234567890", "MT:garbage"])
    func rejectsGarbage(code: String) {
        #expect(SetupCode(code) == nil)
    }

    @Test(arguments: [
        ("ZNLDP13LM/SN0123456789", SetupCode.Problem.notMatterCode),
        ("hello world", .notMatterCode),
        ("123", .wrongDigitCount(3)),
        ("1234-567-890", .wrongDigitCount(10)),
        ("3497-011-2333", .invalid),
        ("MT:garbage", .invalid),
    ])
    func explainsWhyInputIsNotACode(input: String, problem: SetupCode.Problem) {
        #expect(SetupCode.problem(with: input) == problem)
    }

    @Test(arguments: ["", "  ", "3497-011-2332", "MT:-24J0AFN00KA0648G00"])
    func reportsNoProblemForCodesAndEmptyInput(input: String) {
        #expect(SetupCode.problem(with: input) == nil)
    }

    @Test func manualCodeMatchesAdvertisedDiscriminatorByHighBits() throws {
        let code = try #require(SetupCode("3497-011-2332"))
        #expect(code.hasShortDiscriminator)
        #expect(code.matches(discriminator: 3840))
        #expect(code.matches(discriminator: 0xF01))
        #expect(!code.matches(discriminator: 0x100))
    }

    @Test func qrCodeMatchesOnlyItsFullDiscriminator() throws {
        let code = try #require(SetupCode("MT:-24J0AFN00KA0648G00"))
        #expect(!code.hasShortDiscriminator)
        #expect(code.matches(discriminator: 3840))
        #expect(!code.matches(discriminator: 3841))
    }
}

@Suite("Scenes")
struct SceneTests {
    @Test func everyPresetHasOneScene() {
        #expect(LightScene.all.map(\.preset) == LightScene.Preset.allCases)
        #expect(LightScene.all.allSatisfy { (0...1).contains($0.brightness) && $0.kelvin >= 2000 })
    }

    @Test func offersColorScenesOnlyToColorLights() {
        #expect(LightScene.all(for: [.brightness, .colorTemperature]).allSatisfy { $0.color == nil })
        #expect(LightScene.all(for: [.xy]).contains { $0.color != nil })
        #expect(LightScene.all(for: [.hueSaturation]) == LightScene.all)
    }
}

@Suite("Color")
struct ColorTests {
    @Test func hueSaturationValuesRoundTrip() {
        #expect(LightMath.hueSaturationValue(1) == 254)
        #expect(LightMath.hueSaturationValue(-1) == 0)
        #expect(LightMath.fraction(fromHueSaturationValue: 254) == 1)
        #expect(LightMath.fraction(fromHueSaturationValue: 255) == 1)
    }

    @Test func chromaticityValuesStayInRange() {
        #expect(LightMath.chromaticityValue(1) == 0xFEFF)
        #expect(LightMath.chromaticityValue(0.5) == 32_768)
        #expect(abs(LightMath.coordinate(fromChromaticityValue: 32_768) - 0.5) < 1e-9)
    }

    @Test func whiteIsTheSRGBWhitePoint() {
        let white = LightMath.chromaticity(of: LightColor(hue: 0, saturation: 0))
        #expect(abs(white.x - 0.3127) < 0.001)
        #expect(abs(white.y - 0.3290) < 0.001)
    }

    @Test(arguments: [(0.0, 0.64, 0.33), (1.0 / 3, 0.30, 0.60), (2.0 / 3, 0.15, 0.06)])
    func primariesMatchSRGB(hue: Double, x: Double, y: Double) {
        let point = LightMath.chromaticity(of: LightColor(hue: hue, saturation: 1))
        #expect(abs(point.x - x) < 0.001)
        #expect(abs(point.y - y) < 0.001)
    }

    @Test(arguments: [0.07, 0.33, 0.56, 0.83])
    func colorsSurviveTheRoundTripThroughChromaticity(hue: Double) {
        let color = LightColor(hue: hue, saturation: 0.8)
        let point = LightMath.chromaticity(of: color)
        let back = LightMath.color(fromChromaticity: point.x, point.y)
        #expect(abs(back.hue - color.hue) < 0.005)
        #expect(abs(back.saturation - color.saturation) < 0.005)
    }

    @Test func hueWrapsAndSaturationClamps() {
        let color = LightColor(hue: 1.25, saturation: 2)
        #expect(color.hue == 0.25)
        #expect(color.saturation == 1)
    }
}

@Suite("Endpoints")
struct EndpointTests {
    private let onOff = MTRClusterIDType.onOffID.rawValue
    private let level = MTRClusterIDType.levelControlID.rawValue
    private let color = MTRClusterIDType.colorControlID.rawValue

    @Test func lightIDRoundTripsThroughItsStringForm() {
        let id = LightID(nodeID: 0x1873_D345_59A2_B03D, endpoint: 3)
        #expect(LightID(id.description) == id)
        #expect(LightID("12") == nil)
        #expect(LightID("a/1") == nil)
    }

    @Test func findsEveryLightOnABridge() {
        let endpoints = [
            EndpointDescription(endpoint: 0, deviceTypes: [0x0016], serverClusters: [0x001D, 0x0028]),
            EndpointDescription(endpoint: 1, deviceTypes: [MatterDeviceType.aggregator], serverClusters: [0x001D]),
            EndpointDescription(
                endpoint: 4, deviceTypes: [MatterDeviceType.dimmableLight, MatterDeviceType.bridgedNode],
                serverClusters: [onOff, level]),
            EndpointDescription(
                endpoint: 3, deviceTypes: [MatterDeviceType.extendedColorLight, MatterDeviceType.bridgedNode],
                serverClusters: [onOff, level, color]),
        ]
        let lights = EndpointDescription.lights(in: endpoints)
        #expect(lights.map(\.endpoint) == [3, 4])
        #expect(lights.map(\.bridgedNodeEndpoint) == [3, 4])
    }

    @Test func findsTheBridgedNodeAboveALight() {
        // all-devices-app's composed bridged device: aggregator, Bridged Node, light.
        let endpoints = [
            EndpointDescription(
                endpoint: 1, deviceTypes: [MatterDeviceType.aggregator], serverClusters: [0x001D], parts: [2, 3]),
            EndpointDescription(
                endpoint: 2, deviceTypes: [MatterDeviceType.bridgedNode], serverClusters: [0x001D, 0x0039],
                parts: [3]),
            EndpointDescription(
                endpoint: 3, deviceTypes: [MatterDeviceType.dimmableLight], serverClusters: [onOff, level]),
            EndpointDescription(
                endpoint: 4, deviceTypes: [MatterDeviceType.onOffLight], serverClusters: [onOff]),
        ]
        let lights = EndpointDescription.lights(in: endpoints)
        #expect(lights.map(\.endpoint) == [3, 4])
        #expect(lights.map(\.bridgedNodeEndpoint) == [2, nil])
    }

    @Test func skipsDevicesThatAreNotLights() {
        let fan = EndpointDescription(endpoint: 1, deviceTypes: [0x002B], serverClusters: [onOff])
        let rootOnOff = EndpointDescription(endpoint: 0, serverClusters: [onOff])
        #expect(EndpointDescription.lights(in: [fan, rootOnOff]).isEmpty)
    }

    @Test func treatsPlugsAsOutlets() {
        let plug = EndpointDescription(
            endpoint: 1, deviceTypes: [MatterDeviceType.onOffPlugInUnit], serverClusters: [onOff])
        #expect(plug.isControllableLight)
        #expect(plug.kind == .outlet)
        #expect(plug.capabilities(colorCapabilities: nil, colorFeatures: nil).isEmpty)
    }

    @Test func takesTheMostSpecificDeviceType() {
        func description(_ types: Set<UInt32>) -> EndpointDescription {
            EndpointDescription(endpoint: 1, deviceTypes: types, serverClusters: [onOff])
        }
        #expect(description([]).deviceType == nil)
        #expect(description([]).kind == .light)
        #expect(
            description([MatterDeviceType.dimmableLight, MatterDeviceType.extendedColorLight]).deviceType
                == .extendedColorLight)
        #expect(
            description([MatterDeviceType.onOffPlugInUnit, MatterDeviceType.onOffLight]).deviceType == .onOffLight)
        let control = description([MatterDeviceType.mountedDimmableLoadControl, MatterDeviceType.bridgedNode])
        #expect(control.deviceType == .mountedDimmableLoadControl)
        #expect(control.kind == .mountedControl)
        #expect(Set(LightDeviceType.byPrecedence) == Set(LightDeviceType.allCases))
    }

    @Test func derivesCapabilitiesFromClustersAndColorBits() {
        let light = EndpointDescription(endpoint: 1, serverClusters: [onOff, level, color])
        #expect(light.capabilities(colorCapabilities: nil, colorFeatures: nil) == [.brightness])
        let all = MTRColorControlColorCapabilitiesBitmap([.hueSaturation, .XY, .colorTemperature]).rawValue
        #expect(
            light.capabilities(colorCapabilities: UInt32(all), colorFeatures: nil)
                == [.brightness, .colorTemperature, .hueSaturation, .xy])
        let xyOnly = MTRColorControlColorCapabilitiesBitmap.XY.rawValue
        #expect(light.capabilities(colorCapabilities: UInt32(xyOnly), colorFeatures: nil) == [.brightness, .xy])
        let dimmer = EndpointDescription(endpoint: 1, serverClusters: [onOff, level])
        #expect(dimmer.capabilities(colorCapabilities: UInt32(all), colorFeatures: nil) == [.brightness])
    }

    @Test func fallsBackToTheColorFeatureMap() {
        let light = EndpointDescription(endpoint: 1, serverClusters: [onOff, level, color])
        let features = MTRColorControlFeature([.colorTemperature, .hueAndSaturation]).rawValue
        #expect(
            light.capabilities(colorCapabilities: nil, colorFeatures: features)
                == [.brightness, .colorTemperature, .hueSaturation])
        let tunableWhite = UInt32(MTRColorControlColorCapabilitiesBitmap.colorTemperature.rawValue)
        #expect(
            light.capabilities(colorCapabilities: tunableWhite, colorFeatures: features)
                == [.brightness, .colorTemperature])
    }

    @Test func readsDescriptorAttributes() {
        func path(_ endpoint: UInt16, _ attribute: MTRAttributeIDType) -> MTRAttributePath {
            MTRAttributePath(
                endpointID: NSNumber(value: endpoint),
                clusterID: NSNumber(value: MTRClusterIDType.descriptorID.rawValue),
                attributeID: NSNumber(value: attribute.rawValue))
        }
        func array(_ items: [[String: Any]]) -> [String: Any] {
            [MTRTypeKey: MTRArrayValueType, MTRValueKey: items.map { [MTRDataKey: $0] }]
        }
        let deviceType: [String: Any] = [
            MTRTypeKey: MTRStructureValueType,
            MTRValueKey: [
                [
                    MTRContextTagKey: NSNumber(value: 0),
                    MTRDataKey: DataValue.unsigned(MatterDeviceType.colorTemperatureLight),
                ],
                [MTRContextTagKey: NSNumber(value: 1), MTRDataKey: DataValue.unsigned(4)],
            ],
        ]
        let descriptors: [MTRAttributePath: [String: Any]] = [
            path(1, .clusterDescriptorAttributeServerListID): array([
                DataValue.unsigned(onOff), DataValue.unsigned(level),
            ]),
            path(1, .clusterDescriptorAttributeDeviceTypeListID): array([deviceType]),
        ]
        let endpoints = MatterNode.endpoints(fromDescriptors: descriptors)
        #expect(
            endpoints == [
                EndpointDescription(
                    endpoint: 1, deviceTypes: [MatterDeviceType.colorTemperatureLight], serverClusters: [onOff, level])
            ])
    }
}

@Suite("Fabric & certificates")
struct FabricTests {
    @Test func signaturesVerifyWithCryptoKit() throws {
        let key = P256Keypair.ephemeral()
        let message = Data("matter".utf8)
        let raw = key.signMessageECDSA_RAW(message)
        let publicKey = try P256.Signing.PublicKey(x963Representation: key.publicKeyX963)
        let signature = try P256.Signing.ECDSASignature(rawRepresentation: raw)
        #expect(publicKey.isValidSignature(signature, for: message))
    }

    @Test func createdFabricMatchesItsRootKey() throws {
        let root = P256Keypair.ephemeral()
        let fabric = try FabricIdentity.create(rootKey: root)
        #expect(FabricIdentity.fabricIDRange.contains(fabric.fabricID))
        #expect(fabric.ipk.count == 16)
        #expect(fabric.matches(rootKey: root))
        #expect(!fabric.matches(rootKey: .ephemeral()))
        let certificate = try certificateInfo(fabric.rootCertificate)
        #expect(certificate.subject.fabricID?.uint64Value == fabric.fabricID)
        #expect(certificate.subject.rootCACertificateID != nil)
    }

    @Test func eachFabricHasItsOwnIDAndIPK() throws {
        let root = P256Keypair.ephemeral()
        let first = try FabricIdentity.create(rootKey: root)
        let second = try FabricIdentity.create(rootKey: root)
        #expect(first.fabricID != second.fabricID)
        #expect(first.ipk != second.ipk)
    }

    @Test func certificatesAreValidFromADayAgoForTwentyYears() {
        let validity = FabricIdentity.validity
        #expect(validity.start < .now.addingTimeInterval(-23 * 3_600))
        #expect(validity.start > .now.addingTimeInterval(-25 * 3_600))
        let years = Calendar(identifier: .gregorian).dateComponents([.year], from: validity.start, to: validity.end)
        #expect(years.year == 20)
    }

    @Test func decodesFabricSavedBeforeFormatVersions() throws {
        let fabric = try FabricIdentity.create(rootKey: .ephemeral())
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(fabric)) as? [String: Any])
        json["formatVersion"] = nil
        let decoded = try FabricIdentity.decode(JSONSerialization.data(withJSONObject: json))
        #expect(decoded.fabricID == fabric.fabricID)
        #expect(decoded.formatVersion == nil)
    }

    @Test func rejectsFabricFromNewerFormat() throws {
        var fabric = try FabricIdentity.create(rootKey: .ephemeral())
        #expect(fabric.formatVersion == FabricIdentity.currentFormatVersion)
        fabric.formatVersion = FabricIdentity.currentFormatVersion + 1
        let data = try JSONEncoder().encode(fabric)
        #expect(throws: LumenError.unsupportedDataVersion) { try FabricIdentity.decode(data) }
    }

    @Test func controllerCredentialsCarryAdminCAT() throws {
        let root = P256Keypair.ephemeral()
        let operational = P256Keypair.ephemeral()
        let fabric = try FabricIdentity.create(rootKey: root)
        let credentials = try fabric.makeControllerCredentials(rootKey: root, operationalKey: operational)

        #expect(FabricIdentity.operationalNodeIDRange.contains(credentials.nodeID))
        #expect(credentials.matches(operationalKey: operational))
        #expect(!credentials.matches(operationalKey: .ephemeral()))

        let tlv = try #require(MTRCertificates.convertX509Certificate(credentials.operationalCertificate))
        let info = try #require(MTRCertificateInfo(tlvBytes: tlv))
        #expect(info.subject.caseAuthenticatedTags == [NSNumber(value: FabricIdentity.adminCAT)])
        #expect(info.subject.nodeID?.uint64Value == credentials.nodeID)
        #expect(info.subject.fabricID?.uint64Value == fabric.fabricID)
    }

    @Test func adminSubjectIsCATSubject() {
        #expect(FabricIdentity.adminSubject == 0xFFFF_FFFD_4C55_0001)
    }

    @Test func issuerGivesADeviceACertificateForItsKeyOnLumensFabric() throws {
        let root = P256Keypair.ephemeral()
        let fabric = try FabricIdentity.create(rootKey: root)
        let issuer = DeviceCertificateIssuer(
            rootKey: root, rootCertificate: fabric.rootCertificate, fabricID: fabric.fabricID)
        let device = P256Keypair.ephemeral()

        let chain = try issuer.issue(csr: try MTRCertificates.createCertificateSigningRequest(device))

        #expect(chain.rootCertificate == fabric.rootCertificate)
        #expect(chain.intermediateCertificate == nil)
        // Lumen's controllers administer the device through their CAT, whichever one adds it.
        #expect(chain.adminSubject?.uint64Value == FabricIdentity.adminSubject)
        #expect(MTRCertificates.keypair(device, matchesCertificate: chain.operationalCertificate))
        let certificate = try certificateInfo(chain.operationalCertificate)
        #expect(certificate.subject.fabricID?.uint64Value == fabric.fabricID)
        #expect(FabricIdentity.operationalNodeIDRange.contains(try #require(certificate.subject.nodeID).uint64Value))
        #expect(certificate.subject.caseAuthenticatedTags.isEmpty)
        #expect(
            certificate.issuer.rootCACertificateID
                == (try certificateInfo(fabric.rootCertificate)).subject.rootCACertificateID)
    }

    @Test func issuerGivesEachDeviceANodeIDOfItsOwn() throws {
        let root = P256Keypair.ephemeral()
        let fabric = try FabricIdentity.create(rootKey: root)
        let issuer = DeviceCertificateIssuer(
            rootKey: root, rootCertificate: fabric.rootCertificate, fabricID: fabric.fabricID)
        let nodeIDs = try (0..<3).map { _ in
            let chain = try issuer.issue(
                csr: try MTRCertificates.createCertificateSigningRequest(P256Keypair.ephemeral()))
            return try #require(try certificateInfo(chain.operationalCertificate).subject.nodeID)
        }
        #expect(Set(nodeIDs).count == 3)
    }

    @Test func issuerRefusesARequestThatIsNotACSR() throws {
        let root = P256Keypair.ephemeral()
        let fabric = try FabricIdentity.create(rootKey: root)
        let issuer = DeviceCertificateIssuer(
            rootKey: root, rootCertificate: fabric.rootCertificate, fabricID: fabric.fabricID)
        #expect(throws: (any Error).self) { try issuer.issue(csr: Data("not a CSR".utf8)) }
    }

    @Test func bundlesProductionPAARoots() {
        let roots = ProductAttestation.productionRoots
        #expect(roots.count > 50)
        let aqara = roots.contains { der in
            SecCertificateCreateWithData(nil, der as CFData)
                .flatMap { SecCertificateCopySubjectSummary($0) as String? }?
                .contains("Aqara") == true
        }
        #expect(aqara)
    }

    /// `scripts/update-paa-roots.sh` names each root by its subject key identifier.
    @Test func eachPAARootIsSelfSignedAndNamedByItsKeyIdentifier() throws {
        let files = try ProductAttestation.rootFiles()
        #expect(files.count == ProductAttestation.productionRoots.count)
        for file in files {
            let certificate = try #require(
                SecCertificateCreateWithData(nil, try Data(contentsOf: file) as CFData), "\(file.lastPathComponent)")
            let keyID = try #require(subjectKeyIdentifier(of: certificate), "\(file.lastPathComponent)")
            #expect(file.deletingPathExtension().lastPathComponent == keyID.map { String(format: "%02X", $0) }.joined())
            #expect(
                SecCertificateCopyNormalizedSubjectSequence(certificate) as Data?
                    == SecCertificateCopyNormalizedIssuerSequence(certificate) as Data?)
        }
    }

    /// Returns a certificate's subject key identifier, from its X.509 extension.
    private func subjectKeyIdentifier(of certificate: SecCertificate) -> Data? {
        let keys = [kSecOIDSubjectKeyIdentifier] as CFArray
        guard let values = SecCertificateCopyValues(certificate, keys, nil) as? [CFString: Any],
            let property = values[kSecOIDSubjectKeyIdentifier] as? [CFString: Any],
            let sections = property[kSecPropertyKeyValue] as? [[CFString: Any]]
        else { return nil }
        // The extension's sections are its criticality and the identifier itself.
        return sections.lazy.compactMap { $0[kSecPropertyKeyValue] as? Data }.first
    }
}

@Suite("Light registry")
struct LightRegistryTests {
    private func makeRegistry() throws -> (LightRegistry, UserDefaults) {
        let suite = "LumenKitTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        return (LightRegistry(defaults: defaults), defaults)
    }

    private func light(_ nodeID: UInt64, _ endpoint: UInt16 = 1) -> LightID {
        LightID(nodeID: nodeID, endpoint: endpoint)
    }

    @Test func addsEachNodeOnce() throws {
        let (registry, _) = try makeRegistry()
        registry.add(0xFFFF_FFEF_FFFF_FFFF)
        registry.add(0xFFFF_FFEF_FFFF_FFFF)
        registry.add(7)
        #expect(registry.nodeIDs == [0xFFFF_FFEF_FFFF_FFFF, 7])
    }

    @Test func removingANodeForgetsItsLights() throws {
        let (registry, _) = try makeRegistry()
        registry.add(7)
        registry.add(8)
        for id in [light(7, 1), light(7, 2), light(8)] { registry.adopt(id) }
        registry.setPendingName("Desk", for: 7)
        registry.setRoom("Office", for: light(7, 2))
        registry.setName("Left", for: light(7, 1))
        registry.remove(7)
        #expect(registry.nodeIDs == [8])
        #expect(registry.lightIDs == [light(8)])
        #expect(registry.pendingNames.isEmpty)
        #expect(registry.rooms.isEmpty)
        #expect(registry.names.isEmpty)
    }

    @Test func adoptsEachLightOnceInOrder() throws {
        let (registry, _) = try makeRegistry()
        for id in [light(2), light(1, 2), light(2), light(1, 1)] { registry.adopt(id) }
        #expect(registry.lightIDs == [light(2), light(1, 2), light(1, 1)])
    }

    @Test func storesOrderAndKeepsUnlistedLightsLast() throws {
        let (registry, _) = try makeRegistry()
        for id in [light(1), light(2), light(3, 1), light(3, 2)] { registry.adopt(id) }
        registry.setOrder([light(3, 2), light(1)])
        #expect(registry.lightIDs == [light(3, 2), light(1), light(2), light(3, 1)])
    }

    @Test func storesTrimmedRoomsAndNamesAndClearsBlankOnes() throws {
        let (registry, _) = try makeRegistry()
        registry.setRoom("  Kitchen ", for: light(1))
        registry.setRoom("Office", for: light(1, 2))
        registry.setName(" Left ", for: light(1))
        #expect(registry.rooms == [light(1): "Kitchen", light(1, 2): "Office"])
        #expect(registry.names == [light(1): "Left"])
        registry.setRoom("   ", for: light(1, 2))
        registry.setName("", for: light(1))
        #expect(registry.rooms == [light(1): "Kitchen"])
        #expect(registry.names.isEmpty)
    }

}

@Suite("Thread border routers")
struct ThreadBorderRouterTests {
    @Test func readsMeshCoPTXTRecord() {
        let router = ThreadBorderRouter(
            serviceName: "Living Room",
            txtRecord: NWTXTRecord(["nn": "MyHome", "vn": "Apple Inc.", "rv": "1"])
        )
        #expect(router.id == "Living Room")
        #expect(router.networkName == "MyHome")
    }

    @Test func treatsMissingAndEmptyNetworkNamesAsUnknown() {
        #expect(ThreadBorderRouter(serviceName: "TV", txtRecord: NWTXTRecord(["nn": ""])).networkName == nil)
        #expect(ThreadBorderRouter(serviceName: "TV", txtRecord: NWTXTRecord()).networkName == nil)
    }

    @Test func listsEachNetworkOnceInOrder() {
        let routers = [
            ThreadBorderRouter(serviceName: "A", txtRecord: NWTXTRecord(["nn": "Office"])),
            ThreadBorderRouter(serviceName: "B", txtRecord: NWTXTRecord(["nn": "Home"])),
            ThreadBorderRouter(serviceName: "C", txtRecord: NWTXTRecord(["nn": "Office"])),
            ThreadBorderRouter(serviceName: "D", txtRecord: NWTXTRecord()),
        ]
        #expect(ThreadBorderRouter.networkNames(of: routers) == ["Home", "Office"])
    }

    @MainActor
    @Test(.timeLimit(.minutes(1)))
    func stopsSearchingAfterInitialDuration() async throws {
        let browser = ThreadBorderRouterBrowser(initialSearchDuration: .milliseconds(10))
        browser.start()
        #expect(browser.isSearching)
        // The search ends on the main actor once the duration passes, however busy it is.
        while browser.isSearching { try await Task.sleep(for: .milliseconds(10)) }
        browser.stop()
        #expect(browser.borderRouters.isEmpty)
    }
}

@Suite("Timeout")
struct TimeoutTests {
    private struct Expired: Error {}

    @Test func returnsTheResultInTime() async throws {
        let value = try await withTimeout(.seconds(5), throwing: Expired()) { 42 }
        #expect(value == 42)
    }

    @Test func throwsTheTimeoutErrorAndCancelsTheOperation() async {
        await #expect(throws: Expired.self) {
            try await withTimeout(.milliseconds(10), throwing: Expired()) {
                try await Task.sleep(for: .seconds(60))
            }
        }
    }

    @Test func passesOnTheOperationsError() async {
        struct Failure: Error {}
        await #expect(throws: Failure.self) {
            try await withTimeout(.seconds(5), throwing: Expired()) { throw Failure() }
        }
    }

    @Test func runsEveryOperationAndWaitsForThemAll() async {
        let finished = await runAll(
            Array(repeating: { try? await Task.sleep(for: .milliseconds(10)) }, count: 3),
            waitingAtMost: .seconds(5))
        #expect(finished == 3)
    }

    @Test func stopsWaitingForOperationsThatIgnoreCancellation() async {
        let clock = ContinuousClock()
        let start = clock.now
        // An operation that doesn't respond to cancellation, like an MTRDevice command.
        let stuck: @Sendable @isolated(any) () async -> Void = {
            await withCheckedContinuation { continuation in
                DispatchQueue.global().asyncAfter(deadline: .now() + 30) { continuation.resume() }
            }
        }
        let done: @Sendable @isolated(any) () async -> Void = {}
        let finished = await runAll([stuck, done], waitingAtMost: .milliseconds(200))
        #expect(finished == 1)
        #expect(clock.now - start < .seconds(5))
    }
}

@Suite("Light commands and snapshots")
struct LightSnapshotTests {
    @Test func sceneCommandsFollowCapabilities() {
        let sunset = LightScene(.sunset)
        #expect(sunset.commands(for: []) == [.power(true)])
        #expect(sunset.commands(for: [.brightness]) == [.brightness(sunset.brightness)])
        #expect(
            sunset.commands(for: [.brightness, .colorTemperature])
                == [.kelvin(sunset.kelvin), .brightness(sunset.brightness)])
        #expect(
            sunset.commands(for: [.brightness, .colorTemperature, .hueSaturation])
                == [.color(LightColor(hue: 0.07, saturation: 0.85)), .brightness(sunset.brightness)])
    }

    @Test func applyingChangesOnlySupportedState() {
        let switchOnly = LightSnapshot(id: LightID(nodeID: 1, endpoint: 1), name: "Plug", kind: .outlet)
        #expect(switchOnly.applying(.power(true)).isOn)
        #expect(switchOnly.applying(.brightness(0.5)) == switchOnly)
        #expect(switchOnly.applying(.kelvin(2700)) == switchOnly)

        let dimmable = LightSnapshot(id: LightID(nodeID: 1, endpoint: 2), name: "Lamp", capabilities: [.brightness])
        let dimmed = dimmable.applying(.brightness(0.5))
        #expect(dimmed.isOn)
        #expect(dimmed.level == LightMath.level(fromFraction: 0.5, in: dimmable.levelRange))
    }

    @Test func storeKeepsOrderAndUpdatesInPlace() throws {
        let suite = "LightSnapshotTests.\(UUID())"
        defer { UserDefaults().removePersistentDomain(forName: suite) }
        let store = LightSnapshotStore(suiteName: suite)
        let first = LightSnapshot(id: LightID(nodeID: 1, endpoint: 1), name: "A")
        let second = LightSnapshot(id: LightID(nodeID: 2, endpoint: 1), name: "B")
        #expect(store.store([first, second]))
        #expect(!store.store([first, second]))

        store.update([second.applying(.power(true))])
        #expect(store.snapshots.map(\.name) == ["A", "B"])
        #expect(try #require(store.snapshot(for: second.id)).isOn)
    }
}

#if DEBUG
    @Suite struct DevelopmentAttestationTests {
        private let defaults: UserDefaults
        private let suite = "LumenKitTests.DevelopmentAttestation.\(UUID().uuidString)"

        init() throws {
            defaults = try #require(UserDefaults(suiteName: suite))
        }

        @Test func trustsNothingWithoutLaunchArguments() {
            #expect(DevelopmentAttestation.load(from: defaults) == nil)
        }

        @Test func decodesTheCertificatesItIsGiven() {
            let root = Data([0x30, 0x82, 0x01])
            let signer = Data([0x30, 0x82, 0x02])
            defaults.set([root.base64EncodedString()], forKey: DevelopmentAttestation.rootsKey)
            defaults.set([signer.base64EncodedString(), "not base64"], forKey: DevelopmentAttestation.signersKey)
            let expected = DevelopmentAttestation(
                productAttestationAuthorities: [root], certificationDeclarationSigners: [signer]
            )
            #expect(DevelopmentAttestation.load(from: defaults) == expected)
            defaults.removePersistentDomain(forName: suite)
        }
    }
#endif
