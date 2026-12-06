// Lightweight command-line flag parser for Grasslook runtime options.

import Foundation

/// Parses `--flag=value` and `--flag value` command-line arguments.
public enum CLIArguments {
    /// Returns the trimmed, non-empty value for `flag` in `arguments`, or `nil` if absent or empty.
    public static func value(
        for flag: String,
        in arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> String? {
        let normalizedFlag = flag.hasPrefix("-") ? flag : "--\(flag)"
        let equalsPrefix = "\(normalizedFlag)="

        for index in arguments.indices {
            let argument = arguments[index]
            let rawValue: String?
            if argument.hasPrefix(equalsPrefix) {
                rawValue = String(argument.dropFirst(equalsPrefix.count))
            } else if argument == normalizedFlag,
                      arguments.indices.contains(index + 1),
                      !arguments[index + 1].hasPrefix("--") {
                rawValue = arguments[index + 1]
            } else {
                rawValue = nil
            }

            if let trimmed = rawValue?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty {
                return trimmed
            }
        }
        return nil
    }
}
