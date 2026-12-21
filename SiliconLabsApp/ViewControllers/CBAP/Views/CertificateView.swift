import SwiftUI
import UniformTypeIdentifiers

struct CertificateView: View {
    @StateObject private var vm = CertificateViewModel()
    @State private var showTypePicker = false
    @State private var showDocPicker = false
    @State private var showSetDefaultAlert = false
    @State private var showDeleteAlert = false
    @State private var showImportError = false
    @State private var importErrorMessage = ""
    @State private var selectedItem: CertificateItem?
    @State private var pendingType: CertType?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                // Header
                CBAPCard {
                    HStack(spacing: 10) {
                        Image(systemName: "doc.badge.plus")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundColor(CBAPStyle.startAdvBlue)
                        Text("\(vm.items.count) certificate\(vm.items.count == 1 ? "" : "s")")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(CBAPStyle.title)
                        Spacer(minLength: 0)
                    }
                    Text("Demo certificates are already included. Add your own file and set it as the default to use it instead.")
                        .font(.system(size: 13))
                        .foregroundColor(CBAPStyle.titleSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                // Certificate rows
                ForEach(vm.items) { item in
                    CBAPCard {
                        certRowContent(item: item)
                    }
                }

                // Add Certificate
                CBAPCard {
                    Button { showTypePicker = true } label: {
                        Text("Add Certificate")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(CBAPStyle.startAdvBlue)
                            .foregroundColor(.white)
                            .cornerRadius(10)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .cbapScreenBackground()
        .onAppear {
            // Reload persisted imports / deletes / defaults (no silent re-seed of deleted bundled files).
            vm.reloadFromLocal()
        }
        .confirmationDialog("Add Certificate", isPresented: $showTypePicker) {
            ForEach(CertType.allCases) { type in
                Button(type.displayName) {
                    pendingType = type
                    showDocPicker = true
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Choose certificate type (PEM files only)")
        }
        .sheet(isPresented: $showDocPicker) {
            DocumentPickerWrapper(allowedTypes: Self.pemContentTypes) { url in
                guard let type = pendingType else { return }
                addCertificate(url: url, type: type)
                pendingType = nil
            }
        }
        .alert("Certificate import failed", isPresented: $showImportError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(importErrorMessage)
        }
        .overlay {
            if showSetDefaultAlert, let item = selectedItem {
                setDefaultConfirmDialog(for: item)
            } else if showDeleteAlert, let item = selectedItem {
                deleteConfirmDialog(for: item)
            }
        }
    }

    /// Custom alert so "Confirm" uses default text color (not accent red).
    @ViewBuilder
    private func setDefaultConfirmDialog(for item: CertificateItem) -> some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture {
                    showSetDefaultAlert = false
                    selectedItem = nil
                }

            VStack(spacing: 0) {
                Text("Set default certificate")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.appPrimaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
                    .padding(.horizontal, 16)

                Text("Use \(item.type.displayName): \(item.name)?")
                    .font(.system(size: 13))
                    .foregroundColor(CBAPStyle.titleSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 18)

                Divider()

                HStack(spacing: 0) {
                    Button {
                        showSetDefaultAlert = false
                        selectedItem = nil
                    } label: {
                        Text("Cancel")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundColor(CBAPStyle.startAdvBlue)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)

                    Divider().frame(height: 44)

                    Button {
                        vm.setDefault(item)
                        showSetDefaultAlert = false
                        selectedItem = nil
                    } label: {
                        Text("Confirm")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.appPrimaryText)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(UIColor.systemBackground))
            )
            .padding(.horizontal, 40)
        }
    }

    /// Same layout as set-default dialog; only button colors differ.
    @ViewBuilder
    private func deleteConfirmDialog(for item: CertificateItem) -> some View {
        ZStack {
            Color.black.opacity(0.35)
                .ignoresSafeArea()
                .onTapGesture {
                    showDeleteAlert = false
                    selectedItem = nil
                }

            VStack(spacing: 0) {
                Text("Delete certificate")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundColor(.appPrimaryText)
                    .multilineTextAlignment(.center)
                    .padding(.top, 20)
                    .padding(.horizontal, 16)

                Text("Remove \(item.name)? This cannot be undone.")
                    .font(.system(size: 13))
                    .foregroundColor(CBAPStyle.titleSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.top, 8)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 18)

                Divider()

                HStack(spacing: 0) {
                    Button {
                        showDeleteAlert = false
                        selectedItem = nil
                    } label: {
                        Text("Cancel")
                            .font(.system(size: 17, weight: .regular))
                            .foregroundColor(CBAPStyle.maroon)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)

                    Divider().frame(height: 44)

                    Button {
                        vm.remove(item)
                        showDeleteAlert = false
                        selectedItem = nil
                    } label: {
                        Text("Delete")
                            .font(.system(size: 17, weight: .semibold))
                            .foregroundColor(.appPrimaryBrand)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color(UIColor.systemBackground))
            )
            .padding(.horizontal, 40)
        }
    }

    @ViewBuilder
    private func certRowContent(item: CertificateItem) -> some View {
        HStack(alignment: .center, spacing: 12) {
            // Leading status (default = green check)
            Image(systemName: item.isDefault ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 22))
                .foregroundColor(item.isDefault ? CBAPStyle.statusIcon : Color.secondary.opacity(0.45))

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(CBAPStyle.title)
                    .lineLimit(1)
                Text(item.isBundled ? "\(item.type.displayName) · Bundled" : item.type.displayName)
                    .font(.system(size: 13))
                    .foregroundColor(CBAPStyle.titleSecondary)
            }

            Spacer(minLength: 0)

            Menu {
                Button("Set as default") {
                    selectedItem = item
                    showSetDefaultAlert = true
                }
                // Bundled demo certs stay visible but Delete is disabled.
                Button("Delete", role: .destructive) {
                    selectedItem = item
                    showDeleteAlert = true
                }
                .disabled(item.isBundled)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundColor(CBAPStyle.titleSecondary)
                    .frame(width: 32, height: 32)
                    .contentShape(Rectangle())
            }
        }
    }

    private static var pemContentTypes: [UTType] {
        var types: [UTType] = [.x509Certificate, .plainText, .data]
        if let pem = UTType(filenameExtension: "pem") {
            types.insert(pem, at: 0)
        }
        return types
    }

    /// Import only — no chain validation here (validation runs when leaving to Home).
    private func addCertificate(url: URL, type: CertType) {
        let name = url.lastPathComponent
        guard name.lowercased().hasSuffix(".pem") || url.pathExtension.lowercased() == "pem" else {
            importErrorMessage = "Only PEM files (.pem) can be imported."
            showImportError = true
            return
        }
        let id = UUID()
        guard let stored = CertificatePersistence.storeImportedPEM(from: url, id: id) else {
            importErrorMessage = "Could not save the selected PEM file."
            showImportError = true
            return
        }
        let item = CertificateItem(
            id: id,
            type: type,
            name: name,
            sizeBytes: stored.size,
            isDefault: false,
            storedRelativePath: stored.relativePath
        )
        vm.add(item)
    }
}

// MARK: - Document Picker wrapper

struct DocumentPickerWrapper: UIViewControllerRepresentable {
    let allowedTypes: [UTType]
    let onPick: (URL) -> Void

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: allowedTypes, asCopy: false)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ vc: UIDocumentPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    class Coordinator: NSObject, UIDocumentPickerDelegate {
        let onPick: (URL) -> Void
        init(onPick: @escaping (URL) -> Void) { self.onPick = onPick }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            guard let url = urls.first else { return }
            onPick(url)
        }
    }
}
