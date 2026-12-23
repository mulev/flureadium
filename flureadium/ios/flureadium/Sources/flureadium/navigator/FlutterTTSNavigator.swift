import Foundation
import Combine
import AVFAudio
import ReadiumShared
import ReadiumNavigator

public class FlutterTTSNavigator: FlutterTimebasedNavigator, PublicationSpeechSynthesizerDelegate, AVTTSEngineDelegate
{
  private let TAG = "FlutterTTSNavigator"
  private var _publication: Publication
  private var _initialLocator: Locator?

  internal var synthesizer: PublicationSpeechSynthesizer?
  internal var engine: AVTTSEngine?
  internal var preferences: TTSPreferences
  internal var nowPlayingUpdater: NowPlayingInfoUpdater

  /// TTS related variables
  @Published internal var playingUtterance: Locator?
  internal let playingWordRangeSubject = PassthroughSubject<Locator, Never>()
  internal var subscriptions: Set<AnyCancellable> = []
  internal var isMoving = false

  /// When true, the next utterance from $playingUtterance should suppress
  /// its reachedLocator event to prevent backward scrolling.
  internal var _suppressScrollUntilNewUtterance = false

  /// When true, word-range reachedLocator events are suppressed because
  /// the current utterance was suppressed (it would scroll backward).
  internal var _isInSuppressedUtterance = false

  public var publication: Publication {
    get {
      return self._publication
    }
  }
  public var initialLocator: Locator? {
    get {
      return self._initialLocator
    }
  }

  public var listener: (any TimebasedListener)?

  public init(
    publication: Publication,
    preferences: TTSPreferences = TTSPreferences.init(),
    initialLocator: Locator?
  ) {
    self._publication = publication
    self._initialLocator = initialLocator
    self.preferences = preferences
    self.nowPlayingUpdater = .init(withPublication: publication)
  }

  public func initNavigator() async throws -> Void {
    self.engine = AVTTSEngine()
    guard let eng = self.engine else {
      throw NSError(domain: "Flureadium", code: -2, userInfo: [NSLocalizedDescriptionKey: "TTS engine failed to initialize"])
    }
    guard let synth = PublicationSpeechSynthesizer(
      publication: publication,
      config: PublicationSpeechSynthesizer.Configuration(
        defaultLanguage: preferences.overrideLanguage,
        voiceIdentifier: preferences.voiceIdentifier
      ),
      engineFactory: { return eng }
    ) else {
      throw NSError(domain: "Flureadium", code: -1, userInfo: [NSLocalizedDescriptionKey: "Publication does not support TTS"])
    }
    self.synthesizer = synth
    eng.delegate = self
    synth.delegate = self

    self.setupNavigatorListeners()
  }

  public func setupNavigatorListeners() -> Void {
    $playingUtterance
      .removeDuplicates()
      .sink { [weak self] locator in
        guard let self = self, let locator = locator else {
          return
        }
        debugPrint(TAG, "tts send audio-locator")
        let chapterNo = publication.readingOrder.firstIndexWithHREF(locator.href)
        let link = self.publication.readingOrder.firstWithHREF(locator.href)

        self.nowPlayingUpdater.updateChapterNo(chapterNo)
        self.nowPlayingUpdater.updateCommandCenterControls()

        if self._suppressScrollUntilNewUtterance {
          self._suppressScrollUntilNewUtterance = false
          self._isInSuppressedUtterance = true
          return
        }

        self._isInSuppressedUtterance = false

        listener?.timebasedNavigator(self, reachedLocator: locator, readingOrderLink: link)
      }
      .store(in: &subscriptions)

    playingWordRangeSubject
      .removeDuplicates()
    // Improve performances by throttling the reader sync
      .throttle(for: .milliseconds(100), scheduler: RunLoop.main, latest: true)
      .sink { [weak self] locator in
        guard let self = self else {
          return
        }

        if self._isInSuppressedUtterance {
          return
        }

        debugPrint(TAG, "sync reader to locator")
        let link = self.publication.readingOrder.firstWithHREF(locator.href)
        listener?.timebasedNavigator(self, reachedLocator: locator, readingOrderLink: link)
      }
      .store(in: &subscriptions)
  }

  public func dispose() -> Void {
    nowPlayingUpdater.clearNowPlaying()
    self.subscriptions.forEach { $0.cancel() }
    self.synthesizer?.stop()
    self.synthesizer?.delegate = nil
    self.engine?.delegate = nil
    self.listener?.timebasedNavigator(self, didChangeState: .init(state: .ended))
    self.listener = nil
  }

  public func play(fromLocator: Locator?) async -> Void {
    let startLocator = _initialLocator ?? fromLocator
    _initialLocator = nil
    _suppressScrollUntilNewUtterance = startLocator != nil
    _isInSuppressedUtterance = false
    self.synthesizer?.start(from: startLocator)
    nowPlayingUpdater.setupNowPlayingInfo()
    nowPlayingUpdater.setupCommandCenterControls(
      preferredIntervals: [],
      skipTrackEnabled: true,
      timebasedNavigator: self
    )
  }

  public func pause() async -> Void {
    self.synthesizer?.pause()
  }

