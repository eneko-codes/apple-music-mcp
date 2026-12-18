import Foundation
import ImageIO
import UniformTypeIdentifiers

extension EventMusicStore {

    func playerState() async throws -> PlaybackState {
        let name = try MusicTerms.playerState.choice(try await session.read(MusicTerms.playerState, of: .application))
        return PlaybackState(dictionaryName: name)
    }

    func readStatus(settled: Bool) async throws -> PlayerStatus {
        let application = Specifier.application
        let state = try await playerState()
        let volume = try MusicTerms.soundVolume.integer(try await session.read(MusicTerms.soundVolume, of: application))
        var track: TrackRow?
        let current = try await session.readAbsentWhenNoSuchObject(MusicTerms.currentTrack, of: application)
        switch current {
        case .specifier(let found): track = try await trackRow(of: found)
        case .missing: break
        default: throw MusicTerms.currentTrack.unexpected(current)
        }
        var position = 0.0
        if track != nil {
            position = try MusicTerms.playerPosition.real(
                try await session.read(MusicTerms.playerPosition, of: application))
        }
        var playlistName = ""
        let playlist = try await session.readAbsentWhenNoSuchObject(MusicTerms.currentPlaylist, of: application)
        switch playlist {
        case .specifier(let found): playlistName = try MusicTerms.name.text(try await session.read(MusicTerms.name, of: found))
        case .missing: break
        default: throw MusicTerms.currentPlaylist.unexpected(playlist)
        }
        return PlayerStatus(
            state: state, volume: volume, position: position, playlistName: playlistName, track: track,
            mute: try MusicTerms.mute.boolean(try await session.read(MusicTerms.mute, of: application)),
            shuffleEnabled: try MusicTerms.shuffleEnabled.boolean(
                try await session.read(MusicTerms.shuffleEnabled, of: application)),
            eqEnabled: try MusicTerms.equalizerEnabled.boolean(
                try await session.read(MusicTerms.equalizerEnabled, of: application)),
            airPlayEnabled: try MusicTerms.airPlayEnabled.boolean(
                try await session.read(MusicTerms.airPlayEnabled, of: application)),
            streamTitle: try MusicTerms.currentStreamTitle.text(
                try await session.read(MusicTerms.currentStreamTitle, of: application)),
            streamURL: try MusicTerms.currentStreamURL.text(
                try await session.read(MusicTerms.currentStreamURL, of: application)),
            version: try MusicTerms.version.text(try await session.read(MusicTerms.version, of: application)),
            shuffleMode: try MusicTerms.shuffleMode.choice(try await session.read(MusicTerms.shuffleMode, of: application)),
            songRepeat: try MusicTerms.songRepeat.choice(try await session.read(MusicTerms.songRepeat, of: application)),
            settled: settled)
    }

    func statusOnceSettled(expecting expected: PlaybackState?) async throws -> PlayerStatus {
        var reached = true
        if let expected { reached = try await settled { try await playerState() == expected } }
        return try await readStatus(settled: reached)
    }

    public func playerStatus() async throws -> PlayerStatus {
        try await perform { try await readStatus(settled: true) }
    }

    public func control(_ command: PlaybackCommand) async throws -> PlayerStatus {
        try await perform {
            let previous = try await playerState()
            try await session.send(MusicTerms.Commands.command(for: command).event())
            return try await statusOnceSettled(expecting: command.expectedState(after: previous))
        }
    }

    public func play(trackPersistentID: String?, playlistPersistentID: String?, once: Bool) async throws
        -> PlayerStatus
    {
        try await perform {
            var direct: EventValue?
            if trackPersistentID != nil || playlistPersistentID != nil {
                direct = .specifier(
                    try await item(
                        ItemReference(trackPersistentID: trackPersistentID, playlistPersistentID: playlistPersistentID)))
            }
            let fields: [(String, EventValue)] = once ? [("once", .boolean(true))] : []
            try await session.send(MusicTerms.Commands.play.event(direct: direct, fields))
            return try await statusOnceSettled(expecting: .playing)
        }
    }

    public func updatePlayer(_ changes: PlayerChanges) async throws -> PlayerStatus {
        try await perform {
            let application = Specifier.application
            if let position = changes.playerPosition {
                try await session.set(MusicTerms.playerPosition, of: application, to: .real(position))
            }
            if let volume = changes.soundVolume {
                try await session.set(MusicTerms.soundVolume, of: application, to: .integer(volume))
            }
            if let mute = changes.mute { try await session.set(MusicTerms.mute, of: application, to: .boolean(mute)) }
            if let shuffle = changes.shuffleEnabled {
                try await session.set(MusicTerms.shuffleEnabled, of: application, to: .boolean(shuffle))
            }
            if let equalizer = changes.eqEnabled {
                try await session.set(MusicTerms.equalizerEnabled, of: application, to: .boolean(equalizer))
            }
            if let mode = changes.shuffleMode {
                try await session.set(
                    MusicTerms.shuffleMode, of: application, to: .enumerated(MusicTerms.shuffleModes.code(named: mode)))
            }
            if let repeating = changes.songRepeat {
                try await session.set(
                    MusicTerms.songRepeat, of: application, to: .enumerated(MusicTerms.songRepeats.code(named: repeating)))
            }
            return try await readStatus(settled: true)
        }
    }

