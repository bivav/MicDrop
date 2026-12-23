# Dictation Keyboard Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A personal iPhone keyboard that records speech inside the keyboard, sends it to OpenAI to transcribe and clean up, and inserts a natural chat-style message at the cursor.

**Architecture:** One XcodeGen-generated Xcode project with three parts:
- A small SwiftUI **app**, used only for setup and History.
- A **keyboard extension**, a SwiftUI view inside `UIInputViewController` that records through a hidden `WKWebView`.
- A local Swift package, **`DictationCore`**, holding all logic that can be tested: the Keychain, the OpenAI client, the pipeline, History, and the typing rules.

The app and keyboard share data through an App Group and a Keychain access group. There's no backend.

**Tech Stack:** Swift 6, SwiftUI, iOS 26+, WebKit (`getUserMedia` + `MediaRecorder`), Security.framework, URLSession, Swift Testing, XcodeGen.

**Spec:** `docs/superpowers/specs/2026-12-18-dictation-keyboard-design.md`

## Global Constraints

- **Never a jump to the app during dictation.** No URL-scheme recording path, ever. If in-keyboard recording fails, look for another in-keyboard technique and report to the user.
- **No git commits.** The user's global rule says to leave all changes uncommitted (this folder isn't a git repo anyway). Tasks end with "leave uncommitted", not a commit.
- Deployment target iOS 26.0, Swift 6 language mode, strict concurrency on.
- Bundle IDs: app `com.bivav.dictation`, keyboard `com.bivav.dictation.keyboard`. (Now set by `MICDROP_ID` in `Local.xcconfig`, as are the groups below.)
- App Group: `group.com.bivav.dictation`. Keychain access group: `$(AppIdentifierPrefix)com.bivav.dictation.shared`.
- The API key lives **only** in the Keychain:
  - `kSecClassGenericPassword`, service `com.bivav.dictation`, account `openai-api-key`
  - `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, `kSecAttrSynchronizable = false`
  - Never in UserDefaults, App Group files, source, plist, logs, or the web view.
  - Requests go only to `https://api.openai.com`.
- No custom encryption layer on top of the Keychain (design decision).
- No third-party SDKs at runtime. XcodeGen is a dev-time tool only.
- Timeouts: transcription 15 s, cleanup 8 s. If cleanup fails or times out, insert the raw transcript.
- Max recording length 120 s by default. The setting is stored in the App Group, in `UserDefaults(suiteName:)`.
- History is capped at 200 entries **or** 30 days, whichever drops more.
- Cleanup requests send `reasoning_effort: "none"`, `verbosity: "low"`, `store: false`, `max_completion_tokens: 400` (no `temperature`/`top_p`/`stop`/`max_tokens`). (changed 2026-12-18: 4o transcribe models deprecated, shut down 2027-02-26)
- Default models: transcription `gpt-transcribe` (`response_format=json`), cleanup `gpt-6-luna`. (changed 2026-12-18: 4o transcribe models deprecated, shut down 2027-02-26)
- Keyboard memory budget: stay under about 40 MB while recording 2 minutes.
- Onboarding privacy line, exact copy: "Your audio and text are sent to OpenAI to process."
- `RequestsOpenAccess = true` in the keyboard's `NSExtensionAttributes`.

## Review Focus

1. **Silence or an empty transcript:** a tap-tap with no speech, or a transcript that's blank or whitespace only, inserts nothing and does not call cleanup. → test in Task 3.
2. **A question or instruction in the dictation** ("what time is it", "tell him I'm late") gets cleaned, not answered. The transcript is always sent inside `<transcript>` tags, never bare. → test in Task 3, plus a manual check in Task 8.
3. **No network, or airplane mode:** transcription fails, the audio file is kept, the record is `transcribeFailed`, and it can be retried from History. → test in Task 4.
4. **Revoked or invalid key (HTTP 401):** surfaces as `.invalidAPIKey` with the chip text "OpenAI key rejected — update it in the app", not a generic error. → test in Task 3.
5. **Insert position:**
   - After a letter: a leading space is added.
   - After a space, a newline, or at the start of the field: no space.
   - After `(` or `"`: no space.
   → tests in Task 5.

---

### Task 1: Project scaffold, hidden web view recorder, and spike checkpoint

