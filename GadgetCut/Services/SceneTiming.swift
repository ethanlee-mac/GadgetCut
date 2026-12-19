import Foundation

// MARK: - SceneTiming

/// The arithmetic that decides how long a scene lasts.
///
/// Export measures the narration and grows the scene to fit it. The preview has
/// to cut at the same frame, otherwise the user hears one delivery and exports
/// another. Both sides call these functions; no other file should hard-code
/// `0.35` or `1.2`.
enum SceneTiming {
    /// Air after the last syllable, matching the export audio mix.
    static let narrationTail = 0.35
    /// Shortest spoken scene, so a one-word line still reads.
    static let minimumScene = 1.2
    /// A scene with no narration text still needs a frame.
    static let silentSceneFloor = 1.0
    static let introDuration = 2.0
    static let outroDuration = 2.5

    /// Measured narration plus tail air.
    static func narration(audioDuration: Double) -> Double {
        max(audioDuration + narrationTail, minimumScene)
    }

    /// A sentence whose synthesis failed keeps the length it was edited at, so
    /// the rest of the timeline does not shift underneath it.
    static func fallback(estimated: Double) -> Double {
        max(estimated, minimumScene)
    }

    /// Scene without narration text.
    static func silent(sceneDuration: Double) -> Double {
        max(sceneDuration, silentSceneFloor)
    }
}

// MARK: - FilmTimeline

/// Builds the scene list that becomes the film: optional intro card, the
/// script scenes in order, optional outro card.
///
/// Export and preview both call this, so the cards carry the same media,
/// wording, motion and length in both places.
enum FilmTimeline {
    static func makeScenes(
        project: Project,
        durations: [UUID: Double],
        includeCards: Bool,
        language: AppLanguage
    ) -> [Scene] {
        var scenes: [Scene] = []
        if includeCards {
            scenes.append(introScene(project: project))
        }
        for scene in project.scenes {
            var copy = scene
            if let duration = durations[scene.id] {
                copy.duration = duration
            }
            scenes.append(copy)
        }
        if includeCards {
            scenes.append(outroScene(project: project, language: language))
        }
        return scenes
    }

    private static func introScene(project: Project) -> Scene {
        var intro = Scene(
            productID: project.product?.id,
            kind: .intro,
            text: project.title,
            keyword: nil,
            mediaID: project.intro?.id,
            duration: SceneTiming.introDuration
        )
        intro.motion = .kenBurns
        intro.transition = .fade
        return intro
    }

    private static func outroScene(project: Project, language: AppLanguage) -> Scene {
        var outro = Scene(
            productID: project.product?.id,
            kind: .outro,
            text: L10n.string("export.outro.cta", language: language),
            keyword: nil,
            mediaID: project.outro?.id,
            duration: SceneTiming.outroDuration
        )
        outro.motion = .none
        outro.transition = .fade
        return outro
    }

    /// Cards keep their fixed length; script scenes use the measured narration.
    static func isCard(_ scene: Scene) -> Bool {
        scene.kind == .intro || scene.kind == .outro
    }
}

// MARK: - PreviewTimeline

/// Scene lengths the compose transport should use right now, built from the
/// same TTS cache Export fills. A sentence that is already on disk gets its
/// measured length without synthesizing anything; the rest keep the editor's
/// estimate until a voice pass fills them in.
enum PreviewTimeline {
    static func durations(
        scenes: [Scene],
        configuration: TTSService.Configuration,
        tts: TTSService
    ) -> [UUID: Double] {
        var durations: [UUID: Double] = [:]
        for scene in scenes {
            let text = scene.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if FilmTimeline.isCard(scene) {
                durations[scene.id] = scene.duration
            } else if text.isEmpty {
                durations[scene.id] = SceneTiming.silent(sceneDuration: scene.duration)
            } else if let cached = tts.cachedAudio(text: text, configuration: configuration) {
                durations[scene.id] = SceneTiming.narration(audioDuration: cached.duration)
            } else {
                durations[scene.id] = SceneTiming.fallback(estimated: scene.estimatedDuration)
            }
        }
        return durations
    }

    /// Editor estimate, used until the voice pass has measured the sentences.
    static func estimateDurations(scenes: [Scene]) -> [UUID: Double] {
        var durations: [UUID: Double] = [:]
        for scene in scenes {
            durations[scene.id] = scene.duration
        }
        return durations
    }

    static func build(scenes: [Scene], durations: [UUID: Double]) -> Timeline {
        var timed = scenes
        for index in timed.indices {
            if let duration = durations[timed[index].id] {
                timed[index].duration = duration
            }
        }
        return TimelineBuilder.build(scenes: timed)
    }

    static func timeline(
        project: Project,
        settings: AppSettings,
        language: AppLanguage,
        configuration: TTSService.Configuration,
        tts: TTSService,
        measured: Bool
    ) -> Timeline {
        let durations = measured
            ? durations(scenes: project.scenes, configuration: configuration, tts: tts)
            : estimateDurations(scenes: project.scenes)
        let scenes = FilmTimeline.makeScenes(
            project: project,
            durations: durations,
            includeCards: settings.useIntroOutro,
            language: language
        )
        return TimelineBuilder.build(scenes: scenes)
    }

    /// Cheap change detector: the preview timeline is only reused while the
    /// words, the stored lengths and the card settings are untouched.
    static func signature(project: Project, settings: AppSettings, language: AppLanguage) -> String {
        var hasher = Hasher()
        for scene in project.scenes {
            hasher.combine(scene.id)
            hasher.combine(scene.text)
            hasher.combine(scene.duration)
        }
        hasher.combine(project.title)
        hasher.combine(project.intro?.id)
        hasher.combine(project.outro?.id)
        hasher.combine(settings.useIntroOutro)
        hasher.combine(language.resolvedCode)
        return String(hasher.finalize())
    }
}
