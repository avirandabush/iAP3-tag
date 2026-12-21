//
//  FileMetadata.swift
//  AP3Tag
//
//  Created by Aviran Dabush on 28/11/2025.
//

import Foundation
import AppKit
import ID3TagEditor

struct FileMetadata: Equatable {
    var title: String = ""
    var album: String = ""
    var albumArtist: String = ""
    var artist: String = ""
    var composer: String = ""
    var conductor: String = ""
    var contentGrouping: String = ""
    var copyright: String = ""
    var encodedBy: String = ""
    var encoderSettings: String = ""
    var fileOwner: String = ""
    var lyricist: String = ""
    var mixArtist: String = ""
    var publisher: String = ""
    var subtitle: String = ""
    var beatsPerMinute: Int? = 0
    var originalFilename: String = ""
    var lengthInMilliseconds: Int? = 0
    var sizeInBytes: Int? = 0
    var genre: ID3FrameGenre = ID3FrameGenre(genre: nil, description: nil)
    var discPosition: ID3FramePartOfTotal = ID3FramePartOfTotal(part: 0, total: 0)
    var trackPosition: ID3FramePartOfTotal = ID3FramePartOfTotal(part: 0, total: 0)
    var initialKey: String = ""
    //    var recordingDayMonth: ID3FrameRecordingDayMonth = ID3FrameRecordingDayMonth(day: 0, month: 0)
    //    var recordingYear: Int = 0
    //    var recordingHourMinute: ID3FrameRecordingHourMinute = ID3FrameRecordingHourMinute(hour: 0, minute: 0)
    //    var recordingDateTime: String = ""
    //    var attachedPicture: NSImage?
    //    var unsynchronisedLyrics: String = ""
    //    var comments: String = ""
}
