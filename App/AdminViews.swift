// =============================================================================
// SYNWAVE - AdminViews.swift
// Copyright (C) 2026 JuanenRac (Electro Hobby 3D) <electrohobby3d@gmail.com>
// GPL-3.0-or-later - see LICENSE
// =============================================================================
// Updates and backup, for the roles the server allows. An installation or a return is confirmed twice.

import SwiftUI
import SynwaveCore
import UniformTypeIdentifiers

struct UpdatesPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountController
    @State private var question: Question?

    var body: some View {
        let strings = model.strings
        VStack(spacing: 10) {
            Button(strings["refresh"]) { Task { await account.refreshUpdates() } }.buttonStyle(OutlineButton()).disabled(account.busy)
            if let status = account.updates { content(status) }
        }
        .task(id: account.session?.token) { await account.refreshUpdates() }
        .asking($question, strings)
        .onChange(of: account.order) { order in
            guard let order else { return }
            let again = order.plan.map { strings("install_again", $0.component, $0.version) }
                ?? strings("roll_back_again", order.component)
            question = Question(text: again, yes: { Task { await account.confirmOrder() } }, no: { account.dropOrder() })
        }
    }

    @ViewBuilder private func content(_ status: UpdateStatus) -> some View {
        let strings = model.strings
        let mayInstall = account.rights.contains(.installUpdates)
        let free = !account.busy && !status.busy
        if !status.enabled || (!status.github && !status.upload) { Para(strings["updates_off"]) }
        if status.busy { Para(strings["updates_busy"]) }
        ForEach(status.programs, id: \.id) { program in
            Para(strings("program_version", program.id, program.installed ?? "-"))
            HStack {
                if status.github && account.rights.contains(.checkUpdates) {
                    Button(strings["check_github"]) { Task { await account.check(program.id) } }.disabled(!free)
                }
                if mayInstall && program.canRestore {
                    Button(strings["roll_back"]) {
                        question = Question(
                            text: strings("roll_back_confirm", program.id), yes: { Task { await account.rollback(program.id) } })
                    }
                    .disabled(!free)
                }
            }
            .buttonStyle(OutlineButton())
        }
        if let plan = status.plan {
            Para(strings("plan", plan.component, plan.current ?? "-", plan.version))
            if mayInstall && plan.installable {
                Button(strings["install"]) {
                    question = Question(
                        text: strings("install_confirm", plan.component, plan.version), yes: { Task { await account.install() } })
                }
                .buttonStyle(FilledButton())
                .disabled(!free)
            }
            if !plan.installable { Para(strings["not_installable"]) }
        }
        if let report = status.report { Para(strings("last_update", report)) }
        if mayInstall && status.upload { PackageUpload(free: free) }
    }
}

private struct Picked {
    let file: URL
    let name: String
    let size: Int
}

private struct PackageUpload: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountController
    @State private var package: Picked?
    @State private var signature = ""
    @State private var choosingPackage = false
    @State private var choosingSignature = false
    let free: Bool

    var body: some View {
        let strings = model.strings
        VStack(spacing: 10) {
            Button(strings["choose_package"]) { choosingPackage = true }
                .buttonStyle(OutlineButton())
                .fileImporter(isPresented: $choosingPackage, allowedContentTypes: [.data]) { result in
                    package = (try? result.get()).flatMap(copy)
                }
            Button(strings["choose_signature"]) { choosingSignature = true }
                .buttonStyle(OutlineButton())
                .fileImporter(isPresented: $choosingSignature, allowedContentTypes: [.data]) { result in
                    signature = (try? result.get()).flatMap(readSignature) ?? ""
                }
            if let package {
                Para(package.name)
                if let component = componentOfPackage(package.name), package.size > 0, package.size <= packageMaxBytes {
                    Button(strings["upload_package"]) {
                        let upload = Upload(component: component, fileName: package.name, signature: signature, file: package.file)
                        Task { await account.upload(upload) }
                    }
                    .buttonStyle(FilledButton())
                    .disabled(!free || signature.isEmpty)
                } else {
                    Para(strings["wrong_package"])
                }
            }
        }
    }

    /// The file chosen is only readable for a moment: what will be sent is a copy of it, when it can be a package.
    private func copy(_ source: URL) -> Picked? {
        let opened = source.startAccessingSecurityScopedResource()
        defer { if opened { source.stopAccessingSecurityScopedResource() } }
        let name = source.lastPathComponent
        guard let size = try? source.resourceValues(forKeys: [.fileSizeKey]).fileSize else { return nil }
        let made = FileManager.default.temporaryDirectory.appendingPathComponent("package.tgz")
        try? FileManager.default.removeItem(at: made)
        if componentOfPackage(name) != nil && size <= packageMaxBytes {
            guard (try? FileManager.default.copyItem(at: source, to: made)) != nil else { return nil }
        }
        return Picked(file: made, name: name, size: size)
    }

    private func readSignature(_ source: URL) -> String? {
        let opened = source.startAccessingSecurityScopedResource()
        defer { if opened { source.stopAccessingSecurityScopedResource() } }
        guard let handle = try? FileHandle(forReadingFrom: source) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: signatureMaxBytes + 1), data.count <= signatureMaxBytes else { return nil }
        return String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct BackupFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

struct BackupPage: View {
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var account: AccountController
    @State private var passphrase = ""
    @State private var again = ""
    @State private var saving = false
    @State private var saved: Bool?

    var body: some View {
        let strings = model.strings
        VStack(spacing: 10) {
            Para(strings["backup_note"])
            SecretField(label: strings["passphrase"], value: $passphrase, hint: strings("passphrase_hint", String(passphraseMin)))
            SecretField(label: strings["passphrase_again"], value: $again)
            Button(strings["make_backup"]) {
                let chosen = passphrase
                saved = nil
                passphrase = ""
                again = ""
                Task { await account.makeBackup(chosen) }
            }
            .buttonStyle(FilledButton())
            .disabled(account.busy || passphrase.count < passphraseMin || passphrase != again)
            if account.backup != nil {
                Button(strings["save_backup"]) { saving = true }.buttonStyle(FilledButton())
            }
            if let saved { Para(strings[saved ? "backup_saved" : "backup_not_saved"]) }
        }
        .fileExporter(
            isPresented: $saving, document: BackupFile(text: account.backup ?? ""), contentType: .json,
            defaultFilename: "\(systemPrefix)-backup.json"
        ) { result in
            saved = (try? result.get()) != nil
            if saved == true { account.backupSaved() }
        }
    }
}
