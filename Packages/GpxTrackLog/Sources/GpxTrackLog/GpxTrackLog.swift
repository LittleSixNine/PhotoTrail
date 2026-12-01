import Foundation

// Shared track data and matching, with GPX, KML and KMZ readers.

public struct GpxTrackLog: Sendable, Equatable, Codable {
    public let sourceURL: URL
    public let tracks: [Track]

    public init(contentsOf url: URL) throws {
        switch url.pathExtension.lowercased() {
        case "gpx": tracks = try Gpx(contentsOf: url).parse()
        case "kml": tracks = try KMLTrackReader(data: TrackFileData.read(url)).parse()
        case "kmz": tracks = try KMLTrackReader(data: TrackFileData.readKMZ(url)).parse()
        default: throw TrackReadError.unsupportedFormat
        }
        sourceURL = url.standardizedFileURL
    }

    public static let supportedExtensions = ["gpx", "kml", "kmz"]

    public var hasRecordedTimes: Bool {
        tracks.contains { $0.segments.contains { $0.points.contains { $0.hasRecordedTime } } }
    }

    public init(sourceURL: URL, tracks: [Track]) {
        self.sourceURL = sourceURL.standardizedFileURL
        self.tracks = tracks
    }

    // return the timestamp of the first point in the first segment of the
    // first track or the timestamp of the distant past.
    public var firstTimestamp: TimeInterval {
        if let timeInterval = tracks.first?
                                    .segments.first?
                                    .points.first?
                                    .timeFromEpoch {
            return timeInterval
        }
        return Date.now.timeIntervalSince(Date.distantPast)
    }
}

// Definitions of the elements that make up a track.

extension GpxTrackLog {
    // Tracks are made up of one or more Segments.
    public struct Track: Sendable, Equatable, Codable {
        public var segments = [Segment]()
    }

    // Segments are made up of Points.
    public struct Segment: Sendable, Equatable, Codable {
        public var points = [Point]()
    }

    // points contain (at least) a latitude, longitude, and timestamp.
    public struct Point: Equatable, Sendable, Codable {
        public var hasRecordedTime = false
        public let lat: Double
        public let lon: Double
        public var ele: Double?
        public var timeFromEpoch: TimeInterval
    }
}

// A private class used to parse a GPX file.

private class Gpx: NSObject {
    // GPX Parsing errors
    enum GpxParseError: Error {
        case gpxOpenError
        case gpxNoPoints
        case gpxParsingError
    }

    // parser states
    enum ParseState {
        case none               // starting state
        case ignored(String)    // ignored element
        case trk                // <trk> seen
        case trkSeg             // <trkseg> seen
        case trkPt              // <trkpt> seen
        case time(String)       // <time> inside of a <trkpt>
        case ele(String)        // <ele> inside of a <trkpt>
        case error              // bad GPX file
    }

    /// date formater for track point timestamps.
    private let pointTimeFormat = Date.ISO8601FormatStyle()
    private let legacyTimeFormat = ISO8601DateFormatter()

    let parser: XMLParser
    var tracks = [GpxTrackLog.Track]()
    var parseState = ParseState.none

    init(contentsOf url: URL) throws {
        guard let parser = XMLParser(contentsOf: url) else {
            throw GpxParseError.gpxOpenError
        }
        self.parser = parser
        super.init()
        self.parser.delegate = self
    }
}

// GPX parse method.  The XML Parser and parse delegate do all of the work.
// The parse method returns an array of parsed tracks assuming no errors.

extension Gpx {
    func parse() throws -> [GpxTrackLog.Track] {
        if parser.parse() {
            if case .error = parseState {
                throw GpxParseError.gpxParsingError
            }

            var segments = 0
            var points = 0
            for track in tracks {
                segments += track.segments.count
                for segment in track.segments {
                    points += segment.points.count
                }
            }
            if points == 0 {
                throw GpxParseError.gpxNoPoints
            }
        } else {
            throw GpxParseError.gpxParsingError
        }
        return tracks
    }
}

// computed variables to access/update tracks, segments, and points
// when parsing a GPX file.

extension Gpx {

    var lastTrack: GpxTrackLog.Track? {
        get { return tracks.last }
        set {
            if newValue == nil {
                parseState = .error
            } else {
                tracks.append(newValue!)
            }
        }
    }

    var lastSegment: GpxTrackLog.Segment? {
        get { return tracks.last?.segments.last }
        set {
            if newValue == nil || tracks.isEmpty {
                parseState = .error
            } else {
                tracks[tracks.count - 1].segments.append(newValue!)
            }
        }
    }

    var lastPoint: GpxTrackLog.Point? {
        get { return tracks.last?.segments.last?.points.last }
        set {
            let trackIx = tracks.count - 1
            if newValue == nil || tracks.isEmpty || tracks[trackIx].segments.isEmpty {
                parseState = .error
            } else {
                let segmentIx = tracks[trackIx].segments.count - 1
                tracks[trackIx].segments[segmentIx].points.append(newValue!)
            }
        }
    }
}

// parser delegate functions

extension Gpx: XMLParserDelegate {

    // process the start of an element according to the current state.
    // Most elements are ignored

