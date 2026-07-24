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

import Foundation
import Yams

public enum ComposeValidationError: Error, Equatable, LocalizedError {
    case invalidDocument(String)
    case unsupported(path: String, remediation: String)

    public var errorDescription: String? {
        switch self {
        case .invalidDocument(let message): message
        case .unsupported(let path, let remediation): "\(path) is unsupported: \(remediation)"
        }
    }
}

public struct ComposeService: Sendable, Equatable {
    public let name: String
    public let image: String
    public let command: [String]
    public let entrypoint: [String]
    public let workingDirectory: String?
    public let environment: [String: String]
    public let envFiles: [String]
    public let ports: [String]
    public let volumes: [String]
    public let networks: [String]
    public let labels: [String: String]
    public let dependsOn: [String]
    public let profiles: [String]

    public init(
        name: String,
        image: String,
        command: [String] = [],
        entrypoint: [String] = [],
        workingDirectory: String? = nil,
        environment: [String: String] = [:],
        envFiles: [String] = [],
        ports: [String] = [],
        volumes: [String] = [],
        networks: [String] = [],
        labels: [String: String] = [:],
        dependsOn: [String] = [],
        profiles: [String] = []
    ) {
        self.name = name
        self.image = image
        self.command = command
        self.entrypoint = entrypoint
        self.workingDirectory = workingDirectory
        self.environment = environment
        self.envFiles = envFiles
        self.ports = ports
        self.volumes = volumes
        self.networks = networks
        self.labels = labels
        self.dependsOn = dependsOn
        self.profiles = profiles
    }
}

public struct ComposeProject: Sendable, Equatable {
    public let name: String
    public let services: [ComposeService]
    public let networks: [String]
    public let volumes: [String]

    public init(name: String, services: [ComposeService], networks: [String], volumes: [String]) {
        self.name = name
        self.services = services.sorted { $0.name < $1.name }
        self.networks = networks.sorted()
        self.volumes = volumes.sorted()
    }
}

public enum ComposeDocumentLoader {
    public static func load(yaml: String, projectName: String) throws -> ComposeProject {
        try validateIdentifier(projectName, path: "project name")
        guard yaml.utf8.count <= 1_048_576 else {
            throw ComposeValidationError.invalidDocument("Compose document exceeds 1 MiB")
        }
        guard let root = try Yams.load(yaml: yaml) as? [String: Any] else {
            throw ComposeValidationError.invalidDocument("Compose document must be a mapping")
        }
        let rootKeys: Set<String> = ["name", "version", "services", "networks", "volumes"]
        try rejectUnknown(root, allowed: rootKeys, path: "root")
        guard let servicesMap = root["services"] as? [String: Any], !servicesMap.isEmpty else {
            throw ComposeValidationError.invalidDocument("services must be a non-empty mapping")
        }
        guard servicesMap.count <= 1_000 else {
            throw ComposeValidationError.invalidDocument("services exceeds the maximum of 1000")
        }
        let services = try servicesMap.map { name, value in
            try parseService(name: name, value: value)
        }
        let networks = try parseResourceNames(root["networks"], path: "networks")
        let volumes = try parseResourceNames(root["volumes"], path: "volumes")
        try validateReferences(services: services, networks: networks)
        return ComposeProject(
            name: projectName,
            services: services,
            networks: networks,
            volumes: volumes
        )
    }