  public func resume() async -> Void {
    self.synthesizer?.resume()
  }

  public func togglePlayPause() async -> Void {
    guard let synth = self.synthesizer else {
      return
    }
    if case .playing(_,_) = synth.state {
      await self.pause()
    } else {
      await self.play(fromLocator: nil)
    }
  }

  public func seekForward() async -> Bool {
    _suppressScrollUntilNewUtterance = false
    _isInSuppressedUtterance = false
    self.synthesizer?.next()
    return true
  }

  public func seekBackward() async -> Bool {
    _suppressScrollUntilNewUtterance = false
    _isInSuppressedUtterance = false
    self.synthesizer?.previous()
    return true
  }

  // TTS has no track concept; chapter skip maps to next/previous sentence.
  public func skipForward() async -> Bool {
    await seekForward()
  }

  public func skipBackward() async -> Bool {
    await seekBackward()
  }

  public func seek(toLocator: Locator) async -> Bool {
    _suppressScrollUntilNewUtterance = false
    _isInSuppressedUtterance = false
    self.synthesizer?.start(from: toLocator)
    return true
  }

  public func seekRelative(byOffsetSeconds: Double) async -> Bool {
    // Cannot be implemented for TTS
    return false
  }

  public func seek(toOffset: Double) async -> Bool {
    // Cannot be implemented for TTS
    return false
  }

  // MARK: TTS Specific APIs

  func ttsSetPreferences(prefs: TTSPreferences) {
    preferences.rate = prefs.rate
    preferences.pitch = prefs.pitch
    preferences.voiceIdentifier = prefs.voiceIdentifier
    preferences.overrideLanguage = prefs.overrideLanguage
    self.synthesizer?.config.voiceIdentifier = preferences.voiceIdentifier
    self.synthesizer?.config.defaultLanguage = preferences.overrideLanguage
  }

  func ttsGetAvailableVoices() -> [TTSVoice] {
    return (self.synthesizer?.availableVoices ?? []).sorted()
  }

  func ttsSetVoice(voiceIdentifier: String) throws {
    debugPrint(TAG, "ttsSetVoice: voiceIdent=\(String(describing: voiceIdentifier))")

    /// Check that voice with given identifier exists
    guard let _ = synthesizer?.voiceWithIdentifier(voiceIdentifier) else {
      throw ReadiumError.voiceNotFound
    }

    /// Changes will be applied for the next utterance.
    synthesizer?.config.voiceIdentifier = voiceIdentifier
  }

  // MARK: PublicationSpeechSynthesizerDelegate

  public func publicationSpeechSynthesizer(_ synthesizer: ReadiumNavigator.PublicationSpeechSynthesizer, stateDidChange state: ReadiumNavigator.PublicationSpeechSynthesizer.State) {
    debugPrint(TAG, "publicationSpeechSynthesizerStateDidChange")

    switch state {
    case let .playing(utt, wordRange):
      debugPrint(TAG, "tts playing")
      /// utterance is a full sentence/paragraph, while range is the currently spoken part.
      playingUtterance = utt.locator
      if let wordRange = wordRange {
        playingWordRangeSubject.send(wordRange)
      }
      self.listener?.timebasedNavigator(self, requestsHighlightAt: utt.locator, withWordLocator: wordRange)
    case let .paused(utt):
      debugPrint(TAG, "tts paused at utterance: \(utt.text)")
      playingUtterance = utt.locator
    case .stopped:
      playingUtterance = nil
      debugPrint(TAG, "tts stopped")
      self.listener?.timebasedNavigator(self, requestsHighlightAt: nil, withWordLocator: nil)
      //updateDecorations(uttLocator: nil, rangeLocator: nil)
      self.nowPlayingUpdater.clearNowPlaying()
    }

    nowPlayingUpdater.updatePlaybackState(state.asTimebasedState)
    let state = ReadiumTimebasedState(state: state.asTimebasedState, currentLocator: playingUtterance)
    self.listener?.timebasedNavigator(self, didChangeState: state)
  }

  public func publicationSpeechSynthesizer(_ synthesizer: ReadiumNavigator.PublicationSpeechSynthesizer, utterance: ReadiumNavigator.PublicationSpeechSynthesizer.Utterance, didFailWithError error: ReadiumNavigator.PublicationSpeechSynthesizer.Error) {
    debugPrint(TAG, "publicationSpeechSynthesizerUtteranceDidFail: \(error)")

    self.listener?.timebasedNavigator(self, encounteredError: error, withDescription: "TTSUtteranceFailed")

    //TODO: How can both Reader and Plugin submit on this channel?
    //let error = FlureadiumError(message: error.localizedDescription, code: "TTSUtteranceFailed", data: utterance.text)
    //self.errorStreamHandler?.sendEvent(error)
  }

  // MARK: AVTTSEngineDelegate

  public func avTTSEngine(_ engine: ReadiumNavigator.AVTTSEngine, didCreateUtterance utterance: AVSpeechUtterance) {
    // This is the place to hook into, in order to change rate & pitch for TTS.
    utterance.rate = preferences.rate ?? AVSpeechUtteranceDefaultSpeechRate
    utterance.pitchMultiplier = preferences.pitch ?? 1.0
  }
}