The make-or-break task. It needs full Xcode installed (`xcode-select -p` must print `/Applications/Xcode.app/...`), an iPhone running iOS 26.x connected, and the user's Apple ID signed in to Xcode. Tasks 2–5 need only the Swift toolchain, so they can run before this one if Xcode isn't ready yet.

**Files:**
- Create: `DictationKeyboard/project.yml` (XcodeGen)
- Create: `DictationKeyboard/App/DictationApp.swift`, `App/Info.plist`, `App/App.entitlements`
- Create: `DictationKeyboard/Keyboard/KeyboardViewController.swift`, `Keyboard/Info.plist`, `Keyboard/Keyboard.entitlements`
- Create: `DictationKeyboard/Keyboard/Recording/WebAudioRecorder.swift`
- Create: `DictationKeyboard/Keyboard/Recording/recorder.html`
- Create: `DictationKeyboard/Core/Package.swift` (empty `DictationCore` library + test target; filled in by Tasks 2–5)

**Interfaces:**
- Produces:
  ```swift
  @MainActor final class WebAudioRecorder: NSObject {
      init(hostView: UIView)                 // adds the 1×1 web view (alpha 0.01) to hostView
      var onLevel: ((Float) -> Void)?        // 0...1, about 10 Hz
      var onChunk: ((Data) -> Void)?         // about every 1 s (MediaRecorder timeslice 1000)
      private(set) var mimeType: String?     // set at start: "audio/mp4" preferred, else "audio/webm"
      func prepare() async                   // loads recorder.html; call when the keyboard appears
      func start() async throws              // throws RecorderError.micUnavailable(String) on getUserMedia failure
      func stop() async throws -> TimeInterval  // flushes the last chunk, returns duration
  }
  enum RecorderError: Error { case micUnavailable(String), notPrepared }
  ```
- JS ↔ Swift messages (handler name `rec`): `{type:"level",v}`, `{type:"chunk",b64}`, `{type:"started",mime}`, `{type:"stopped",ms}`, `{type:"error",msg}`. Swift calls `window.recStart()` and `window.recStop()` through `callAsyncJavaScript`.

- [ ] **Step 1: Install the tool and write `project.yml`.**
  - Run `brew install xcodegen`.
  - `project.yml` defines the app target (`DictationApp`, type application) and the keyboard (`DictationKeyboard`, type app-extension, embedded in the app). Both depend on the local package `Core`, product `DictationCore`.
  - Both targets get these entitlements:
    - `com.apple.security.application-groups: [group.com.bivav.dictation]`
    - `keychain-access-groups: [$(AppIdentifierPrefix)com.bivav.dictation.shared]`
  - The keyboard's `NSExtension` uses `NSExtensionPointIdentifier = com.apple.keyboard-service` and `NSExtensionPrincipalClass = $(PRODUCT_MODULE_NAME).KeyboardViewController`.
  - Its attributes are `RequestsOpenAccess = true`, `PrimaryLanguage = en-US`, `IsASCIICapable = true`.
  - The app's Info.plist sets `NSMicrophoneUsageDescription`: "Dictation needs the microphone to hear what you say."
  - The keyboard's Info.plist gets the same key, because WebKit may check it in the extension process.
  - `DEVELOPMENT_TEAM` is read from `DictationKeyboard/Local.xcconfig`, which isn't checked in. The user fills in their Team ID there.
- [ ] **Step 2: Write `recorder.html`.**
  - The page contains inline JS only, with no remote resources, and sets `Content-Security-Policy: default-src 'none'; script-src 'unsafe-inline'`.
  - `recStart()` calls `getUserMedia({audio:{channelCount:1,echoCancellation:true,noiseSuppression:true}})` and picks a MIME type with `MediaRecorder.isTypeSupported` in this order: `audio/mp4`, `audio/webm;codecs=opus`.
  - It starts with `start(1000)` and posts each `dataavailable` as base64.
  - It posts the RMS level from an `AnalyserNode` every 100 ms.
  - `recStop()` stops, waits for the final chunk, stops all tracks, and posts `stopped`.
