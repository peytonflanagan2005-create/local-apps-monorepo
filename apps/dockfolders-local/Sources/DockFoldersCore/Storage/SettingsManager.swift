import Foundation

public final class SettingsManager: ObservableObject {
    public enum Keys {
        public static let panelPresentationMode = "universal.panelPresentationMode"
        public static let hideMenuBarIcon = "universal.hideMenuBarIcon"
        public static let defaultIconMode = "universal.defaultIconMode"
        public static let defaultIconGrid = "universal.defaultIconGrid"
        public static let defaultIconBackground = "universal.defaultIconBackground"
        public static let defaultPanelStyle = "universal.defaultPanelStyle"
        public static let animationSpeed = "universal.animationSpeed"
        public static let gestureMap = "universal.gestureMap"
        public static let expandedFolderStyle = "universal.expandedFolderStyle"
    }

    private let defaults: UserDefaults

    @Published public var panelPresentationMode: String {
        didSet { defaults.set(panelPresentationMode, forKey: Keys.panelPresentationMode) }
    }

    @Published public var hideMenuBarIcon: Bool {
        didSet { defaults.set(hideMenuBarIcon, forKey: Keys.hideMenuBarIcon) }
    }

    @Published public var defaultIconMode: IconMode {
        didSet { defaults.set(defaultIconMode.rawValue, forKey: Keys.defaultIconMode) }
    }

    @Published public var defaultIconGrid: IconGridPreset {
        didSet { defaults.set(defaultIconGrid.rawValue, forKey: Keys.defaultIconGrid) }
    }

    @Published public var defaultIconBackground: String {
        didSet { defaults.set(defaultIconBackground, forKey: Keys.defaultIconBackground) }
    }

    @Published public var defaultPanelStyle: String {
        didSet { defaults.set(defaultPanelStyle, forKey: Keys.defaultPanelStyle) }
    }

    @Published public var animationSpeed: Double {
        didSet { defaults.set(animationSpeed, forKey: Keys.animationSpeed) }
    }

    @Published public var expandedFolderStyle: ExpandedLayoutStyle {
        didSet { defaults.set(expandedFolderStyle.rawValue, forKey: Keys.expandedFolderStyle) }
    }

    @Published public var gestureMap: GestureMap {
        didSet {
            if let data = try? JSONEncoder().encode(gestureMap) {
                defaults.set(data, forKey: Keys.gestureMap)
            }
        }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.panelPresentationMode = defaults.string(forKey: Keys.panelPresentationMode) ?? "popover"
        self.hideMenuBarIcon = defaults.bool(forKey: Keys.hideMenuBarIcon)
        self.defaultIconMode = IconMode(rawValue: defaults.string(forKey: Keys.defaultIconMode) ?? "") ?? .dynamic
        self.defaultIconGrid = IconGridPreset(rawValue: defaults.string(forKey: Keys.defaultIconGrid) ?? "") ?? .grid2x2
        self.defaultIconBackground = defaults.string(forKey: Keys.defaultIconBackground) ?? "glass"
        self.defaultPanelStyle = defaults.string(forKey: Keys.defaultPanelStyle) ?? "glass"
        let speed = defaults.double(forKey: Keys.animationSpeed)
        self.animationSpeed = speed > 0 ? speed : 1.0
        self.expandedFolderStyle = ExpandedLayoutStyle(rawValue: defaults.string(forKey: Keys.expandedFolderStyle) ?? "") ?? .grid

        if let data = defaults.data(forKey: Keys.gestureMap),
           let decoded = try? JSONDecoder().decode(GestureMap.self, from: data) {
            self.gestureMap = decoded
        } else {
            self.gestureMap = GestureMap()
        }
    }
}
