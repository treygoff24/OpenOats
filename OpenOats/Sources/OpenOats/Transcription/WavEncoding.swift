import Foundation

enum WavEncoding {
    /// Encode mono Float32 samples as 16-bit PCM WAV data.
    static func encodeMono16BitPCM(samples: [Float], sampleRate: Int = 16_000) -> Data {
        let bytesPerSample = 2
        let dataSize = samples.count * bytesPerSample
        var data = Data()
        data.reserveCapacity(44 + dataSize)

        func appendString(_ string: String) {
            data.append(contentsOf: string.utf8)
        }

        func appendUInt32(_ value: UInt32) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }

        func appendUInt16(_ value: UInt16) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }

        func appendInt16(_ value: Int16) {
            var littleEndian = value.littleEndian
            withUnsafeBytes(of: &littleEndian) { data.append(contentsOf: $0) }
        }

        appendString("RIFF")
        appendUInt32(UInt32(36 + dataSize))
        appendString("WAVE")
        appendString("fmt ")
        appendUInt32(16)
        appendUInt16(1)
        appendUInt16(1)
        appendUInt32(UInt32(sampleRate))
        appendUInt32(UInt32(sampleRate * bytesPerSample))
        appendUInt16(UInt16(bytesPerSample))
        appendUInt16(16)
        appendString("data")
        appendUInt32(UInt32(dataSize))

        for sample in samples {
            let clipped = min(max(sample, -1.0), 1.0)
            let intSample: Int16
            if clipped >= 1.0 {
                intSample = .max
            } else if clipped <= -1.0 {
                intSample = .min
            } else {
                intSample = Int16((clipped * Float(Int16.max)).rounded())
            }
            appendInt16(intSample)
        }

        return data
    }
}
