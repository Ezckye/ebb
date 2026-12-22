// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

import Foundation
import os

/// Writes to the unified log, and to a file when launched with `--log <path>`.
enum Log {
    private static let logger = Logger(subsystem: "app.ebb.Ebb", category: "audio")
    private static let file: FileHandle? = {
        let arguments = CommandLine.arguments
        guard let i = arguments.firstIndex(of: "--log"), arguments.indices.contains(i + 1) else { return nil }
        FileManager.default.createFile(atPath: arguments[i + 1], contents: nil)
        return FileHandle(forWritingAtPath: arguments[i + 1])
    }()

    static func note(_ text: String) {
        logger.info("\(text, privacy: .public)")
        file?.write(Data("\(Date().formatted(date: .omitted, time: .standard)) \(text)\n".utf8))
    }
}