- [ ] **Step 3: Implement `WebAudioRecorder`.**
  - Set up the `WKWebViewConfiguration`:
    - `allowsInlineMediaPlayback = true`
    - `mediaTypesRequiringUserActionForPlayback = []`
    - a `WKUserContentController` with the handler `rec`
  - Set `WKUIDelegate` with `webView(_:requestMediaCapturePermissionFor:initiatedByFrame:type:decisionHandler:)` → `.grant`.
  - Load the page with `loadFileURL` from the extension bundle.
  - The web view is never given the API key, and it has no network: CSP plus local file only.
- [ ] **Step 4: Write a spike keyboard UI.**
  - The `KeyboardViewController` shows one "Record 5s" button and a label.
  - On tap: `start()`, wait 5 s, then `stop()`. Show the total chunk byte count, the mime type, and the duration.
  - The app shows one "Allow microphone" button that calls `AVAudioApplication.requestRecordPermission`.
- [ ] **Step 5: Build and install.**
  - Run `cd DictationKeyboard && xcodegen && xcodebuild -scheme DictationApp -destination 'platform=iOS,name=<iPhone>' -allowProvisioningUpdates build`.
  - Install with Xcode Run (or `xcrun devicectl device install app`).
  - Expected: BUILD SUCCEEDED, and the app launches on the phone.
- [ ] **Step 6: Manual spike check against the pass bar (spec "Decisions from review").**
  - On the phone: open the app → Allow microphone. Then Settings → Keyboards → add the keyboard → Allow Full Access. In Notes, switch to the keyboard and tap Record 5s three times.
  - **Pass** means all of:
    - (a) It records from the native button tap.
    - (b) No prompt after the first one.
    - (c) Repeat with a 120 s recording: the keyboard is not killed, and memory stays under 40 MB (Xcode → Debug Navigator, attached to the keyboard process).
    - (d) Write the chunks to a temp file. A `curl` call to `/v1/audio/transcriptions`, done by the user with their key, returns text.
- [ ] **Step 7: If (a) or (b) fails:**
  - Change the button so the web view itself is the tap target: a transparent full-size `WKWebView` over the mic button, with the HTML button calling `recStart()` on `click`. Repeat Step 6.
  - If it still fails, **stop and report to the user** what you saw. Don't build an app-jump path.
- [ ] **Step 8: Leave uncommitted.** Record the spike results (pass or fail per item, mime type, memory peak) in `docs/superpowers/plans/spike-results.md`.

---

### Task 2: Secret storage (`KeychainStore`)

**Files:**
- Create: `DictationKeyboard/Core/Sources/DictationCore/Secrets/KeychainStore.swift`
- Create: `DictationKeyboard/Core/Sources/DictationCore/Secrets/APIKeyFormat.swift`
- Test: `DictationKeyboard/Core/Tests/DictationCoreTests/KeychainStoreTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public protocol SecretStore: Sendable {
      func read() throws -> String?
      func write(_ value: String) throws      // add or update
      func delete() throws                    // no error if absent
  }
  public struct KeychainStore: SecretStore {
      public init(service: String = "com.bivav.dictation", account: String = "openai-api-key", accessGroup: String?)
      public static func shared() -> KeychainStore  // reads accessGroup from Info.plist key "KeychainAccessGroup" (set from $(AppIdentifierPrefix)…)
  }
  public enum KeychainError: Error, Equatable { case unexpectedStatus(OSStatus) }
  public enum APIKeyFormat {
      public static func normalized(_ input: String) -> String?   // trims whitespace/newlines; nil unless it starts with "sk-" and is ≥ 20 chars
      public static func masked(_ key: String) -> String          // "sk-…" + last 4
  }
  ```

- [ ] **Step 1: Write the failing tests.** These run on macOS with `accessGroup: nil`, and each test uses a unique `service`.
  - `writeThenReadReturnsValue`: `write("sk-test-1234567890abcdef")` → `read() == "sk-test-1234567890abcdef"`
  - `writeTwiceUpdates`: the second write wins, and there's no `errSecDuplicateItem`.
  - `deleteThenReadIsNil`, and `deleteWhenAbsentDoesNotThrow`.
  - `itemIsThisDeviceOnlyAndNotSynchronizable`: query the item with `kSecReturnAttributes`, then assert `kSecAttrAccessible == kSecAttrAccessibleWhenUnlockedThisDeviceOnly` and `kSecAttrSynchronizable` is false or absent.
  - `normalizedTrimsAndValidates`: `" sk-abcdefghijklmnopqrst\n"` → `"sk-abcdefghijklmnopqrst"`, `"hello"` → nil, `"sk-short"` → nil.
  - `maskedShowsLastFour`: `masked("sk-proj-abcdefghWXYZ") == "sk-…WXYZ"`.
