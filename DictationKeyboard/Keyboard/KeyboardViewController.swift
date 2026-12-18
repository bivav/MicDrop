import UIKit
import AVFAudio

/// Spike keyboard: one "Record 5s" button that exercises WebAudioRecorder end to end.
final class KeyboardViewController: UIInputViewController {
    private var recorder: WebAudioRecorder?
    private var chunkBytes = 0
    private var chunkCount = 0

    private let recordButton = UIButton(configuration: .filled())
    private let diagButton = UIButton(configuration: .gray())
    private let longButton = UIButton(configuration: .tinted())
    private var audio = Data()
    private var peakFootprintMB = 0.0
    private let statusLabel = UILabel()
    private let globeButton = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()

        recordButton.configuration?.title = "Record 5s"
        recordButton.addTarget(self, action: #selector(recordTapped), for: .touchUpInside)

        longButton.configuration?.title = "Record 2 min"
        longButton.addTarget(self, action: #selector(longTapped), for: .touchUpInside)
        diagButton.configuration?.title = "Diagnose"
        diagButton.addTarget(self, action: #selector(diagTapped), for: .touchUpInside)

        statusLabel.text = "Ready"
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.font = .preferredFont(forTextStyle: .caption2)

        globeButton.setImage(UIImage(systemName: "globe"), for: .normal)
        globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        let stack = UIStackView(arrangedSubviews: [recordButton, longButton, diagButton, statusLabel])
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
            guard let self else { return }
            self.chunkBytes += data.count
            self.chunkCount += 1
            self.audio.append(data)
            self.peakFootprintMB = max(self.peakFootprintMB, Self.footprintMB())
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

    @objc private func diagTapped() {
        guard let recorder else { return }
        statusLabel.text = "Diagnosing…"
        let permission: String
        switch AVAudioApplication.shared.recordPermission {
        case .granted: permission = "granted"
        case .denied: permission = "denied"
        case .undetermined: permission = "undetermined"
        @unknown default: permission = "unknown"
        }
        let native = "fullAccess=\(hasFullAccess) micPerm=\(permission)"
        Task {
            let web = await recorder.diagnose()
            statusLabel.text = native + "\n" + web
        }
    }

    @objc private func recordTapped() { record(seconds: 5) }
    @objc private func longTapped() { record(seconds: 120) }

    private func record(seconds: Int) {
        guard let recorder else { return }
        recordButton.isEnabled = false
        longButton.isEnabled = false
        chunkBytes = 0
        chunkCount = 0
        audio = Data()
        peakFootprintMB = Self.footprintMB()
        statusLabel.text = "Recording \(seconds) s…"
        Task {
            defer { recordButton.isEnabled = true; longButton.isEnabled = true }
            do {
                await recorder.prepare()
                try await recorder.start()
                try await Task.sleep(for: .seconds(seconds))
                let duration = try await recorder.stop()
                let saved = saveSpikeAudio()
                statusLabel.text = "\(chunkBytes) bytes in \(chunkCount) chunks\n"
                    + "\(recorder.mimeType ?? "?") · \(String(format: "%.2f", duration)) s\n"
                    + "peak memory \(String(format: "%.1f", peakFootprintMB)) MB · saved: \(saved)"
            } catch {
                statusLabel.text = "Error: \(error)"
            }
        }
    }

    /// Spike only: keep the last recording in the App Group so it can be pulled off the device and checked.
    private func saveSpikeAudio() -> String {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.bivav.dictation") else {
            return "no app group"
        }
        do {
            try audio.write(to: dir.appendingPathComponent("Library/Caches/spike-last.m4a"), options: .atomic)
            return "yes"
        } catch {
            return "failed (\(error.localizedDescription))"
        }
    }

    /// Current memory footprint of the keyboard process, the number iOS uses to kill extensions.
    private static func footprintMB() -> Double {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : -1
    }
}
