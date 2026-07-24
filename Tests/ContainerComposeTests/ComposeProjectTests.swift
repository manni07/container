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
import Foundation
import Testing

struct ComposeProjectTests {
    @Test func normalizesMinimalProjectAndRedactsValues() throws {
        let project = try ComposeDocumentLoader.load(
            yaml: """
                services:
                  app:
                    image: ghcr.io/example/app:1
                    environment:
                      TOKEN: topsecret
                """, projectName: "example")

        #expect(project.services.map(\.name) == ["app"])
        let output = ComposeNormalizer.redactedConfiguration(project)
        #expect(output.contains("TOKEN"))
        #expect(!output.contains("topsecret"))
    }

    @Test func rejectsUnsupportedFieldBeforePlanning() {
        #expect(throws: ComposeValidationError.self) {
            try ComposeDocumentLoader.load(
                yaml: """
                    services:
                      app:
                        image: alpine
                        privileged: true
                    """, projectName: "example")
        }
    }

    @Test func rejectsHostEnvironmentInterpolation() {
        #expect(throws: ComposeValidationError.self) {
            try ComposeDocumentLoader.load(
                yaml: """
                    services:
                      app:
                        image: alpine
                        environment:
                          API_KEY: ${API_KEY}
                    """, projectName: "example")
        }
    }

    @Test func rejectsDockerSocketMount() {
        #expect(throws: ComposeValidationError.self) {
            try ComposeDocumentLoader.load(
                yaml: """
                    services:
                      app:
                        image: alpine
                        volumes:
                          - /var/run/docker.sock:/var/run/docker.sock
                    """, projectName: "example")
        }
    }

    @Test func producesSecretFreeDockerExportWithExplicitVolumeLimit() throws {
        let project = try ComposeDocumentLoader.load(
            yaml: """
                services:
                  app:
                    image: ghcr.io/example/app:1
                    env_file:
                      - app.env
                    volumes:
                      - data:/var/lib/app
                    ports:
                      - 8080:8080
                volumes:
                  data: {}
                """, projectName: "example")

        let compose = try DockerExportRenderer.renderCompose(project)
        let manifest = DockerExportRenderer.manifest(for: project)
        #expect(compose.contains("ghcr.io/example/app:1"))
        #expect(compose.contains("app.env"))
        #expect(manifest.volumeData == ["data": "excluded"])
        #expect(DockerExportRenderer.readme().contains("volume\ndata is excluded"))
    }

    @Test func composeLabelsCannotBeOverridden() {
        #expect(throws: ComposeValidationError.self) {
            try ComposeDocumentLoader.load(
                yaml: """
                    services:
                      app:
                        image: alpine
                        labels:
                          com.apple.container.compose.project: attacker
                    """, projectName: "example")
        }
    }

    @Test func generatedLabelsAreExactAndStable() {
        #expect(
            ComposeNormalizer.labels(project: "example", service: "app") == [
                "com.apple.container.compose.managed": "true",
                "com.apple.container.compose.project": "example",
                "com.apple.container.compose.service": "app",
            ])
    }

    @Test func rejectsExternalResourceConfiguration() {
        #expect(throws: ComposeValidationError.self) {
            try ComposeDocumentLoader.load(
                yaml: """
                    services:
                      app:
                        image: alpine
                    volumes:
                      data:
                        external: true
                    """, projectName: "example")
        }
    }

    @Test func rejectsDanglingDependencyAndNetwork() {
        #expect(throws: ComposeValidationError.self) {
            try ComposeDocumentLoader.load(
                yaml: """
                    services:
                      app:
                        image: alpine
                        depends_on:
                          - missing
                        networks:
                          - private
                    """, projectName: "example")
        }
    }

    @Test func rejectsDependencyCycle() {
        #expect(throws: ComposeValidationError.self) {
            try ComposeDocumentLoader.load(
                yaml: """
                    services:
                      app:
                        image: alpine
                        depends_on:
                          - worker
                      worker:
                        image: alpine
                        depends_on:
                          - app
                    """, projectName: "example")
        }
    }

    @Test func manifestIncludesImageArchiveChecksum() throws {
        let project = try ComposeDocumentLoader.load(
            yaml: """
                services:
                  app:
                    image: alpine
                """, projectName: "example")
        let manifest = DockerExportRenderer.manifest(for: project, imageArchiveSHA256: "abc")
        #expect(manifest.imageArchiveSHA256 == "abc")
    }
}
