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

import CryptoKit
import Foundation
import Yams

public struct DockerExportManifest: Codable, Sendable, Equatable {
    public let schemaVersion: Int
    public let project: String
    public let images: [String]
    public let volumeData: [String: String]
    public let imageArchiveSHA256: String?

    public init(project: String, images: [String], volumes: [String], imageArchiveSHA256: String? = nil) {
        self.schemaVersion = 1
        self.project = project
        self.images = images.sorted()
        self.volumeData = Dictionary(uniqueKeysWithValues: volumes.sorted().map { ($0, "excluded") })
        self.imageArchiveSHA256 = imageArchiveSHA256
    }
}

public enum DockerExportRenderer {
    public static func renderCompose(_ project: ComposeProject) throws -> String {
        var services: [String: Any] = [:]
        for service in project.services {
            if !service.volumes.isEmpty, service.volumes.contains(where: { $0.split(separator: ":").first.map(String.init).map { !project.volumes.contains($0) } ?? true }) {
                throw ComposeValidationError.invalidDocument("service \(service.name) references an undeclared volume")
            }
            var rendered: [String: Any] = ["image": service.image]
            if !service.command.isEmpty { rendered["command"] = service.command }
            if !service.entrypoint.isEmpty { rendered["entrypoint"] = service.entrypoint }
            if let workingDirectory = service.workingDirectory { rendered["working_dir"] = workingDirectory }
            if !service.envFiles.isEmpty { rendered["env_file"] = service.envFiles }
            if !service.ports.isEmpty { rendered["ports"] = service.ports }
            if !service.volumes.isEmpty { rendered["volumes"] = service.volumes }
            if !service.networks.isEmpty { rendered["networks"] = service.networks }
            if !service.labels.isEmpty { rendered["labels"] = service.labels }
            if !service.dependsOn.isEmpty { rendered["depends_on"] = service.dependsOn }
            if !service.profiles.isEmpty { rendered["profiles"] = service.profiles }
            services[service.name] = rendered
        }
        var document: [String: Any] = ["name": project.name, "services": services]
        if !project.networks.isEmpty {
            document["networks"] = Dictionary(uniqueKeysWithValues: project.networks.map { ($0, [String: Any]()) })
        }
        if !project.volumes.isEmpty {
            document["volumes"] = Dictionary(uniqueKeysWithValues: project.volumes.map { ($0, [String: Any]()) })
        }
        return try Yams.dump(object: document, sortKeys: true)
    }

    public static func manifest(for project: ComposeProject, imageArchiveSHA256: String? = nil) -> DockerExportManifest {
        DockerExportManifest(
            project: project.name,
            images: project.services.map(\.image),
            volumes: project.volumes,
            imageArchiveSHA256: imageArchiveSHA256
        )
    }

    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func readme() -> String {
        """
        # Docker restore

        This export contains Compose configuration and images only. Named-volume
        data is excluded and environment-file values were not copied.

        ```sh
        docker image load -i images/images.tar
        docker compose -f compose.yaml config
        docker compose -f compose.yaml up -d --pull never
        ```
        """
    }
}
