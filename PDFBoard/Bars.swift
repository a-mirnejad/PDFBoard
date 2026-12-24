import UIKit

private func iconButton(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> UIButton {
    let button = UIButton(type: .system)
    button.setImage(Theme.symbol(symbol), for: .normal)
    button.accessibilityLabel = label
    button.tintColor = Theme.ink
    button.layer.cornerRadius = 11
    button.addAction(UIAction { _ in action() }, for: .touchUpInside)
    button.isPointerInteractionEnabled = true
    button.translatesAutoresizingMaskIntoConstraints = false
    button.widthAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
    button.heightAnchor.constraint(equalToConstant: 44).isActive = true
    return button
}

/// A small picture and a word side by side, with room around them.
private func setTitle(_ title: String?, on button: UIButton, side: CGFloat) {
    UIView.performWithoutAnimation {
        button.setTitle(title.map { "  " + $0 }, for: .normal)
        button.titleLabel?.font = Theme.font(15)
        button.contentEdgeInsets = UIEdgeInsets(top: 0, left: side, bottom: 0, right: side)
        button.layoutIfNeeded()
    }
}

private func spacer() -> UIView {
    let view = UIView()
    view.setContentHuggingPriority(UILayoutPriority(1), for: .horizontal)
    view.setContentCompressionResistancePriority(UILayoutPriority(1), for: .horizontal)
    return view
}

/// First row: files, pages, tools, recording.
final class ToolBar: UIStackView {
    var onFiles: (() -> Void)?
    var onPages: (() -> Void)?
    var onStep: ((Int) -> Void)?
    var onTool: ((Tool) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onSound: (() -> Void)?
    var onRecord: (() -> Void)?
    var onPause: (() -> Void)?
    var onFull: (() -> Void)?

    /// Opens when the microphone button is held.
    var soundMenu: UIMenu? { didSet { sound.menu = soundMenu } }
    var moreMenu: UIMenu? {
        didSet {
            more.menu = moreMenu
            more.showsMenuAsPrimaryAction = true
        }
    }

    private let number = UILabel()
    private let name = UILabel()
    private let palette = UIStackView()
    private var toolButtons: [Tool: UIButton] = [:]
    private lazy var previousButton = iconButton("chevron.left", "Previous page") { [weak self] in self?.onStep?(-1) }
    private lazy var nextButton = iconButton("chevron.right", "Next page") { [weak self] in self?.onStep?(1) }
    private lazy var undoButton = iconButton("arrow.uturn.backward", "Undo") { [weak self] in self?.onUndo?() }
    private lazy var redoButton = iconButton("arrow.uturn.forward", "Redo") { [weak self] in self?.onRedo?() }
    private lazy var sound = iconButton("mic", "Record sound") { [weak self] in self?.onSound?() }
    private lazy var record = iconButton("circle.fill", "Record") { [weak self] in self?.onRecord?() }
    private lazy var pause = iconButton("pause.fill", "Pause recording") { [weak self] in self?.onPause?() }
    private lazy var full = iconButton("arrow.up.left.and.arrow.down.right", "Full screen") { [weak self] in self?.onFull?() }
    private lazy var more = iconButton("ellipsis", "More") { }

    init() {
        super.init(frame: .zero)
        axis = .horizontal
        alignment = .center
        spacing = 2
        number.font = Theme.font(15)
        number.textColor = Theme.muted
        number.textAlignment = .center
        number.translatesAutoresizingMaskIntoConstraints = false
        number.widthAnchor.constraint(greaterThanOrEqualToConstant: 58).isActive = true

        addArrangedSubview(filesButton())
        addArrangedSubview(iconButton("rectangle.stack", "Pages") { [weak self] in self?.onPages?() })
        addArrangedSubview(previousButton)
        addArrangedSubview(number)
        addArrangedSubview(nextButton)
        let left = spacer(), right = spacer()
        addArrangedSubview(left)

        palette.spacing = 2
        palette.alignment = .center
        palette.backgroundColor = Theme.soft
        palette.layer.cornerRadius = 14
        palette.isLayoutMarginsRelativeArrangement = true
        palette.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 0, leading: 2, bottom: 0, trailing: 2)
        palette.translatesAutoresizingMaskIntoConstraints = false
        palette.heightAnchor.constraint(equalToConstant: 46).isActive = true
        for (tool, symbol, label) in ToolBar.list {
            let button = iconButton(symbol, label) { [weak self] in self?.onTool?(tool) }
            toolButtons[tool] = button
            palette.addArrangedSubview(button)
        }
        addArrangedSubview(palette)
        addArrangedSubview(undoButton)
        addArrangedSubview(redoButton)
        addArrangedSubview(right)
        for button in [sound, pause, record, full, more] { addArrangedSubview(button) }
        setCustomSpacing(8, after: record)
        left.widthAnchor.constraint(equalTo: right.widthAnchor).isActive = true
        record.layer.cornerRadius = 22
        record.setContentCompressionResistancePriority(.required, for: .horizontal)
        palette.setContentCompressionResistancePriority(.required, for: .horizontal)
    }

    /// Held upright, the iPad has no room for the page arrows; a tap on the page does the same.
    override func layoutSubviews() {
        let narrow = bounds.width < 900
        if previousButton.isHidden != narrow {
            previousButton.isHidden = narrow
            nextButton.isHidden = narrow
            name.isHidden = narrow
        }
        super.layoutSubviews()
    }

    private static let list: [(Tool, String, String)] = [
        (.pen, "pencil.line", "Pen"), (.highlighter, "highlighter", "Highlight"),
        (.laser, "cursorarrow.rays", "Pointer"), (.eraser, "eraser", "Eraser")
    ]

    /// The mark and the document's name; it opens the files.
    private func filesButton() -> UIView {
        let mark = UIImageView(image: Theme.logo(30))
        name.font = Theme.font(15, .semibold)
        name.textColor = Theme.ink
        name.lineBreakMode = .byTruncatingMiddle
        let arrow = UIImageView(image: Theme.symbol("chevron.down", 11))
        arrow.tintColor = Theme.muted
        let row = UIStackView(arrangedSubviews: [mark, name, arrow])
        row.alignment = .center
        row.spacing = 9
        row.isUserInteractionEnabled = false
        mark.setContentHuggingPriority(.required, for: .horizontal)
        mark.setContentCompressionResistancePriority(.required, for: .horizontal)
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        arrow.setContentCompressionResistancePriority(.required, for: .horizontal)
        // Stronger than the button's own idea of its width, weaker than the 200 point limit.
        name.setContentCompressionResistancePriority(UILayoutPriority(751), for: .horizontal)
        let button = UIButton(type: .custom)
        button.accessibilityLabel = "Files"
        button.addAction(UIAction { [weak self] _ in self?.onFiles?() }, for: .touchUpInside)
        button.addSubview(row)
        for v in [row, button] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false }
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: button.trailingAnchor, constant: -8),
            row.topAnchor.constraint(equalTo: button.topAnchor),
            row.bottomAnchor.constraint(equalTo: button.bottomAnchor),
            button.heightAnchor.constraint(equalToConstant: 44),
            button.widthAnchor.constraint(lessThanOrEqualToConstant: 200)
        ])
        return button
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// What the row shows now; parts that did not change are left alone.
    private var shown = ""

    func show(settings: Settings, name title: String, page: Int, count: Int, canUndo: Bool, canRedo: Bool,
              recording: Recorder.State, elapsed: TimeInterval, full isFull: Bool) {
        number.text = String(page + 1) + " / " + String(count)
        if name.text != title { name.text = title }
        previousButton.isEnabled = page > 0
        nextButton.isEnabled = page < count - 1
        undoButton.isEnabled = canUndo
        redoButton.isEnabled = canRedo
        let key = settings.tool.rawValue + String(settings.recordAudio) + String(isFull)
        if key != shown {
            shown = key
            for (tool, _, label) in ToolBar.list {
                guard let button = toolButtons[tool] else { continue }
                let on = tool == settings.tool
                button.backgroundColor = on ? Theme.ink : .clear
                button.tintColor = on ? Theme.onInk : Theme.ink
                button.setTitleColor(Theme.onInk, for: .normal)
                setTitle(on ? label : nil, on: button, side: on ? 14 : 0)
                button.accessibilityTraits = on ? [.button, .selected] : .button
            }
            sound.setImage(Theme.symbol(settings.recordAudio ? "mic" : "mic.slash"), for: .normal)
            sound.tintColor = settings.recordAudio ? Theme.ink : Theme.hot
            sound.accessibilityValue = settings.recordAudio ? "On" : "Off"
            full.setImage(Theme.symbol(isFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"), for: .normal)
            full.accessibilityLabel = isFull ? "Leave full screen" : "Full screen"
        }
        show(recording: recording, elapsed: elapsed)
    }

    private var shownClock = ""

    func show(recording: Recorder.State, elapsed: TimeInterval) {
        let active = recording != .idle
        let seconds = Int(elapsed)
        let clock = active ? String(format: "%02d:%02d", seconds / 60, seconds % 60) : "Record"
        let key = clock + String(recording == .paused)
        guard key != shownClock else { return }
        shownClock = key
        pause.isHidden = !active
        sound.isEnabled = !active
        pause.setImage(Theme.symbol(recording == .paused ? "play.fill" : "pause.fill"), for: .normal)
        pause.accessibilityLabel = recording == .paused ? "Resume recording" : "Pause recording"
        record.tintColor = active ? .white : Theme.hot
        record.setTitleColor(active ? .white : Theme.ink, for: .normal)
        record.backgroundColor = active ? Theme.hot : Theme.soft
        record.setImage(Theme.symbol(active ? "stop.fill" : "circle.fill", active ? 13 : 12), for: .normal)
        record.accessibilityLabel = active ? "Stop recording" : "Record"
        setTitle(clock, on: record, side: 15)
    }
}

/// Second row: colours, thickness and pointer behaviour of the active tool.
final class OptionsBar: UIScrollView {
    var onChange: (((inout Settings) -> Void) -> Void)?

    private let row = UIStackView()
    private var shownKey = ""
    private weak var holdLabel: UILabel?

    init() {
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = false
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = 10
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            row.heightAnchor.constraint(equalTo: frameLayoutGuide.heightAnchor)
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func traitCollectionDidChange(_ previous: UITraitCollection?) {
        super.traitCollectionDidChange(previous)
        if previous?.userInterfaceStyle != traitCollection.userInterfaceStyle, let last = shownSettings {
            shownKey = ""
            show(last)
        }
    }

    private var shownSettings: Settings?

    func show(_ s: Settings) {
        shownSettings = s
        // Rebuilt only when something other than a slider changed, so a slider is never replaced while it moves.
        let key = [s.tool.rawValue, s.style.color, String(s.style.neon), s.laserMode.rawValue].joined(separator: "|")
        guard key != shownKey else { return }
        shownKey = key
        for view in row.arrangedSubviews { view.removeFromSuperview() }

        if s.tool == .laser {
            row.addArrangedSubview(segments(["Dot", "Trail"], s.laserMode == .dot ? 0 : 1) { [weak self] index in
                self?.onChange?({ $0.laserMode = index == 0 ? .dot : .trail })
            })
        }
        if s.tool == .pen || s.tool == .laser {
            row.addArrangedSubview(segments(["Normal", "Neon"], s.style.neon ? 1 : 0) { [weak self] index in
                self?.onChange?({ settings in
                    settings.style.neon = index == 1
                    settings.style.color = index == 1 ? Settings.neonColors[0] : Settings.normalColors[1]
                })
            })
        }
        if s.tool != .eraser {
            let colors = s.tool == .highlighter ? Settings.highlighterColors : (s.style.neon ? Settings.neonColors : Settings.normalColors)
            for color in colors { row.addArrangedSubview(swatch(color, selected: color == s.style.color, neon: s.style.neon)) }
            let well = UIColorWell()
            well.supportsAlpha = false
            well.selectedColor = UIColor(hex: s.style.color)
            well.accessibilityLabel = "Custom colour"
            well.addAction(UIAction { [weak self, weak well] _ in
                guard let color = well?.selectedColor else { return }
                self?.onChange?({ $0.style.color = color.hex })
            }, for: .valueChanged)
            row.addArrangedSubview(well)
        }
        let limit: Float
        switch s.tool {
        case .pen: limit = 12
        case .highlighter: limit = 40
        case .laser: limit = 14
        case .eraser: limit = 50
        }
        row.addArrangedSubview(caption("Size"))
        row.addArrangedSubview(slider(1, limit, Float(s.style.width)) { [weak self] value in
            self?.onChange?({ $0.style.width = CGFloat(value) })
        })
        if s.tool == .laser {
            row.addArrangedSubview(caption("Stays"))
            let label = caption(OptionsBar.seconds(s.laserHold))
            label.textColor = Theme.ink
            holdLabel = label
            row.addArrangedSubview(slider(1, 10, Float(s.laserHold)) { [weak self] value in
                let hold = (Double(value) * 2).rounded() / 2
                self?.holdLabel?.text = OptionsBar.seconds(hold)
                self?.onChange?({ $0.laserHold = hold })
            })
            row.addArrangedSubview(label)
        }
        if s.tool == .eraser { row.addArrangedSubview(caption("Removes the whole stroke you touch.")) }
    }

    private static let knob = UIGraphicsImageRenderer(size: CGSize(width: 22, height: 22)).image { context in
        let c = context.cgContext
        c.setFillColor(UIColor(hex: "#17181C").cgColor)
        c.fillEllipse(in: CGRect(x: 0, y: 0, width: 22, height: 22))
        c.setFillColor(UIColor.white.cgColor)
        c.fillEllipse(in: CGRect(x: 1, y: 1, width: 20, height: 20))
        c.setFillColor(UIColor(hex: "#17181C").cgColor)
        c.fillEllipse(in: CGRect(x: 6, y: 6, width: 10, height: 10))
    }

    private static func seconds(_ value: Double) -> String { String(format: "%.1f s", value) }

    private func caption(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = Theme.font(14)
        label.textColor = Theme.muted
        return label
    }

    private func segments(_ titles: [String], _ selected: Int, _ change: @escaping (Int) -> Void) -> UISegmentedControl {
        let control = UISegmentedControl(items: titles)
        control.selectedSegmentIndex = selected
        control.backgroundColor = Theme.soft
        control.setTitleTextAttributes([.font: Theme.font(14), .foregroundColor: Theme.muted], for: .normal)
        control.setTitleTextAttributes([.font: Theme.font(14), .foregroundColor: Theme.ink], for: .selected)
        control.addAction(UIAction { [weak control] _ in
            if let index = control?.selectedSegmentIndex { change(index) }
        }, for: .valueChanged)
        return control
    }

    private func slider(_ low: Float, _ high: Float, _ value: Float, _ change: @escaping (Float) -> Void) -> UISlider {
        let slider = UISlider()
        slider.minimumValue = low
        slider.maximumValue = high
        slider.value = value
        slider.minimumTrackTintColor = Theme.ink
        slider.maximumTrackTintColor = Theme.line
        slider.setThumbImage(OptionsBar.knob, for: .normal)
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.widthAnchor.constraint(equalToConstant: 120).isActive = true
        slider.addAction(UIAction { [weak slider] _ in
            if let value = slider?.value { change(value) }
        }, for: .valueChanged)
        return slider
    }

    private func swatch(_ color: String, selected: Bool, neon: Bool) -> UIButton {
        let button = UIButton(type: .custom)
        button.accessibilityLabel = "Colour " + color
        button.accessibilityTraits = selected ? [.button, .selected] : .button
        let fill = UIColor(hex: color)
        let ring = traitCollection.userInterfaceStyle == .dark ? UIColor.white : UIColor(hex: "#17181C")
        let circle = UIGraphicsImageRenderer(size: CGSize(width: 34, height: 34)).image { context in
            let c = context.cgContext
            if selected {
                c.setStrokeColor(ring.cgColor)
                c.setLineWidth(2)
                c.strokeEllipse(in: CGRect(x: 2, y: 2, width: 30, height: 30))
            }
            c.setFillColor(fill.cgColor)
            c.fillEllipse(in: CGRect(x: 7, y: 7, width: 20, height: 20))
            c.setStrokeColor(ring.withAlphaComponent(0.25).cgColor)
            c.setLineWidth(1)
            c.strokeEllipse(in: CGRect(x: 7.5, y: 7.5, width: 19, height: 19))
            if neon {
                c.setFillColor(UIColor.white.cgColor)
                c.fillEllipse(in: CGRect(x: 12, y: 12, width: 10, height: 10))
            }
        }
        button.setImage(circle, for: .normal)
        button.addAction(UIAction { [weak self] _ in self?.onChange?({ $0.style.color = color }) }, for: .touchUpInside)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: 38).isActive = true
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return button
    }
}