    func parser(_ parser: XMLParser,
                didStartElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?,
                attributes attributeDict: [String: String] = [:]) {
        switch parseState {
        case .none, .ignored:
            // ignore everything until the trk element
            if elementName == "trk" {
                lastTrack = GpxTrackLog.Track()
                parseState = .trk
            } else {
                parseState = .ignored(elementName)
            }
        case .trk:
            switch elementName {
            case "trk":
                // nested tracks not allowed
                parseState = .error
            case "trkseg":
                if lastTrack != nil {
                    lastSegment = GpxTrackLog.Segment()
                    parseState = .trkSeg
                } else {
                    parseState = .error
                }
            case "trkpt":
                // trkpt must be in a trkseg
                parseState = .error
            default:
                // ignore everything else
                break
            }
        case .trkSeg:
            switch elementName {
            case "trk", "trkseg":
                // nested tracks and track segments not allowed
                parseState = .error
            case "trkpt":
                if lastSegment != nil {
                    if let latString = attributeDict["lat"],
                        let lat = Double(latString),
                        let lonString = attributeDict["lon"],
                        let lon = Double(lonString)
                    {
                        lastPoint = GpxTrackLog.Point(
                            lat: lat, lon: lon,
                            ele: nil,
                            timeFromEpoch: 0)
                        parseState = .trkPt
                    } else {
                        parseState = .error
                    }
                } else {
                    parseState = .error
                }
            default:
                // ignore everything else
                break
            }
        case .trkPt:
            switch elementName {
            case "trk", "trkseg", "trkpt":
                // nested tracks, track segments, and track points not allowed
                parseState = .error
            case "ele":
                parseState = .ele("")
            case "time":
                parseState = .time("")
            default:
                // ignore everything else
                break
            }
        case .ele, .time, .error:
            break
        }
    }

    // at the end of the elements we care about wind back the state

    func parser(_ parser: XMLParser,
                didEndElement elementName: String,
                namespaceURI: String?,
                qualifiedName qName: String?) {
        if case let .ignored(currentElement) = parseState {
            if elementName == currentElement {
                parseState = .none
            }
            return
        }

        switch elementName {
        case "ele":
            if case .ele(let value) = parseState {
                let track = tracks.count - 1
                let segment = tracks[track].segments.count - 1
                let point = tracks[track].segments[segment].points.count - 1
                tracks[track].segments[segment].points[point].ele = Double(value.trimmingCharacters(in: .whitespacesAndNewlines))
                parseState = .trkPt
            } else {
                parseState = .error
            }
        case "time":
            // Time shows up in multiple spots in a GPX file. Need to be in
            // .time parseState to process.  Otherwise ignore.
            if case .time(let value) = parseState {
                let timestamp = value.trimmingCharacters(in: .whitespacesAndNewlines)
                // convert the parsed timestamp to a date.
                var whole = timestamp
                var fraction: TimeInterval = 0
                if let dot = timestamp.firstIndex(of: ".") {
                    let digits = timestamp[timestamp.index(after: dot)...].prefix(while: { $0.isASCII && $0.isNumber })
                    if !digits.isEmpty {
                        fraction = Double("0." + digits) ?? 0
                        whole.removeSubrange(dot..<digits.endIndex)
                    }
                }
                // Use the value-type parser for canonical UTC timestamps. Retain the original
                // formatter for other producer formats and values rejected by the fast path.
                let canonical = whole.utf8.count == 20 && whole.hasSuffix("Z")
                let date: Date?
                if canonical, let parsed = try? pointTimeFormat.parse(whole), pointTimeFormat.format(parsed) == whole {
                    date = parsed
                } else {
                    date = legacyTimeFormat.date(from: whole)
                }
                let convertedTime = date?.addingTimeInterval(fraction)

                // find the latest point and update its timeFromEpoch
                let trackIx = tracks.count - 1
                if !tracks.isEmpty && !tracks[trackIx].segments.isEmpty {
                    let segmentIx = tracks[trackIx].segments.count - 1
                    if !tracks[trackIx].segments[segmentIx].points.isEmpty {
                        let pointIx = tracks[trackIx].segments[segmentIx].points.count - 1
                        if let convertedTime {
                            tracks[trackIx].segments[segmentIx].points[pointIx].hasRecordedTime = true
                            tracks[trackIx]
                                .segments[segmentIx]
                                .points[pointIx]
                                .timeFromEpoch = convertedTime.timeIntervalSince1970
                        } else {
                            tracks[trackIx]
                                .segments[segmentIx]
                                .points[pointIx]
                                .timeFromEpoch = 0
                        }
                    }
                }
                parseState = .trkPt
            }
        case "trkpt":
            if case .trkPt = parseState {
                parseState = .trkSeg
            } else {
                parseState = .error
            }
        case "trkseg":
            if case .trkSeg = parseState {
                parseState = .trk
            } else {
                parseState = .error
            }
        case "trk":
            if case .trk = parseState {
                parseState = .none
            } else {
                parseState = .error
            }
        default:
            break
        }
    }

    // process the string of characters for the current element.  This
    // program only cares about characters for the time element and
    // the ele element

    func parser(_ parser: XMLParser, foundCDATA data: Data) {
        self.parser(parser, foundCharacters: String(decoding: data, as: UTF8.self))
    }

    func parser(_ parser: XMLParser,
                foundCharacters string: String) {
        switch parseState {
        case .ele(let value):
            parseState = .ele(value + string)
        case .time(let value):
            parseState = .time(value + string)
        default:
            break
        }
    }
}