- [ ] **Step 2: Run the tests and confirm they fail.** `cd DictationKeyboard/Core && swift test --filter KeychainStoreTests`. Expected: they fail because `KeychainStore` isn't defined.
- [ ] **Step 3: Implement it** with the attributes from Global Constraints. `write` does `SecItemUpdate` first and falls back to `SecItemAdd` on `errSecItemNotFound`.
- [ ] **Step 4: Run the tests and confirm they pass.** Same command. Expected: all pass.
- [ ] **Step 5: Leave uncommitted.**

---

### Task 3: OpenAI client and cleanup prompt

**Files:**
- Create: `Core/Sources/DictationCore/OpenAI/OpenAIClient.swift`
- Create: `Core/Sources/DictationCore/OpenAI/CleanupPrompt.swift`
- Test: `Core/Tests/DictationCoreTests/OpenAIClientTests.swift`, `Core/Tests/DictationCoreTests/StubURLProtocol.swift`

**Interfaces:**
- Consumes: `SecretStore` (Task 2)
- Produces:
  ```swift
  public struct OpenAIClient: Sendable {
      public init(secrets: SecretStore, session: URLSession = .shared,
                  transcriptionModel: String = "gpt-4o-mini-transcribe", cleanupModel: String = "gpt-4o-mini",
                  baseURL: URL = URL(string: "https://api.openai.com/v1")!)
      public func transcribe(audioFile: URL, mimeType: String, timeout: TimeInterval = 15) async throws(DictationError) -> String
      public func cleanup(transcript: String, systemPrompt: String, timeout: TimeInterval = 8) async throws(DictationError) -> String
      public func validateKey() async throws(DictationError)   // GET /models, 200 = ok
  }
  public enum DictationError: Error, Equatable {
      case missingAPIKey, invalidAPIKey, network(String), timeout, server(Int), emptyResponse
      public var chipText: String
  }
  public enum CleanupPrompt {
      public static let `default`: String            // exact text from spec "Cleanup prompt"
      public static func userMessage(for transcript: String) -> String  // "<transcript>\n\(t)\n</transcript>"
  }
  ```
- `chipText` exact copy:

  | Error | Chip text |
  |---|---|
  | `.missingAPIKey` | "Add your OpenAI key in the app" |
  | `.invalidAPIKey` | "OpenAI key rejected — update it in the app" |
  | `.network` | "No connection — saved to History" |
  | `.timeout` | "OpenAI is slow — saved to History" |
  | `.server` | "OpenAI error — saved to History" |
  | `.emptyResponse` | "Didn't catch that" |

- [ ] **Step 1: Write the failing tests.** Use `StubURLProtocol`, which captures requests and returns canned responses.
  - `transcribeSendsMultipartWithModelAndFile`:
    - The request goes to `/v1/audio/transcriptions` with `Authorization: Bearer sk-…`.
    - The body contains `name="model"` with `gpt-4o-mini-transcribe`, `name="response_format"` with `text`, and `filename="audio.m4a"` for `audio/mp4` (`audio.webm` for webm).
    - Response `"hey so um yeah"` → returns `"hey so um yeah"`.
  - `cleanupSendsWrappedTranscriptAndStoreFalse`:
    - The JSON body has `store == false`, `temperature == 0.2`, `messages[0].role == "system"` with content equal to `CleanupPrompt.default`, and `messages[1].content == "<transcript>\nwhat time is it\n</transcript>"`.
    - Returns `choices[0].message.content` trimmed.
  - `status401MapsToInvalidAPIKey` (both calls).
  - `missingKeyThrowsWithoutNetworkCall`: `read()` returns nil → `.missingAPIKey`, and the stub saw 0 requests.
  - `urlErrorNotConnectedMapsToNetwork`, `timedOutMapsToTimeout`, `status500MapsToServer500`.
  - `blankTranscriptionReturnsEmptyString`: `"  \n"` → `""`.
  - `chipTextForInvalidKey == "OpenAI key rejected — update it in the app"`.
