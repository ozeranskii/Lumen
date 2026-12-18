import Matter

/// A Matter onboarding payload that a person typed or pasted.
public struct SetupCode: Sendable, Hashable {
    /// Why some input isn't a setup code.
    public enum Problem: Error, Equatable {
        /// The input has letters or other characters, as model and serial numbers do,
        /// and isn't an `MT:` QR code payload.
        case notMatterCode
        /// The input has digits only, but not 11 or 21 of them.
        case wrongDigitCount(Int)
        /// The input has the right form, but its check digit or contents are wrong.
        case invalid
    }

    /// The normalized payload: an `MT:` QR code string or the digits of a manual pairing code.
    public let payload: String
    /// The discriminator in the code; only its high 4 bits when ``hasShortDiscriminator`` is `true`.
    public let discriminator: UInt16
    /// A Boolean value that indicates whether the code carries only the high 4 bits of the
    /// discriminator, as manual pairing codes do.
    public let hasShortDiscriminator: Bool

    /// Creates a setup code from user input, or returns `nil` if Matter.framework can't parse it.
    ///
    /// Accepts `MT:` QR code strings and 11- or 21-digit manual pairing codes with any
    /// spaces or dashes.
    public init?(_ input: String) {
        guard case .success(let code)? = Self.parse(input) else { return nil }
        self = code
    }

    private init(payload: String, parsed: MTRSetupPayload) {
        self.payload = payload
        discriminator = parsed.discriminator.uint16Value
        hasShortDiscriminator = parsed.hasShortDiscriminator
    }

    /// Returns why the input isn't a setup code, or `nil` if it is one or is empty.
    public static func problem(with input: String) -> Problem? {
        guard case .failure(let problem)? = parse(input) else { return nil }
        return problem
    }

    /// A Boolean value that indicates whether a device that advertises the 12-bit
    /// `discriminator` can be the one this code belongs to.
    public func matches(discriminator advertised: UInt16) -> Bool {
        hasShortDiscriminator ? advertised >> 8 == discriminator : advertised == discriminator
    }

    private static func parse(_ input: String) -> Result<SetupCode, Problem>? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let payload: String
        if trimmed.uppercased().hasPrefix("MT:") {
            payload = trimmed
        } else {
            guard trimmed.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == " " || $0 == "-" }) else {
                return .failure(.notMatterCode)
            }
            let digits = trimmed.filter(\.isNumber)
            guard digits.count == 11 || digits.count == 21 else { return .failure(.wrongDigitCount(digits.count)) }
            payload = digits
        }
        guard let parsed = MTRSetupPayload(payload: payload) else { return .failure(.invalid) }
        return .success(SetupCode(payload: payload, parsed: parsed))
    }
}
