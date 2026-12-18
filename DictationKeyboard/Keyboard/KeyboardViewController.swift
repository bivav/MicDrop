import UIKit

/// Spike keyboard: one "Record 5s" button that exercises WebAudioRecorder end to end.
final class KeyboardViewController: UIInputViewController {
    private var recorder: WebAudioRecorder?
    private var chunkBytes = 0
    private var chunkCount = 0

    private let recordButton = UIButton(configuration: .filled())
    private let statusLabel = UILabel()
    private let globeButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()

        recordButton.configuration?.title = "Record 5s"
        recordButton.addTarget(self, action: #selector(recordTapped), for: .touchUpInside)

        statusLabel.text = "Ready"
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.font = .preferredFont(forTextStyle: .footnote)

        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let stack = UIStackView(arrangedSubviews: [recordButton, statusLabel])
        stack.axis = .vertical
        stack.spacing = 8
        stack.alignment = .center

        for v in [stack, globeButton] as [UIView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        NSLayoutConstraint.activate([
            view.heightAnchor.constraint(equalToConstant: 220),
            stack.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            stack.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -16),
            globeButton.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 12),
            globeButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -12),
        ])

        let recorder = WebAudioRecorder(hostView: view)
        recorder.onChunk = { [weak self] data in
            self?.chunkBytes += data.count
            self?.chunkCount += 1
        }
        self.recorder = recorder
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        Task { await recorder?.prepare() }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        globeButton.isHidden = !needsInputModeSwitchKey
    }

    @objc private func recordTapped() {
        guard let recorder else { return }
        recordButton.isEnabled = false
        chunkBytes = 0
        chunkCount = 0
        statusLabel.text = "Recording…"
        Task {
            defer { recordButton.isEnabled = true }
            do {
                await recorder.prepare()
                try await recorder.start()
                try await Task.sleep(for: .seconds(5))
                let duration = try await recorder.stop()
                statusLabel.text = String(
                    format: "%d bytes in %d chunks\n%@ · %.2f s",
                    chunkBytes, chunkCount, recorder.mimeType ?? "?", duration
                )
            } catch {
                statusLabel.text = "Error: \(error)"
            }
        }
    }
}