- [ ] **Step 2: Run the tests and confirm they fail.** `swift test --filter OpenAIClientTests`. Expected: they fail because the types aren't defined.
- [ ] **Step 3: Implement it.** Build the multipart body by hand. Set the timeout per request (`URLRequest.timeoutInterval`). Read the key with `secrets.read()` right before building each request, and never store it in a property. Use Chat Completions JSON via `Codable`.
- [ ] **Step 4: Run the tests and confirm they pass.** Expected: all pass.
- [ ] **Step 5: Leave uncommitted.**

---

### Task 4: History store and dictation pipeline

**Files:**
- Create: `Core/Sources/DictationCore/History/DictationRecord.swift`, `History/HistoryStore.swift`
- Create: `Core/Sources/DictationCore/Pipeline/DictationPipeline.swift`, `Pipeline/Settings.swift`
- Test: `Core/Tests/DictationCoreTests/HistoryStoreTests.swift`, `DictationPipelineTests.swift`

**Interfaces:**
- Consumes: `OpenAIClient`, `DictationError`, `CleanupPrompt` (Task 3)
- Produces:
  ```swift
  public struct DictationRecord: Codable, Identifiable, Equatable, Sendable {
      public enum Status: String, Codable, Sendable { case recording, pending, transcribeFailed, rawOnly, done, empty }
      public let id: UUID; public let createdAt: Date
      public var duration: TimeInterval; public var raw: String?; public var cleaned: String?
      public var status: Status; public var rawMode: Bool; public var mimeType: String; public var lastError: String?
  }
  public final class HistoryStore: @unchecked Sendable {   // serial-queue protected
      public init(directory: URL)                          // <AppGroup>/History; creates "audio/" inside
      public static func shared() -> HistoryStore          // App Group container
      public func begin(mimeType: String, rawMode: Bool) throws -> DictationRecord   // status .recording, creates empty audio file
      public func appendAudio(_ data: Data, to id: UUID) throws
      public func audioURL(for id: UUID) -> URL
      public func update(_ record: DictationRecord) throws
      public func all() -> [DictationRecord]                // newest first
      public func recoverable(now: Date) -> [DictationRecord]   // .recording older than 10 s → treated as .pending, plus .pending
      public func prune(now: Date) throws                   // keep ≤200 and ≤30 days; deletes audio of removed entries
      public func deleteAudio(for id: UUID) throws
  }
  public struct AppSettings: Sendable {                    // UserDefaults(suiteName: "group.com.bivav.dictation")
      public var cleanupPrompt: String     // default CleanupPrompt.default
      public var maxRecordingSeconds: Int  // default 120
  }
  public enum PipelineOutcome: Equatable, Sendable { case insert(String), nothing, failed(DictationError) }
  public struct DictationPipeline: Sendable {
      public init(client: OpenAIClient, history: HistoryStore, settings: AppSettings)
      public func process(_ id: UUID) async -> PipelineOutcome
  }
  ```
- Rules for `process`:
  1. Mark the record `pending`.
  2. Transcribe. On error, set `transcribeFailed` and `lastError`, keep the audio, and return `.failed`.
  3. If the transcript is blank, set `empty`, delete the audio, and return `.nothing`.
  4. If `rawMode`, set `done` with `cleaned = raw`.
  5. Otherwise clean up. On error, set `rawOnly`, keep the audio (so cleanup can be retried from History), insert raw, and still return `.insert(raw)`. An empty cleanup result is treated the same as an error.
  6. On success, set `done`, delete the audio, and return `.insert(cleaned)`.

- [ ] **Step 1: Write the failing History tests.** Use a temp directory.
  - `beginCreatesRecordingRecordAndAudioFile`
  - `appendAudioConcatenates`: append 3 chunks → the file bytes equal their concatenation.
  - `allIsNewestFirst`
  - `recoverableIncludesStaleRecordingAndPending`: `.recording` created 11 s before `now` is included, created 2 s before is not, and `.pending` is included.
  - `prunesTo200`: 205 records → 200 remain, the oldest 5 are gone, and their audio is deleted.
  - `prunesOlderThan30Days`
  - `survivesReinit`: a new `HistoryStore` on the same directory returns the same records.
