//===----------------------------------------------------------------------===//
// Copyright © 2026 Apple Inc. and the container project authors.
//
// Licensed under the Apache License, Version 2.0 (the "License");
// you may not use this file except in compliance with the License.
// You may obtain a copy of the License at
//
//     http://www.apache.org/licenses/LICENSE-2.0
//
// Unless required by applicable law or agreed to in writing, software
// distributed under the License is distributed on an "AS IS" BASIS,
// WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
// See the License for the specific language governing permissions and
// limitations under the License.
//===----------------------------------------------------------------------===//

import ContainerCompose
import Darwin
import Foundation

@main
struct ComposePlugin {
    static func main() {
        do {
            try ComposeCLI.run(arguments: Array(CommandLine.arguments.dropFirst()))
        } catch {
            FileHandle.standardError.write(Data("container compose: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }
}

private enum ComposeCLI {
    private enum Command: String {
        case config
        case exportDocker = "export-docker"
    }

    private struct Options {
        let command: Command
        let file: URL
        let projectName: String
        let output: URL?
    }

    static func run(arguments: [String]) throws {
        if arguments.contains("-h") || arguments.contains("--help") {
            print(helpText)
            return
        }
        let options = try parse(arguments: arguments)
        let yaml = try String(contentsOf: options.file, encoding: .utf8)
        let project = try ComposeDocumentLoader.load(yaml: yaml, projectName: options.projectName)
        switch options.command {
        case .config:
            print(ComposeNormalizer.redactedConfiguration(project))
        case .exportDocker:
            guard let output = options.output else {
                throw ComposeCLIError.invalidUsage("export-docker requires --output <directory>")
            }
            try export(project: project, output: output)
            print(output.path(percentEncoded: false))
        }
    }

    private static func parse(arguments: [String]) throws -> Options {
        var file = URL(fileURLWithPath: "compose.yaml", relativeTo: .currentDirectory()).absoluteURL
        var projectName: String?
        var output: URL?
        var command: Command?
        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "-f", "--file":
                index += 1
                guard index < arguments.count else { throw ComposeCLIError.invalidUsage("\(argument) requires a path") }
                file = URL(fileURLWithPath: arguments[index], relativeTo: .currentDirectory()).standardizedFileURL
            case "--project-name":
                index += 1
                guard index < arguments.count else { throw ComposeCLIError.invalidUsage("--project-name requires a value") }
                projectName = arguments[index]
            case "--output":
                index += 1
                guard index < arguments.count else { throw ComposeCLIError.invalidUsage("--output requires a directory") }
                output = URL(fileURLWithPath: arguments[index], relativeTo: .currentDirectory()).standardizedFileURL
            case let value where Command(rawValue: value) != nil:
                guard command == nil else { throw ComposeCLIError.invalidUsage("only one command is allowed") }
                command = Command(rawValue: value)
            case "up", "ps", "logs", "stop", "down":
                throw ComposeCLIError.unavailable("\(argument) is unavailable until native DNS and labelled lifecycle reconciliation are proven")
            default:
                throw ComposeCLIError.invalidUsage("unknown argument '\(argument)'")
            }
            index += 1
        }
        guard let command else { throw ComposeCLIError.invalidUsage("expected config or export-docker") }
        let inferred = file.deletingLastPathComponent().lastPathComponent.lowercased()
        return Options(command: command, file: file, projectName: projectName ?? inferred, output: output)
    }

    private static func export(project: ComposeProject, output: URL) throws {
        let fileManager = FileManager.default
        guard !fileManager.fileExists(atPath: output.path(percentEncoded: false)) else {
            throw ComposeCLIError.invalidUsage("refusing to overwrite existing export directory \(output.path(percentEncoded: false))")
        }
        let parent = output.deletingLastPathComponent()
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let staging = parent.appendingPathComponent(".\(output.lastPathComponent).staging-\(UUID().uuidString)")
        try fileManager.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        do {
            let compose = try DockerExportRenderer.renderCompose(project)
            let composeData = Data(compose.utf8)
            let readmeData = Data(DockerExportRenderer.readme().utf8)
            try write(composeData, to: staging.appendingPathComponent("compose.yaml"))
            try write(readmeData, to: staging.appendingPathComponent("README.md"))
            let imagesDirectory = staging.appendingPathComponent("images", isDirectory: true)
            try fileManager.createDirectory(at: imagesDirectory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            let archive = imagesDirectory.appendingPathComponent("images.tar")
            try saveImages(project.services.map(\.image), archive: archive)
            let archiveData = try Data(contentsOf: archive)
            let manifest = DockerExportRenderer.manifest(for: project, imageArchiveSHA256: DockerExportRenderer.sha256(archiveData))
            let manifestData = try JSONEncoder.pretty.encode(manifest)
            try write(manifestData, to: staging.appendingPathComponent("manifest.json"))
            let sums =
                [
                    "\(DockerExportRenderer.sha256(composeData))  compose.yaml",
                    "\(DockerExportRenderer.sha256(manifestData))  manifest.json",
                    "\(DockerExportRenderer.sha256(readmeData))  README.md",
                    "\(DockerExportRenderer.sha256(archiveData))  images/images.tar",
                ].joined(separator: "\n") + "\n"
            try write(Data(sums.utf8), to: staging.appendingPathComponent("SHA256SUMS"))
            try fileManager.moveItem(at: staging, to: output)
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }
    }

    private static func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path(percentEncoded: false))
    }

    private static func saveImages(_ images: [String], archive: URL) throws {
        let executable = try nativeContainerExecutable()
        let process = Process()
        process.executableURL = executable
        process.arguments = ["image", "save", "--output", archive.path(percentEncoded: false)] + Array(Set(images)).sorted()
        process.standardError = FileHandle.standardError
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0, FileManager.default.fileExists(atPath: archive.path(percentEncoded: false)) else {
            throw ComposeCLIError.exportFailed("native image export failed with status \(process.terminationStatus)")
        }
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: archive.path(percentEncoded: false))
    }

    private static func nativeContainerExecutable() throws -> URL {
        if let configured = ProcessInfo.processInfo.environment["CONTAINER_COMPOSE_CONTAINER_BIN"], !configured.isEmpty {
            let url = URL(fileURLWithPath: configured).standardizedFileURL
            guard FileManager.default.isExecutableFile(atPath: url.path(percentEncoded: false)) else {
                throw ComposeCLIError.exportFailed("CONTAINER_COMPOSE_CONTAINER_BIN is not executable")
            }
            return url
        }
        var root = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        for _ in 0..<7 {
            let candidate = root.appendingPathComponent("bin/container")
            if FileManager.default.isExecutableFile(atPath: candidate.path(percentEncoded: false)) {
                return candidate
            }
            root.deleteLastPathComponent()
        }
        throw ComposeCLIError.exportFailed("cannot find sibling container executable; set CONTAINER_COMPOSE_CONTAINER_BIN")
    }

    private static let helpText = """
        Usage: container compose -f compose.yaml <config|export-docker> [--project-name NAME] [--output DIRECTORY]

        Commands:
          config        Validate and print redacted normalized configuration.
          export-docker Create a secret-free Docker Compose and OCI-image export.
                        Named-volume data is not included by this initial release.
        """
}

private enum ComposeCLIError: LocalizedError {
    case invalidUsage(String)
    case unavailable(String)
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidUsage(let message), .unavailable(let message), .exportFailed(let message): message
        }
    }
}

extension JSONEncoder {
    fileprivate static var pretty: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return encoder
    }
}
