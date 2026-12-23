//
//  DRMDelegate.swift
//  Pods
//
//  Created by Khaled on 23/11/25.
//

import AVFoundation

class DRMLoaderDelegate: NSObject, AVAssetResourceLoaderDelegate {

    var certificate: String
    var licenseURL: URL

    private let headers: [String: String]

    init(certificate: String, license: URL, headers: [String: String] = [:]) {
        self.headers = headers
        self.certificate = certificate
        self.licenseURL = license
        super.init()
    }

    private func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(url: url)
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    private func fetch(_ request: URLRequest, stage: String) async throws -> Data {
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw URLError(.badServerResponse)
        }
        guard (200..<300).contains(http.statusCode), !data.isEmpty else {
            throw NSError(
                domain: "dev.khaled.kvideo.fairplay",
                code: http.statusCode,
                userInfo: [NSLocalizedDescriptionKey:
                    "FairPlay \(stage) response invalid (HTTP \(http.statusCode))"]
            )
        }
        return data
    }

    func getContentKeyAsync(requestBytes: Data) async throws -> Data {
        var request = makeRequest(url: licenseURL)
        request.httpMethod = "POST"
        request.setValue(
            "application/octet-stream",
            forHTTPHeaderField: "Content-Type"
        )
        request.httpBody = requestBytes

        return try await fetch(request, stage: "license")
    }

    func getCertificateAsync() async throws -> Data {
        let prefix = certificate.prefix(8).lowercased()
        if prefix.hasPrefix("http://") || prefix == "https://" {
            guard let url = URL(string: certificate), url.host?.isEmpty == false else {
                throw URLError(.badURL)
            }
            return try await fetch(makeRequest(url: url), stage: "certificate")
        }

        guard let data = Data(base64Encoded: certificate) else {
            throw NSError(
                domain: NSURLErrorDomain,
                code: NSURLErrorClientCertificateRejected
            )
        }
        return data
    }

    // MARK: - AVAssetResourceLoaderDelegate - This is the entrypoint for FairPlay
    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest:
            AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let assetURI = loadingRequest.request.url else { return false }
        guard assetURI.scheme == "skd" else { return false }

        Task {
            do {
                let certificate = try await getCertificateAsync()

                let spcData = try loadingRequest.streamingContentKeyRequestData(
                    forApp: certificate,
                    contentIdentifier: assetURI.absoluteString.data(
                        using: .utf8
                    )!
                )

                let ckc = try await getContentKeyAsync(requestBytes: spcData)

                loadingRequest.dataRequest?.respond(with: ckc)
                loadingRequest.finishLoading()
            } catch {
                print("DRM Error: \(error)")
                loadingRequest.finishLoading(with: error)
            }
        }
        return true
    }

    // MARK: - AVAssetResourceLoaderDelegate - same as initial request
    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForRenewalOfRequestedResource renewalRequest:
            AVAssetResourceRenewalRequest
    ) -> Bool {
        return self.resourceLoader(
            resourceLoader,
            shouldWaitForLoadingOfRequestedResource: renewalRequest
        )
    }
}