- [ ] **Step 2: Write the failing pipeline tests** with `StubURLProtocol` from Task 3.
  - `happyPathInsertsCleanedAndDeletesAudio`
  - `blankTranscriptReturnsNothingAndMakesNoCleanupCall`: the stub saw exactly 1 request.
  - `transcribeNetworkFailureKeepsAudioAndMarksFailed`: outcome `.failed(.network(_))`, status `.transcribeFailed`, and the audio file still exists.
  - `cleanupFailureInsertsRawAndMarksRawOnly`: cleanup returns 500 → `.insert("hey so um yeah")`, status `.rawOnly`, and the audio file still exists.
  - `rawModeSkipsCleanup`: 1 request, `cleaned == raw`.
  - `usesCustomPromptFromSettings`: the system message equals the settings prompt.
- [ ] **Step 3: Run the tests and confirm they fail.** `swift test --filter "HistoryStoreTests|DictationPipelineTests"`. Expected: they fail because the types aren't defined.
- [ ] **Step 4: Implement it.** Store records in a single `records.json`, written atomically. Audio goes in `audio/<uuid>.bin`.
- [ ] **Step 5: Run the tests and confirm they pass.** Run `swift test`. Expected: the whole package passes.
- [ ] **Step 6: Leave uncommitted.**

---

### Task 5: Typing rules (pure logic)

**Files:**
- Create: `Core/Sources/DictationCore/Typing/TypingRules.swift`
- Test: `Core/Tests/DictationCoreTests/TypingRulesTests.swift`

**Interfaces:**
- Produces:
  ```swift
  public enum ShiftState: Sendable { case off, once, locked }
  public enum TypingRules {
      public static func textToInsert(dictated: String, before: String?) -> String   // leading-space rule
      public static func shouldAutoCapitalize(before: String?) -> Bool               // nil/""/ends with ". " "! " "? " or "\n"
      public static func doubleSpaceReplacement(before: String?) -> Bool            // before ends with a letter/digit + " " → delete 1, insert ". "
      public static func nextShift(after tap: ShiftState, doubleTap: Bool) -> ShiftState  // off→once, once→off, doubleTap→locked, locked→off
      public static func shiftAfterCharacter(_ s: ShiftState) -> ShiftState        // once→off, locked stays
  }
  ```

- [ ] **Step 1: Write the failing tests.**
  - `textToInsert`:
    - `("Sounds good", "ok")` → `" Sounds good"`
    - `("Sounds good", "ok ")` → `"Sounds good"`
    - `(_, nil)` → no space
    - `(_, "")` → no space
    - `(_, "line\n")` → no space
    - `(_, "(")` → no space
    - `(_, "\"")` → no space
    - `("", "ok")` → `""`
  - `shouldAutoCapitalize`: true for `nil`, `"Hi. "`, `"Wow! "`, `"Really? "`, `"x\n"`. False for `"hi "` and `"Hi."` (no space yet).
  - `doubleSpaceReplacement`: true for `"hello "`, false for `"hello. "`, `" "` and `nil`.
  - Shift transitions as listed above.
- [ ] **Step 2: Run the tests and confirm they fail.** `swift test --filter TypingRulesTests`. Expected: they fail because `TypingRules` isn't defined.
- [ ] **Step 3: Implement it.**
- [ ] **Step 4: Run the tests and confirm they pass.** Expected: they pass.
- [ ] **Step 5: Leave uncommitted.**

---

### Task 6: Main app (setup, key, History, settings)

**Files:**
- Modify: `App/DictationApp.swift`
- Create: `App/Views/OnboardingView.swift`, `App/Views/APIKeyView.swift`, `App/Views/HistoryView.swift`, `App/Views/SettingsView.swift`
- Create: `App/SetupStatus.swift`

**Interfaces:**
- Consumes: `KeychainStore`, `APIKeyFormat`, `OpenAIClient.validateKey`, `HistoryStore`, `DictationPipeline`, `AppSettings`
- Produces: the App Group file `<AppGroup>/status.json` = `{"micGranted": Bool}`, written whenever the app becomes active (the keyboard reads it for its "Finish setup" chip). Full Access is detected in the keyboard via `hasFullAccess`. Whether the keyboard is enabled is detected in the app by checking `UITextInputMode.activeInputModes` for the bundle ID.

