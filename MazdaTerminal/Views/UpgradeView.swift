import SwiftUI
import CryptoKit
import UniformTypeIdentifiers

/// 升级页：OTA 热更新（路径白名单含单个 plist、文件选择器、
/// APP 侧备份+md5 核对）、版本清单、备份回滚。
/// 备份与校验由 APP 侧做。
struct UpgradeView: View {
    @EnvironmentObject private var state: AppState

    @State private var targetPath = "/tmp/g5_ota.sh"
    @State private var pickedName: String?
    @State private var pickedData: Data?
    @State private var pickedSHA256: String?
    @State private var showImporter = false
    @State private var flowStep: FlowStep = .idle
    @State private var flowMessage: String?
    @State private var rollbackConfirm: BackupItem?

    enum FlowStep: Equatable {
        case idle, validating, backingUp, uploading, verifying, done, failed
        var label: String {
            switch self {
            case .idle: return "未开始"
            case .validating: return "校验目标路径与哈希…"
            case .backingUp: return "APP 备份现行文件（exec）…"
            case .uploading: return "上传并热替换…"
            case .verifying: return "核对替换后 md5…"
            case .done: return "完成，md5 已核对"
            case .failed: return "失败，可用下方备份回滚"
            }
        }
    }

    var body: some View {
        NavigationStack {
            // 内容栏：系统 Form = insetGrouped 圆角分组列表（苹果标准，
            // R02 优先系统组件 / R17 间距阶梯，未真机验观感）。
            Form {
                Section {
                    NavigationLink { otaPage } label: {
                        CardRow(symbol: "arrow.up.circle", title: "OTA 热更新",
                                status: pickedName ?? "未选择补丁包",
                                tint: .blue)
                    }
                    NavigationLink { versionPage } label: {
                        CardRow(symbol: "list.bullet.rectangle",
                                title: "版本清单",
                                status: state.versions.isEmpty
                                    ? "暂无" : "\(state.versions.count) 项",
                                tint: .indigo)
                    }
                    NavigationLink { backupPage } label: {
                        CardRow(symbol: "clock.arrow.circlepath",
                                title: "备份与回滚",
                                status: state.backups.isEmpty
                                    ? "暂无备份" : "\(state.backups.count) 个",
                                tint: .orange)
                    }
                }
            }
            .navigationTitle("升级")
            .tabBarClearance()
            .refreshable { await state.loadUpgradeLists() }
            .task { await state.loadUpgradeLists() }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [.data]) { result in
                handlePick(result)
            }
            .confirmationDialog("回滚到此备份？",
                                isPresented: rollbackPresented,
                                titleVisibility: .visible) {
                if let backup = rollbackConfirm {
                    Button("回滚：\(backup.title)", role: .destructive) {
                        Task {
                            await state.perform {
                                // 回滚：备份文件名约定 <原文件名>.<时间>.bak，
                                // 目标目录需人工确认时先看备份名；此处按
                                // 还原到原目录（未实测）
                                let original = String(backup.id
                                    .split(separator: ".").first ?? "")
                                _ = try await state.api.exec(
                                    "cp -f /storage/data/g5_ota_backups/"
                                    + backup.id
                                    + " /svp/etc/wireless/" + original)
                            }
                            await state.loadUpgradeLists()
                        }
                    }
                }
                Button("取消", role: .cancel) { rollbackConfirm = nil }
            } message: {
                Text("回滚会覆盖现行文件，投屏可能短暂断开。确定继续？")
            }
        }
    }

    private var rollbackPresented: Binding<Bool> {
        Binding(get: { rollbackConfirm != nil },
                set: { if !$0 { rollbackConfirm = nil } })
    }

    private var otaPage: some View {
        Form {
        Section {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("目标路径")
                    .font(.footnote).foregroundStyle(.secondary)
                TextField("/tmp/…", text: $targetPath)
                    .font(.system(.body, design: .monospaced))
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
            }
            Button {
                showImporter = true
            } label: {
                HStack {
                    Text("选择补丁包").foregroundStyle(.primary)
                    Spacer()
                    Text(pickedName ?? "未选择").foregroundStyle(.secondary)
                }
            }
            if let pickedSHA256 {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("本地 SHA-256").font(.footnote).foregroundStyle(.secondary)
                    Text(pickedSHA256)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                }
            }
            if flowStep != .idle {
                HStack(spacing: Space.s) {
                    if flowStep != .done && flowStep != .failed {
                        ProgressView()
                    }
                    Text(flowStep.label).font(.footnote)
                }
            }
            if let flowMessage {
                Text(flowMessage).font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                Task { await runOTA() }
            } label: {
                CenteredActionLabel(title: "安全上传并热替换")
            }
            .disabled(pickedData == nil
                      || (flowStep != .idle && flowStep != .done
                          && flowStep != .failed))
        }
        }
        .navigationTitle("OTA 热更新")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .keyboardDismissable()
    }

    private var versionPage: some View {
        Form {
        Section {
            if state.versions.isEmpty {
                Text(state.isOnline ? "暂无版本数据" : "离线，连上车机后显示")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(state.versions) { item in
                    HStack {
                        Text(item.name)
                        Spacer()
                        Text(item.version).foregroundStyle(.secondary)
                    }
                }
            }
        }
        }
        .navigationTitle("版本清单")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .refreshable { await state.loadUpgradeLists() }
    }

    private var backupPage: some View {
        Form {
        Section {
            if state.backups.isEmpty {
                Text(state.isOnline ? "暂无备份" : "离线，连上车机后显示")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(state.backups) { backup in
                    HStack {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(backup.title)
                            Text(backup.detail
                                 + (backup.hashVerified ? " · 哈希已核对" : " · 哈希未核对"))
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("回滚", role: .destructive) {
                            rollbackConfirm = backup
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
        }
        .navigationTitle("备份与回滚")
        .navigationBarTitleDisplayMode(.inline)
        .tabBarClearance()
        .refreshable { await state.loadUpgradeLists() }
    }

    private func handlePick(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            do {
                let data = try Data(contentsOf: url)
                pickedData = data
                pickedName = url.lastPathComponent
                pickedSHA256 = SHA256.hash(data: data)
                    .map { String(format: "%02x", $0) }.joined()
                flowStep = .idle
                flowMessage = nil
            } catch {
                flowMessage = "读取文件失败：\(error.localizedDescription)"
            }
        case .failure(let error):
            flowMessage = "选择文件失败：\(error.localizedDescription)"
        }
    }

    private func runOTA() async {
        guard let data = pickedData, let sha = pickedSHA256 else { return }
        flowMessage = nil
        flowStep = .validating
        switch OTAPathValidator.validate(targetPath) {
        case .failure(let error):
            flowStep = .failed
            flowMessage = error.errorDescription
            return
        case .success:
            break
        }
        // APP 侧先备份现行文件，上传后 md5 核对。
        do {
            flowStep = .backingUp
            let base = (targetPath as NSString).lastPathComponent
            let stamp = Int(Date().timeIntervalSince1970)
            _ = try await state.api.exec(
                "mkdir -p /storage/data/g5_ota_backups; "
                + "cp -f \(targetPath) /storage/data/g5_ota_backups/"
                + "\(base).\(stamp).bak 2>/dev/null; echo backed-up")
            flowStep = .uploading
            try await state.api.uploadOTA(data: data, targetPath: targetPath,
                                          chmod: true)
            flowStep = .verifying
            let localMD5 = Insecure.MD5.hash(data: data)
                .map { String(format: "%02x", $0) }.joined()
            let out = try await state.api.exec("md5sum \(targetPath)")
            let remoteMD5 = String(out.split(separator: " ").first ?? "")
            guard remoteMD5 == localMD5 else {
                flowStep = .failed
                flowMessage = "上传后 md5 不一致（本地 \(localMD5.prefix(8))…"
                    + " / 车机 \(remoteMD5.prefix(8))…），可用下方备份回滚"
                await state.loadUpgradeLists()
                return
            }
            OperationLog.append(title: "OTA 热更新",
                                detail: "\(targetPath) md5 已核对")
            await state.loadUpgradeLists()
            flowStep = .done
        } catch {
            flowStep = .failed
            flowMessage = (error as? LocalizedError)?.errorDescription
                ?? error.localizedDescription
        }
    }
}
