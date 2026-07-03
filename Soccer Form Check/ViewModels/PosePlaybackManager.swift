import SwiftUI
import AVKit
import Observation

@Observable
class PosePlaybackManager {
    var currentFrame: YOLOFrame?
    private var frames: [YOLOFrame] = []
    
    private weak var player: AVPlayer?
    private var timeObserverToken: Any?
    
    init(framesJSON: String) {
        loadFrames(from: framesJSON)
    }
    
    var allFrames: [YOLOFrame] {
        return frames
    }
    
    var availablePersonIDs: [Int] {
        var ids = Set<Int>()
        for frame in frames {
            for person in frame.persons {
                ids.insert(person.id)
            }
        }
        return Array(ids).sorted()
    }
    
    private func loadFrames(from jsonString: String) {
        guard !jsonString.isEmpty, let data = jsonString.data(using: .utf8) else {
            return
        }
        
        do {
            let decoder = JSONDecoder()
            decoder.keyDecodingStrategy = .convertFromSnakeCase
            self.frames = try decoder.decode([YOLOFrame].self, from: data)
            print("📊 [PosePlaybackManager] Loaded \(self.frames.count) frames from JSON")
        } catch {
            print("⚠️ [PosePlaybackManager] Failed to decode frames JSON: \(error)")
        }
    }
    
    func startMonitoring(player: AVPlayer) {
        stopMonitoring()
        self.player = player
        
        // 30fps (approx 0.033s) interval to update skeleton positions smoothly
        let interval = CMTime(value: 1, timescale: 30)
        timeObserverToken = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            self?.updatePose(at: time.seconds)
        }
    }
    
    func stopMonitoring() {
        if let token = timeObserverToken {
            player?.removeTimeObserver(token)
            timeObserverToken = nil
        }
        player = nil
    }
    
    func updatePose(at time: TimeInterval) {
        guard !frames.isEmpty else { return }
        
        // Find the frame with the closest timestamp to the current playback time
        var bestFrame = frames[0]
        var minDiff = abs(bestFrame.timestamp - time)
        
        for frame in frames {
            let diff = abs(frame.timestamp - time)
            if diff < minDiff {
                minDiff = diff
                bestFrame = frame
            }
        }
        
        // Update the currentFrame to be observed by views
        self.currentFrame = bestFrame
    }
}