    func devices(named name: String) async throws -> [Specifier] {
        try await session.resolve(
            MusicTerms.airPlayDevice, in: .application,
            where: .equals(property: MusicTerms.name.code, value: .text(name)))
    }

    func airPlayInfo(_ values: [String: EventValue]) throws -> AirPlayDeviceInfo {
        func definition(_ key: String) -> PropertyDefinition { MusicTerms.airPlayProperties.first { $0.key == key }! }
        func flag(_ key: String) throws -> Bool { try definition(key).boolean(values[key] ?? .missing) }
        return AirPlayDeviceInfo(
            name: try definition("name").text(values["name"] ?? .missing),
            active: try flag("active"), available: try flag("available"),
            networkAddress: try definition("networkAddress").text(values["networkAddress"] ?? .missing),
            selected: try flag("selected"), supportsAudio: try flag("supportsAudio"),
            supportsVideo: try flag("supportsVideo"),
            soundVolume: try definition("soundVolume").integer(values["soundVolume"] ?? .missing),
            kind: try definition("kind").choice(values["kind"] ?? .missing), isProtected: try flag("protected"))
    }

    public func airPlayDevices() async throws -> [AirPlayDeviceInfo] {
        try await perform {
            let elements = Specifier.application.every(MusicTerms.airPlayDevice)
            guard try await session.count(MusicTerms.airPlayDevice, of: .application) > 0 else { return [] }
            return try await trackProperties(MusicTerms.airPlayProperties, of: elements).map(airPlayInfo)
        }
    }

    public func updateAirPlayDevice(named name: String, selected: Bool?, soundVolume: Int?) async throws
        -> AirPlayDeviceInfo
    {
        try await perform {
            let matching = try await devices(named: name)
            guard matching.count == 1, let device = matching.first else {
                throw matching.isEmpty ? ToolError.nameNotFound(name: name) : ToolError.nameAmbiguous(name: name)
            }
            if let selected {
                try await session.set(
                    MusicTerms.airPlayProperties.first { $0.key == "selected" }!, of: device, to: .boolean(selected))
            }
            if let soundVolume {
                try await session.set(
                    MusicTerms.airPlayProperties.first { $0.key == "soundVolume" }!, of: device,
                    to: .integer(soundVolume))
            }
            guard let row = try await trackProperties(MusicTerms.airPlayProperties, of: device).first else {
                throw ToolError.storeFailure("Music did not read the device.")
            }
            return try airPlayInfo(row)
        }
    }

    func presetInfo(_ values: [String: EventValue]) throws -> EQPresetInfo {
        EQPresetInfo(
            name: try MusicTerms.name.text(values["name"] ?? .missing),
            modifiable: try MusicTerms.modifiable.boolean(values["modifiable"] ?? .missing),
            preamp: try MusicTerms.preamp.real(values["preamp"] ?? .missing),
            bands: try MusicTerms.equalizerBands.map { try $0.real(values[$0.key] ?? .missing) })
    }

    public func eqPresets() async throws -> [EQPresetInfo] {
        try await perform {
            guard try await session.count(MusicTerms.eqPreset, of: .application) > 0 else { return [] }
            return try await trackProperties(
                MusicTerms.eqProperties, of: Specifier.application.every(MusicTerms.eqPreset)
            ).map(presetInfo)
        }
    }

    public func updateEQPreset(named name: String, changes: EQPresetChanges) async throws -> EQPresetInfo {
        try await perform {
            let matching = try await session.resolve(
                MusicTerms.eqPreset, in: .application,
                where: .equals(property: MusicTerms.name.code, value: .text(name)))
            guard matching.count == 1, let preset = matching.first else {
                throw matching.isEmpty ? ToolError.nameNotFound(name: name) : ToolError.nameAmbiguous(name: name)
            }
            guard try MusicTerms.modifiable.boolean(try await session.read(MusicTerms.modifiable, of: preset)) else {
                throw ToolError.notModifiable(name: name)
            }
            for band in changes.bands.keys.sorted() {
                guard MusicTerms.equalizerBands.indices.contains(band - 1), let level = changes.bands[band] else {
                    throw ToolError.badArgument(name: "band\(band)", reason: "it is not an equaliser band")
                }
                try await session.set(MusicTerms.equalizerBands[band - 1], of: preset, to: .real(level))
            }
            if let preamp = changes.preamp { try await session.set(MusicTerms.preamp, of: preset, to: .real(preamp)) }
            guard let row = try await trackProperties(MusicTerms.eqProperties, of: preset).first else {
                throw ToolError.storeFailure("Music did not read the preset.")
            }
            return try presetInfo(row)
        }
    }

