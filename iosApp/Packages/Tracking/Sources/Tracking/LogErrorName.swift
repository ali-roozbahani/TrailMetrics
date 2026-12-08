//
//  LogErrorName.swift
//  Tracking
//

import Foundation

/// How a log line names an error: by its domain and code, never by its message (tm-robustness E6). A
/// Foundation error's `localizedDescription` can name a file's path; a Swift error bridges to its type
/// as the domain and its case as the code.
func logName(of error: Error) -> String {
    let bridged = error as NSError
    return "\(bridged.domain) \(bridged.code)"
}
