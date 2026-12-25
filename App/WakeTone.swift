import AVFoundation
import Foundation

enum WakeTone {
    // Check decoded PCM, including the final CAF, without playing anything.
    static func onset(_ input:AVAudioFile) throws -> AVAudioFramePosition? {
        let f = input.processingFormat
        guard f.sampleRate >= 8000, f.sampleRate <= 96000,
              f.channelCount > 0, f.channelCount <= 2,
              let buf = AVAudioPCMBuffer(pcmFormat:f,frameCapacity:AVAudioFrameCount(f.sampleRate/10)),
              let samples = buf.floatChannelData else { return nil }
        let limit = min(input.length,AVAudioFramePosition(27*f.sampleRate))
        var consecutive = 0
        while input.framePosition < limit {
            let at = input.framePosition
            let n = min(AVAudioFramePosition(buf.frameCapacity),limit-at)
            try input.read(into:buf,frameCount:AVAudioFrameCount(n))
            guard buf.frameLength > 0,input.framePosition > at else { break }
            var energy:Float = 0
            for c in 0..<Int(f.channelCount) {
                for i in 0..<Int(buf.frameLength) {
                    let v = samples[c][i]
                    energy += v*v
                }
            }
            let mean = energy / Float(buf.frameLength) / Float(f.channelCount)
            consecutive = mean.isFinite && mean > 0.0001 ? consecutive+1 : 0
            if consecutive == 2 { return max(0,at-2*AVAudioFramePosition(buf.frameCapacity)) }
        }
        return nil
    }
    static func render(from url:URL,to output:URL) throws -> Bool {
        let input = try AVAudioFile(forReading:url)
        guard let start = try onset(input) else { return false }
        let f = input.processingFormat
        input.framePosition = start
        let settings:[String:Any] = [AVFormatIDKey:kAudioFormatLinearPCM,
            AVSampleRateKey:f.sampleRate,AVNumberOfChannelsKey:f.channelCount,
            AVLinearPCMBitDepthKey:16,AVLinearPCMIsFloatKey:false,
            AVLinearPCMIsBigEndianKey:false,AVLinearPCMIsNonInterleaved:false]
        guard let buf = AVAudioPCMBuffer(pcmFormat:f,frameCapacity:16384) else { return false }
        do {
            let file = try AVAudioFile(forWriting:output,settings:settings)
            var remaining = min(input.length-start,AVAudioFramePosition(f.sampleRate*27))
            while remaining > 0 {
                try input.read(into:buf,frameCount:AVAudioFrameCount(min(remaining,16384)))
                if buf.frameLength == 0 { break }
                try file.write(from:buf)
                remaining -= AVAudioFramePosition(buf.frameLength)
            }
        }
        let result = try AVAudioFile(forReading:output)
        guard result.length >= AVAudioFramePosition(f.sampleRate),let audible = try onset(result) else { return false }
        return audible < AVAudioFramePosition(f.sampleRate)
    }
}
