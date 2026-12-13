import Cocoa

// Arc-length resampling removes drawing speed. Light smoothing removes hand tremor.
func recognitionSample(_ points:[CGPoint])->[CGPoint] {
    let raw = sample(points)
    guard raw.count == 48 else { return [] }
    var smooth = raw
    for i in 1..<47 {
        smooth[i] = CGPoint(x:raw[i-1].x*0.2+raw[i].x*0.6+raw[i+1].x*0.2,
                            y:raw[i-1].y*0.2+raw[i].y*0.6+raw[i+1].y*0.2)
    }
    return sample(smooth)
}
func elasticScore(_ a:[CGPoint],_ b:[CGPoint])->CGFloat {
    guard a.count == 48,b.count == 48 else { return 10 }
    // Small rotations tolerate a tilted hand, while keeping compass direction.
    return [-12.0,-6,0,6,12].map { degrees -> CGFloat in
        let r = degrees * .pi/180, c = cos(r),s = sin(r)
        let rotated = a.map{CGPoint(x:$0.x*c-$0.y*s,y:$0.x*s+$0.y*c)}
        var previous = [CGFloat](repeating:100,count:49)
        previous[0] = 0
        for i in 1...48 {
            var row = [CGFloat](repeating:100,count:49)
            for j in max(1,i-5)...min(48,i+5) {
                let cost = distance(rotated[i-1],b[j-1])
                row[j] = cost + min(previous[j-1],previous[j]+0.055,row[j-1]+0.055)
            }
            previous = row
        }
        let endpoints = (distance(rotated[0],b[0])+distance(rotated[47],b[47]))/2
        return previous[48]/48 + endpoints*0.12
    }.min() ?? 10
}

// Choose an actual central example so turns are not erased by averaging coordinates.
func representativeSample(_ samples:[[CGPoint]])->Int {
    guard !samples.isEmpty else { return 0 }
    return samples.indices.min { i,j in
        samples.indices.map{elasticScore(samples[i],samples[$0])}.reduce(0,+) <
        samples.indices.map{elasticScore(samples[j],samples[$0])}.reduce(0,+)
    } ?? 0
}
extension Action {
    func recognitionDistance(_ input:[CGPoint])->CGFloat {
        let templates = trainingSamples?.count == 3 ? trainingSamples! : [recognitionSample(shape)]
        let distances = templates.map{elasticScore(input,$0)}.sorted()
        guard let best = distances.first else { return 10 }
        // The typical sample controls the result; one unusual recording cannot dominate.
        if distances.count == 3 { return best*0.35 + distances[1]*0.65 }
        return best
    }
}
