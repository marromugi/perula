import AVFoundation
import Kept
import Speech

/// Listens through the microphone and makes out the words. All of it is done on the iPhone, and no sound is kept.
actor Ear {
  nonisolated enum Trouble: Error { case notAllowed, unknownLanguage, noSound }

  private let engine = AVAudioEngine()
  private var analyzer: SpeechAnalyzer?
  private var sound: AsyncStream<AnalyzerInput>.Continuation?

  var hears: Bool { engine.isRunning }

  /// Returns once it listens. The first time in a language, iOS fetches what it needs for it.
  func listen() async throws -> AsyncThrowingStream<Spoken.Phrase, any Error> {
    guard await AVAudioApplication.requestRecordPermission() else { throw Trouble.notAllowed }
    guard let locale = await Self.locale() else { throw Trouble.unknownLanguage }
    let transcriber = DictationTranscriber(locale: locale, preset: .progressiveLongDictation)
    if let missing = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
      try await missing.downloadAndInstall()
    }
    guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
    else { throw Trouble.unknownLanguage }
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    self.analyzer = analyzer
    let (inputs, sound) = AsyncStream.makeStream(of: AnalyzerInput.self)
    self.sound = sound
    try await analyzer.start(inputSequence: inputs)
    // The person may have stopped while all this was made ready.
    try Task.checkCancellation()
    try open(for: format, into: sound)
    return AsyncThrowingStream { phrases in
      let reading = Task {
        do {
          for try await result in transcriber.results {
            phrases.yield(.init(String(result.text.characters), isSettled: result.isFinal))
          }
          phrases.finish()
        } catch { phrases.finish(throwing: error) }
      }
      phrases.onTermination = { _ in reading.cancel() }
    }
  }

  /// Hears no more, and makes out what was said until now.
  func finish() async {
    shut()
    do {
      try await analyzer?.finalizeAndFinishThroughEndOfInput()
    } catch {
      // The phrases end with the same error. This makes sure that they do end.
      await analyzer?.cancelAndFinishNow()
    }
  }

  /// Drops what was not made out yet.
  func close() async {
    shut()
    await analyzer?.cancelAndFinishNow()
    analyzer = nil
  }

  private func open(
    for format: AVAudioFormat, into sound: AsyncStream<AnalyzerInput>.Continuation
  ) throws {
    let session = AVAudioSession.sharedInstance()
    try session.setCategory(.record, mode: .measurement, options: .duckOthers)
    try session.setActive(true)
    let microphone = engine.inputNode
    let natural = microphone.outputFormat(forBus: 0)
    guard natural.sampleRate > 0, natural.channelCount > 0,
      let shaper = Shaper(from: natural, to: format)
    else {
      shut()
      throw Trouble.noSound
    }
    Self.tap(microphone, natural, shaper, into: sound)
    do {
      engine.prepare()
      try engine.start()
    } catch {
      shut()
      throw error
    }
  }
  /// Not of the actor, as the sound comes on a thread of its own.
  private nonisolated static func tap(
    _ microphone: AVAudioInputNode, _ format: AVAudioFormat, _ shaper: Shaper,
    into sound: AsyncStream<AnalyzerInput>.Continuation
  ) {
    microphone.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, _ in
      if let shaped = shaper.shape(buffer) { sound.yield(AnalyzerInput(buffer: shaped)) }
    }
  }
  private func shut() {
    guard let sound else { return }
    engine.stop()
    engine.inputNode.removeTap(onBus: 0)
    sound.finish()
    self.sound = nil
    // Fails only while something else still plays, which then goes on as it was.
    try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
  }

  private static func locale() async -> Locale? {
    if let locale = await DictationTranscriber.supportedLocale(equivalentTo: .current) {
      return locale
    }
    // Such as English in Japan, which has no voice of its own.
    let language = Locale.current.language.languageCode
    return await DictationTranscriber.supportedLocales.first {
      $0.language.languageCode == language
    }
  }
}

/// Turns the microphone's sound into the kind that is made out.
/// The tap calls it one buffer after another, so nothing in it is used from two threads at once.
nonisolated private final class Shaper: @unchecked Sendable {
  private let converter: AVAudioConverter
  private let format: AVAudioFormat

  init?(from natural: AVAudioFormat, to format: AVAudioFormat) {
    guard let converter = AVAudioConverter(from: natural, to: format) else { return nil }
    converter.primeMethod = .none
    (self.converter, self.format) = (converter, format)
  }

  func shape(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    let ratio = format.sampleRate / buffer.format.sampleRate
    let room = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 16
    guard let shaped = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: room) else { return nil }
    nonisolated(unsafe) var isGiven = false
    nonisolated(unsafe) let given = buffer
    let status = converter.convert(to: shaped, error: nil) { _, status in
      status.pointee = isGiven ? .noDataNow : .haveData
      defer { isGiven = true }
      return isGiven ? nil : given
    }
    return status == .error || shaped.frameLength == 0 ? nil : shaped
  }
}