- [ ] **Step 1: Root `TabView`.** Tabs are Setup, History, Settings.
- [ ] **Step 2: `OnboardingView`.** A checklist that updates when the app becomes active:
  1. "Add keyboard" (button → `UIApplication.openSettingsURLString`)
  2. "Allow Full Access" (marked done once the keyboard has written `fullAccess: true` to `status.json`; the keyboard adds that field)
  3. "Allow microphone" (`AVAudioApplication.requestRecordPermission`)
  4. "Add OpenAI key"
  - Below the checklist: the privacy line copied exactly from Global Constraints, and a tip to set a monthly spend limit on a dedicated OpenAI project key.
- [ ] **Step 3: `APIKeyView`.**
  - A `SecureField`. Save runs `APIKeyFormat.normalized`. If that returns nil, show "That doesn't look like an OpenAI key". Otherwise `KeychainStore.shared().write`, then `validateKey()`, and show ✓ or the error's `chipText`.
  - Once saved, show only `masked(key)` with Replace and Delete buttons.
  - Clear the field's `@State` after saving.
  - Add a privacy overlay: blur the window content when `scenePhase != .active`.
- [ ] **Step 4: `HistoryView`.**
  - The list comes from `HistoryStore.shared().all()`. Each row shows the cleaned text (or raw, or the status), the time and the duration.
  - The detail view shows raw and cleaned text with copy buttons. "Retry" appears for `.transcribeFailed`, `.pending` or `.rawOnly` and calls `pipeline.process(id)`. Its result goes to History only.
  - When the app becomes active, call `prune(now:)`, then process every `recoverable(now:)` record.
- [ ] **Step 5: `SettingsView`.** A `TextEditor` for the cleanup prompt with "Reset to default", and a picker for max recording length (30/60/120/300 s).
- [ ] **Step 6: Build and check by hand.**
  - Run `xcodegen && xcodebuild … build`. Expected: BUILD SUCCEEDED.
  - On the device:
    - Enter a key → it shows the masked key and ✓.
    - Kill and relaunch the app → it still shows the masked key.
    - Delete it → the checklist item unchecks.
    - App switcher → the content is blurred.
- [ ] **Step 7: Leave uncommitted.**

---

### Task 7: Keyboard (typing layout, mic flow, insertion, recovery)

**Files:**
- Modify: `Keyboard/KeyboardViewController.swift` (replaces the spike UI)
- Create: `Keyboard/Views/KeyboardView.swift`, `Keyboard/Views/KeyView.swift`, `Keyboard/Views/MicStripView.swift`
- Create: `Keyboard/Layouts.swift` (letters, symbols page 1, symbols page 2)
- Create: `Keyboard/KeyboardModel.swift` (`@Observable` state)

**Interfaces:**
- Consumes: `WebAudioRecorder` (Task 1), `TypingRules` (Task 5), `HistoryStore`, `DictationPipeline`, `AppSettings`, `DictationError.chipText`
- Produces:
  ```swift
  @MainActor @Observable final class KeyboardModel {
      enum MicState: Equatable { case idle, needsSetup(String), recording(seconds: Int, level: Float, raw: Bool), processing, error(String) }
      var mic: MicState; var shift: ShiftState; var page: Int   // 0 letters, 1 symbols, 2 more symbols
      func tapMic(); func longPressMic()                       // longPress → raw recording
      func type(_ s: String); func backspace(); func deleteWord(); func space(); func returnKey()
  }
  ```

- [ ] **Step 1: Layout.**
  - The letters page has the 3 QWERTY rows plus a bottom row: `123`, globe, space, return.
  - Show the globe only when `needsInputModeSwitchKey` is true. Wire it with `handleInputModeList(from:with:)`.
  - The return label follows `textDocumentProxy.returnKeyType`. Colors follow `keyboardAppearance` / `colorScheme`.
  - The top strip is `MicStripView`: status text and level bars on the left, the mic on the right.
- [ ] **Step 2: Typing behavior** through `TypingRules`:
  - autocap on appear and after each insert
  - double-space period
  - shift once/locked (double-tap within 0.3 s)
  - backspace: repeats after holding 0.4 s at 0.08 s intervals, switching to `deleteWord` after 1.5 s
  - a key popup on press
  - `UIImpactFeedbackGenerator(.light)` only if `hasFullAccess`
