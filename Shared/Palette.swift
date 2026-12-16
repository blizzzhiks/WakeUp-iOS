import Foundation

enum Palette {
    // Smooth neighboring bins on the hue circle. Shadows and achromatic
    // highlights should not overwhelm the colored parts of a photograph.
    static func hue(_ rgba:[UInt8]) -> Double? {
        var votes = [Double](repeating:0,count:36)
        var chroma = 0.0
        for i in stride(from:0,to:rgba.count-3,by:4) {
            let r = Double(rgba[i])/255, g = Double(rgba[i+1])/255, b = Double(rgba[i+2])/255
            let high = max(r,g,b), d = high - min(r,g,b)
            guard high > 0.09, d > 0.045 else { continue }
            let h = high == r ? (g-b)/d : high == g ? 2+(b-r)/d : 4+(r-g)/d
            let bin = Int(((h+6)*6).rounded()) % 36
            let weight = d * (0.25 + d/high)
            votes[bin] += weight
            chroma += weight
        }
        guard chroma > Double(rgba.count/4)*0.012 else { return nil }
        func vote(_ index:Int) -> Double { votes[(index+36)%36] }
        let smooth = votes.indices.map { i in vote(i)*2 + vote(i-1) + vote(i+1) }
        guard let best = smooth.indices.max(by:{ smooth[$0] < smooth[$1] }) else { return nil }
        let offset = (vote(best+1)-vote(best-1))/(vote(best)+vote(best+1)+vote(best-1))
        return (Double(best)+offset+36).truncatingRemainder(dividingBy:36)/36
    }
}