    private static func parseService(name: String, value: Any) throws -> ComposeService {
        try validateIdentifier(name, path: "service \(name)")
        guard let service = value as? [String: Any] else {
            throw ComposeValidationError.invalidDocument("services.\(name) must be a mapping")
        }
        let allowed: Set<String> = [
            "image", "command", "entrypoint", "working_dir", "environment", "env_file", "ports",
            "volumes", "networks", "labels", "depends_on", "profiles", "build",
        ]
        try rejectUnknown(service, allowed: allowed, path: "services.\(name)")
        guard let image = service["image"] as? String, !image.isEmpty else {
            throw ComposeValidationError.invalidDocument("services.\(name).image must be a non-empty string")
        }
        if service["build"] != nil {
            throw ComposeValidationError.unsupported(
                path: "services.\(name).build",
                remediation: "build support requires the native build executor and is not available in this release"
            )
        }
        return try ComposeService(
            name: name,
            image: image,
            command: parseStringList(service["command"], path: "services.\(name).command"),
            entrypoint: parseStringList(service["entrypoint"], path: "services.\(name).entrypoint"),
            workingDirectory: service["working_dir"] as? String,
            environment: try parseEnvironment(service["environment"], path: "services.\(name).environment"),
            envFiles: try parseSafePaths(service["env_file"], path: "services.\(name).env_file"),
            ports: try parsePorts(service["ports"], path: "services.\(name).ports"),
            volumes: try parseVolumes(service["volumes"], path: "services.\(name).volumes"),
            networks: try parseStringList(service["networks"], path: "services.\(name).networks"),
            labels: try parseLabels(service["labels"], path: "services.\(name).labels"),
            dependsOn: try parseDependsOn(service["depends_on"], path: "services.\(name).depends_on"),
            profiles: try parseStringList(service["profiles"], path: "services.\(name).profiles")
        )
    }

    private static func parseResourceNames(_ value: Any?, path: String) throws -> [String] {
        guard let value else { return [] }
        guard let resources = value as? [String: Any] else {
            throw ComposeValidationError.invalidDocument("\(path) must be a mapping")
        }
        return try resources.map { name, configuration in
            try validateIdentifier(name, path: "\(path).\(name)")
            guard let configuration = configuration as? [String: Any], configuration.isEmpty else {
                throw ComposeValidationError.unsupported(path: "\(path).\(name)", remediation: "resource configuration and external resources are not supported")
            }
            return name
        }
    }

    private static func parseEnvironment(_ value: Any?, path: String) throws -> [String: String] {
        guard let value else { return [:] }
        guard let environment = value as? [String: Any] else {
            throw ComposeValidationError.unsupported(path: path, remediation: "use explicit key/value mappings; inherited variables are unsafe")
        }
        return try environment.reduce(into: [:]) { result, item in
            guard let string = item.value as? String else {
                throw ComposeValidationError.invalidDocument("\(path).\(item.key) must be a string")
            }
            guard !string.contains("${") else {
                throw ComposeValidationError.unsupported(path: "\(path).\(item.key)", remediation: "provide an explicit value instead of host interpolation")
            }
            result[item.key] = string
        }
    }

    private static func parseLabels(_ value: Any?, path: String) throws -> [String: String] {
        guard let value else { return [:] }
        guard let labels = value as? [String: Any] else {
            throw ComposeValidationError.invalidDocument("\(path) must be a mapping")
        }
        return try labels.reduce(into: [:]) { result, item in
            guard let string = item.value as? String else {
                throw ComposeValidationError.invalidDocument("\(path).\(item.key) must be a string")
            }
            guard !item.key.hasPrefix("com.apple.container.compose.") else {
                throw ComposeValidationError.unsupported(path: "\(path).\(item.key)", remediation: "the compose label namespace is reserved")
            }
            result[item.key] = string
        }
    }

    private static func parseSafePaths(_ value: Any?, path: String) throws -> [String] {
        let paths = try parseStringList(value, path: path)
        for candidate in paths where candidate.hasPrefix("/") || candidate.split(separator: "/").contains("..") {
            throw ComposeValidationError.unsupported(path: path, remediation: "env_file paths must remain inside the Compose project")
        }
        return paths
    }

    private static func parsePorts(_ value: Any?, path: String) throws -> [String] {
        let ports = try parseStringList(value, path: path)
        for port in ports {
            let protocolParts = port.split(separator: "/", maxSplits: 1, omittingEmptySubsequences: false)
            guard protocolParts.count <= 2, protocolParts.dropFirst().allSatisfy({ $0 == "tcp" || $0 == "udp" }) else {
                throw ComposeValidationError.unsupported(path: path, remediation: "only tcp or udp port mappings are supported")
            }
            let fields = protocolParts[0].split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count == 2, fields.allSatisfy({ UInt16($0) != nil }) else {
                throw ComposeValidationError.unsupported(path: path, remediation: "use numeric host:container port mappings")
            }
        }
        return ports
    }