- [ ] **Step 3: Setup gate.** On `viewWillAppear`, `needsSetup` is set if any of these hold:
  - `!hasFullAccess` → "Turn on Full Access in Settings"
  - `KeychainStore.shared().read() == nil` → "Add your OpenAI key in the app"
  - `status.json.micGranted == false` → "Allow microphone in the app"
  - Also write `fullAccess: true` to `status.json` when you can.
  - In this state the mic is disabled, and the chip only shows text. It never opens the app.
- [ ] **Step 4: Mic flow.**
  - `tapMic` while idle:
    1. `history.begin`.
    2. `recorder.onChunk` → `history.appendAudio`.
    3. `recorder.start()`.
    4. Start a 1 s timer that drives `recording(seconds:)` and auto-stops at `maxRecordingSeconds`.
  - `tapMic` while recording:
    1. `stop()`.
    2. Set `processing`.
    3. `pipeline.process(id)`.
    4. On `.insert(t)`: `textDocumentProxy.insertText(TypingRules.textToInsert(dictated: t, before: documentContextBeforeInput))`, then idle.
    5. On `.nothing`: show "Didn't catch that" for 2 s.
    6. On `.failed(e)`: show `e.chipText` for 3 s.
  - If `start()` throws, show "Mic unavailable — check Full Access & mic permission", and the record is deleted.
  - Prewarm: call `recorder.prepare()` and a `HEAD https://api.openai.com/v1/models` in `viewDidAppear`.
- [ ] **Step 5: Dismiss and recovery.**
  - `viewWillDisappear` while recording → `stop()` and run `process` in a `Task`. Insert only if the same controller instance is still visible when it finishes. Otherwise the record just stays in History.
  - `viewWillAppear` → process every `recoverable(now:)` record into History, without inserting.
- [ ] **Step 6: Build, install, and check by hand.**
  - Run `xcodegen && xcodebuild … build`. Expected: BUILD SUCCEEDED.
  - In Notes:
    - Type "hello" → it starts with "Hello".
    - Double space → "Hello. ".
    - Hold delete → it repeats, then deletes words.
    - Globe → switches keyboards.
    - Dictate "um so yeah I'll I'll be there at like 6 no 7" → about "So yeah, I'll be there at 7." with a leading space if needed.
    - Long-press the mic → raw text.
    - Airplane mode → "No connection — saved to History", and Retry in the app works.
    - Hide the keyboard mid-recording → the entry shows in History after reopening.
- [ ] **Step 7: Leave uncommitted.**

---

### Task 8: End-to-end on device and prompt tuning

**Files:**
- Create: `docs/superpowers/plans/prompt-eval.md` (samples and results)
- Modify (only if tuning needs it): `Core/Sources/DictationCore/OpenAI/CleanupPrompt.swift`, plus its test expectation

- [ ] **Step 1: Test the full flow in iMessage, WhatsApp and Slack.** Check that insertion, spacing and return-key labels are correct in each.
- [ ] **Step 2: Run the 12 samples** and record the output for each in `prompt-eval.md`:
  - 4 rambling statements
  - 2 self-corrections
  - 2 questions ("what time does it start", which must stay a question, not get answered)
  - 1 instruction ("tell him I'm running late", which must stay as is)
  - 1 mixed-language
  - 1 spoken punctuation ("new line", "question mark")
  - 1 silence
- [ ] **Step 3: Pass bar.**
  - Every sample keeps its meaning.
  - None is answered or acted on.
  - None turns formal or gains a greeting or sign-off.
  - Silence inserts nothing.
  - Timing: about 3 s or less from stop to text for a 15 s clip, on Wi-Fi.
  - If any sample fails, adjust `CleanupPrompt.default` and re-run the samples that failed.
- [ ] **Step 4: Confirm the secret handling.**
  - `grep -rn "sk-" DictationKeyboard --include=*.swift` finds only tests with the fake key.
  - The device console (Console.app, filtered to the bundle IDs) never shows the key.
- [ ] **Step 5: Leave uncommitted.** Tell the user it's ready.
