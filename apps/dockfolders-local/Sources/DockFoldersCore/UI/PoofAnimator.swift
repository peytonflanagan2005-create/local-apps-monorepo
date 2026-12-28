import AppKit

public enum PoofAnimator {
    public static func playFeedback() {
        NSSound(named: NSSound.Name("Funk"))?.play()
    }
}