    private static func parseVolumes(_ value: Any?, path: String) throws -> [String] {
        let volumes = try parseStringList(value, path: path)
        for volume in volumes {
            if volume.contains("docker.sock") {
                throw ComposeValidationError.unsupported(path: path, remediation: "Docker socket mounts are prohibited")
            }
            let fields = volume.split(separator: ":", omittingEmptySubsequences: false)
            guard fields.count >= 2, !fields[0].isEmpty, fields[1].hasPrefix("/") else {
                throw ComposeValidationError.unsupported(path: path, remediation: "only named-volume target mappings are supported")
            }
            guard !fields[0].hasPrefix("/") && !fields[0].contains("..") else {
                throw ComposeValidationError.unsupported(path: path, remediation: "bind mounts are not supported in this release")
            }
            guard fields.count <= 3, fields.dropFirst(2).allSatisfy({ $0 == "ro" || $0 == "rw" }) else {
                throw ComposeValidationError.unsupported(path: path, remediation: "only ro or rw named-volume modes are supported")
            }
        }
        return volumes
    }

    private static func parseDependsOn(_ value: Any?, path: String) throws -> [String] {
        guard let value else { return [] }
        guard let values = value as? [Any] else {
            throw ComposeValidationError.unsupported(path: path, remediation: "use the short list form until native DNS is proven")
        }
        return try values.enumerated().map { index, value in
            guard let service = value as? String else {
                throw ComposeValidationError.invalidDocument("\(path)[\(index)] must be a string")
            }
            return service
        }
    }

    private static func parseStringList(_ value: Any?, path: String) throws -> [String] {
        guard let value else { return [] }
        guard let values = value as? [Any] else {
            throw ComposeValidationError.unsupported(path: path, remediation: "use the explicit list form")
        }
        return try values.enumerated().map { index, value in
            guard let string = value as? String else {
                throw ComposeValidationError.invalidDocument("\(path)[\(index)] must be a string")
            }
            return string
        }
    }

    private static func rejectUnknown(_ values: [String: Any], allowed: Set<String>, path: String) throws {
        for key in values.keys.sorted() where !allowed.contains(key) {
            throw ComposeValidationError.unsupported(path: "\(path).\(key)", remediation: "remove it or use a supported v0.1 field")
        }
    }

    private static func validateReferences(services: [ComposeService], networks: [String]) throws {
        let names = Set(services.map(\.name))
        for service in services {
            for dependency in service.dependsOn where !names.contains(dependency) {
                throw ComposeValidationError.invalidDocument("services.\(service.name).depends_on references unknown service \(dependency)")
            }
            for network in service.networks where !networks.contains(network) {
                throw ComposeValidationError.invalidDocument("services.\(service.name).networks references undeclared network \(network)")
            }
        }
        var visited = Set<String>()
        var active = Set<String>()
        let dependencies = Dictionary(uniqueKeysWithValues: services.map { ($0.name, $0.dependsOn) })
        func visit(_ name: String) throws {
            if active.contains(name) {
                throw ComposeValidationError.invalidDocument("depends_on cycle includes \(name)")
            }
            guard visited.insert(name).inserted else { return }
            active.insert(name)
            for dependency in dependencies[name] ?? [] { try visit(dependency) }
            active.remove(name)
        }
        for name in names { try visit(name) }
    }

    private static func validateIdentifier(_ value: String, path: String) throws {
        guard value.range(of: "^[a-z0-9][a-z0-9-]{0,62}$", options: .regularExpression) != nil else {
            throw ComposeValidationError.invalidDocument("\(path) must be a lowercase DNS-safe identifier")
        }
    }
}

public enum ComposeNormalizer {
    public static func redactedConfiguration(_ project: ComposeProject) -> String {
        project.services.map { service in
            let names = service.environment.keys.sorted().joined(separator: ",")
            return "\(service.name): image=\(service.image) environment=[\(names)]"
        }.joined(separator: "\n")
    }

    public static func labels(project: String, service: String) -> [String: String] {
        [
            "com.apple.container.compose.project": project,
            "com.apple.container.compose.service": service,
            "com.apple.container.compose.managed": "true",
        ]
    }
}
