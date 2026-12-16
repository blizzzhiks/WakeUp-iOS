import Vision
import CryptoKit

enum CodeReader {
    static func scan(_ handler: VNImageRequestHandler, expected: String?) throws -> String? {
        // Keep Vision's full default set, including retail EAN, UPC and QR.
        let request = VNDetectBarcodesRequest()
        try handler.perform([request])
        let candidates = (request.results ?? []).compactMap { $0.payloadStringValue }
            .filter { !$0.isEmpty }.map { Data(SHA256.hash(data:Data($0.utf8))).base64EncodedString() }
        return candidates.first(where:{ Challenge.accepts($0,expected:expected) }) ?? candidates.first
    }
}