    public func sources() async throws -> [SourceInfo] {
        try await perform {
            guard try await session.count(MusicTerms.source, of: .application) > 0 else { return [] }
            let rows = try await trackProperties(
                MusicTerms.sourceProperties, of: Specifier.application.every(MusicTerms.source))
            return try rows.map { values in
                func definition(_ key: String) -> PropertyDefinition {
                    MusicTerms.sourceProperties.first { $0.key == key }!
                }
                return SourceInfo(
                    persistentID: try MusicTerms.persistentID.text(values["persistentID"] ?? .missing),
                    name: try MusicTerms.name.text(values["name"] ?? .missing),
                    kind: try definition("kind").choice(values["kind"] ?? .missing),
                    capacity: try definition("capacity").integer(values["capacity"] ?? .missing),
                    freeSpace: try definition("freeSpace").integer(values["freeSpace"] ?? .missing))
            }
        }
    }

    public func artworks(of item: ItemReference, skip: Int, limit: Int) async throws -> ArtworkPage {
        try await perform {
            let owner = try await self.item(item)
            let total = try await session.count(MusicTerms.artwork, of: owner)
            let first = min(max(skip, 0), total)
            let last = min(first + max(limit, 0), total)
            guard last > first else { return ArtworkPage(rows: [], total: total) }
            var rows: [[String: EventValue]] = []
            for index in (first + 1)...last {
                let piece = owner.element(MusicTerms.artwork, index)
                rows += try await trackProperties(MusicTerms.artworkProperties.filter { $0.key != "data" }, of: piece)
            }
            let pieces = try rows.enumerated().map { position, values -> ArtworkInfo in
                func definition(_ key: String) -> PropertyDefinition {
                    MusicTerms.artworkProperties.first { $0.key == key }!
                }
                return ArtworkInfo(
                    index: first + position + 1,
                    description: try definition("description").text(values["description"] ?? .missing),
                    kind: try definition("kind").integer(values["kind"] ?? .missing),
                    downloaded: try definition("downloaded").boolean(values["downloaded"] ?? .missing),
                    bytes: values["rawData"]?.dataValue?.count ?? 0)
            }
            return ArtworkPage(rows: pieces, total: total)
        }
    }

    func artwork(_ index: Int, of owner: Specifier) async throws -> Specifier {
        let total = try await session.count(MusicTerms.artwork, of: owner)
        guard index >= 1, index <= total else { throw ToolError.noSuchArtwork(index: index, count: total) }
        return owner.element(MusicTerms.artwork, index)
    }

    public func artworkData(of item: ItemReference, index: Int) async throws -> Data {
        try await perform {
            let piece = try await artwork(index, of: try await self.item(item))
            return try await session.read(MusicTerms.artworkRawData, of: piece).dataValue ?? Data()
        }
    }

    static func tiffData(_ imageData: Data) throws -> Data {
        guard let source = CGImageSource.make(imageData), let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { throw ToolError.storeFailure("The file is not an image macOS can read.") }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.tiff.identifier as CFString, 1, nil)
        else { throw ToolError.storeFailure("macOS could not prepare the image for Music.") }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw ToolError.storeFailure("macOS could not prepare the image for Music.")
        }
        return output as Data
    }

    static func pixelSize(of data: Data) -> (wide: Int, high: Int)? {
        guard
            let source = CGImageSource.make(data),
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
            let wide = properties[kCGImagePropertyPixelWidth] as? Int,
            let high = properties[kCGImagePropertyPixelHeight] as? Int
        else { return nil }
        return (wide, high)
    }

    public func setArtwork(of item: ItemReference, index: Int?, imageData: Data) async throws -> ArtworkWritten {
        try await perform {
            let owner = try await self.item(item)
            let picture = EventValue.data(Code("TIFF"), try Self.tiffData(imageData))
            let before = try await session.count(MusicTerms.artwork, of: owner)
            var position: Int
            if let index {
                let piece = try await artwork(index, of: owner)
                try await session.set(MusicTerms.artworkData, of: piece, to: picture)
                position = index
            } else {
                try await session.send(
                    MusicTerms.Commands.make.event(
                        [
                            ("new", .type(MusicTerms.artwork)),
                            ("at", .insertion(position: MusicTerms.endOfContainer, of: owner.every(MusicTerms.artwork))),
                            ("with properties", .record([RecordField(MusicTerms.artworkData.code, picture)])),
                        ], subject: owner))
                position = before + 1
            }
            let after = try await session.count(MusicTerms.artwork, of: owner)
            if index == nil && after != before + 1 { throw ToolError.storeFailure("Music did not add the artwork.") }
            let kept = try await session.read(MusicTerms.artworkRawData, of: owner.element(MusicTerms.artwork, position))
            let size = kept.dataValue.flatMap(Self.pixelSize(of:))
            return ArtworkWritten(count: after, pixelsWide: size?.wide ?? 0, pixelsHigh: size?.high ?? 0)
        }
    }
}

extension CGImageSource {
    static func make(_ data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, nil)
    }
}
