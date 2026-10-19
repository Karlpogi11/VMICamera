import SwiftUI

struct SetupView: View {
    @EnvironmentObject var session: VMISession
    @Environment(\.dismiss) private var dismiss
    let fixedMainFolder: String?

    @State private var showAddMainFolder = false
    @State private var showCaptureSettings = false
    @State private var showQRScanner = false
    @State private var newFolderName = ""
    @StateObject private var scanner = QRScannerController()
    @FocusState private var focusedField: Field?
    @AppStorage(CapturePreferenceKeys.imageSize) private var captureImageSizeRaw = CaptureImageSizeOption.below500kb.rawValue

    enum Field { case ar, label, newFolder }

    init(fixedMainFolder: String? = nil) {
        self.fixedMainFolder = fixedMainFolder
    }

    private var resolvedMainFolder: String {
        let locked = fixedMainFolder?.trimmingCharacters(in: .whitespaces) ?? ""
        return locked.isEmpty ? session.mainFolder : locked
    }

    private var isMainFolderLocked: Bool {
        !resolvedMainFolder.isEmpty && fixedMainFolder != nil
    }

    private var folderBaseName: String {
        session.captureFolderName(reference: session.arNumber, label: session.captureLabel)
    }

    private var plannedFolderPath: String {
        session.folderPathComponents(
            mainFolder: resolvedMainFolder,
            category: session.selectedCategoryForNewFolder,
            date: session.captureDate,
            arNumber: session.arNumber.isEmpty ? "Reference" : session.arNumber,
            label: session.captureLabel
        ).joined(separator: " / ")
    }

    var canStart: Bool {
        !session.arNumber.trimmingCharacters(in: .whitespaces).isEmpty &&
        !resolvedMainFolder.isEmpty &&
        session.availableCategoryCodes.contains(session.selectedCategoryForNewFolder ?? "")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 20) {
                        VStack(spacing: 4) {
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text("VMI Camera")
                                    .font(.system(size: 28, weight: .bold, design: .rounded))
                                Text("by karl")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .baselineOffset(6)
                            }
                            Text("Set up session before capturing")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.top, 12)

                        card {
                            Label("Reference / AR", systemImage: "number")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            HStack(spacing: 8) {
                                TextField("e.g. 20012345 or box documents", text: $session.arNumber)
                                    .font(.system(size: 17, weight: .medium, design: .monospaced))
                                    .textInputAutocapitalization(.characters)
                                    .focused($focusedField, equals: .ar)
                                    .padding(.vertical, 2)

                                Button {
                                    focusedField = nil
                                    showQRScanner = true
                                } label: {
                                    Image(systemName: "qrcode.viewfinder")
                                        .font(.system(size: 17, weight: .semibold))
                                        .foregroundStyle(.white.opacity(0.9))
                                        .frame(width: 34, height: 34)
                                        .background(.black.opacity(0.75))
                                        .clipShape(Circle())
                                }
                                .accessibilityLabel("Scan QR code")
                                .accessibilityIdentifier("setupScanQR")
                            }
                        }

                        card {
                            Label("Part / Description (Optional)", systemImage: "tag")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            TextField("e.g. DOA, Part 2, documents", text: $session.captureLabel)
                                .font(.system(size: 17, weight: .medium))
                                .textInputAutocapitalization(.words)
                                .focused($focusedField, equals: .label)
                                .padding(.vertical, 2)
                        }

                        card {
                            Label("Capture Date", systemImage: "calendar")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            DatePicker("", selection: $session.captureDate, displayedComponents: .date)
                                .labelsHidden()
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        card {
                            HStack(alignment: .top, spacing: 10) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Label("Capture Settings", systemImage: "slider.horizontal.3")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text("Size: \(selectedImageSize.title)")
                                        .font(.subheadline.weight(.semibold))
                                    Text("Capture is locked to fast mode.")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                Button("Edit") {
                                    showCaptureSettings = true
                                }
                                .font(.subheadline.weight(.semibold))
                            }
                        }

                        if !session.arNumber.isEmpty {
                            HStack(spacing: 6) {
                                Image(systemName: "doc.text")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("Files will be named: \(session.baseFileName)_1, _2 …")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        }

                        if isMainFolderLocked {
                            card {
                                Label("Main Folder", systemImage: "folder.fill")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(resolvedMainFolder)
                                    .font(.system(size: 16, weight: .semibold))
                            }
                        } else {
                            folderSection(
                                title: "Main Folder",
                                icon: "folder.fill",
                                items: session.savedMainFolders,
                                selected: $session.mainFolder,
                                showAdd: $showAddMainFolder
                            )
                        }

                        card {
                            Label("Category", systemImage: "tag")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            HStack(spacing: 8) {
                                ForEach(session.availableCategoryCodes, id: \.self) { code in
                                    Button(action: {
                                        session.selectedCategoryForNewFolder = code
                                    }) {
                                        HStack(spacing: 5) {
                                            if session.selectedCategoryForNewFolder == code {
                                                Image(systemName: "checkmark")
                                                    .font(.caption2.weight(.semibold))
                                            }
                                            Text(code)
                                                .font(.subheadline.weight(.semibold))
                                        }
                                        .frame(maxWidth: .infinity)
                                        .padding(.vertical, 8)
                                        .background(
                                            session.selectedCategoryForNewFolder == code
                                            ? Color(uiColor: .tertiarySystemFill)
                                            : Color.clear
                                        )
                                        .foregroundStyle(session.selectedCategoryForNewFolder == code ? .primary : .secondary)
                                        .clipShape(RoundedRectangle(cornerRadius: 8))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            if session.selectedCategoryForNewFolder == nil {
                                Text("Choose a category to start capture.")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        if !resolvedMainFolder.isEmpty {
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 4) {
                                    Image(systemName: "folder.badge.questionmark")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Text("Folder → \(plannedFolderPath)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                if let category = session.selectedCategoryForNewFolder {
                                    Text("Category: \(category)")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                                if !folderBaseName.isEmpty {
                                    Text("Duplicate AR becomes \(folderBaseName)(1), \(folderBaseName)(2), ...")
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                        }

                        Button(action: {
                            focusedField = nil
                            session.mainFolder = resolvedMainFolder
                            session.addMainFolder(resolvedMainFolder)
                            session.startSession()
                            dismiss()
                        }) {
                            Label("Start Capture", systemImage: "camera.fill")
                                .font(.system(size: 17, weight: .semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(canStart ? Color.accentColor : Color.secondary.opacity(0.3))
                                .foregroundColor(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        .disabled(!canStart)
                        .padding(.bottom, 32)
                    }
                    .padding(.horizontal, 16)
                }
            }
            .navigationBarHidden(true)
            .onTapGesture { focusedField = nil }
        }
        .sheet(isPresented: $showAddMainFolder) {
            if !isMainFolderLocked {
                addFolderSheet(title: "New Main Folder") { name in
                    session.addMainFolder(name)
                    session.mainFolder = name
                }
            }
        }
        .sheet(isPresented: $showCaptureSettings) {
            CaptureSettingsView()
        }
        .fullScreenCover(isPresented: $showQRScanner) {
            QRScannerView(
                onUse: { scanned in
                    scanner.stop()
                    session.arNumber = Self.normalizeScannedReference(scanned)
                    showQRScanner = false
                    focusedField = .ar
                },
                onCancel: {
                    showQRScanner = false
                },
                scanner: scanner
            )
        }
        .onAppear {
            DispatchQueue.main.async {
                focusedField = .ar
            }
            scanner.start()
        }
        .onDisappear {
            scanner.stop()
        }
    }

    /// QR payloads are used verbatim apart from surrounding whitespace and line
    /// breaks. Case is deliberately preserved: unlike manual typing, a scanned
    /// payload may be case-sensitive.
    static func normalizeScannedReference(_ raw: String) -> String {
        raw
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    @ViewBuilder
    func folderSection(
        title: String,
        icon: String,
        items: [String],
        selected: Binding<String>,
        showAdd: Binding<Bool>
    ) -> some View {
        card {
            HStack {
                Label(title, systemImage: icon)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(action: { showAdd.wrappedValue = true }) {
                    Image(systemName: "plus.circle.fill")
                        .foregroundStyle(Color.accentColor)
                        .font(.system(size: 18))
                }
            }

            if items.isEmpty {
                Text("No folders yet — tap + to create one")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 4)
            } else {
                VStack(spacing: 0) {
                    ForEach(items, id: \.self) { item in
                        HStack {
                            Image(systemName: selected.wrappedValue == item ? "checkmark.circle.fill" : "circle")
                                .foregroundStyle(selected.wrappedValue == item ? Color.accentColor : Color.secondary.opacity(0.4))
                                .font(.system(size: 16))
                            Text(item)
                                .font(.system(size: 15, weight: selected.wrappedValue == item ? .semibold : .regular))
                            Spacer()
                        }
                        .contentShape(Rectangle())
                        .onTapGesture { selected.wrappedValue = item }
                        .padding(.vertical, 8)

                        if item != items.last {
                            Divider().padding(.leading, 28)
                        }
                    }
                }
            }
        }
    }

    private var selectedImageSize: CaptureImageSizeOption {
        CaptureImageSizeOption(rawValue: captureImageSizeRaw) ?? .below500kb
    }
}

struct CaptureSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(CapturePreferenceKeys.imageSize) private var captureImageSizeRaw = CaptureImageSizeOption.below500kb.rawValue

    var body: some View {
        NavigationStack {
            ZStack {
                Color(uiColor: .systemGroupedBackground).ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        settingsCard(title: "Image Size", icon: "photo.on.rectangle") {
                            VStack(spacing: 0) {
                                ForEach(CaptureImageSizeOption.allCases) { option in
                                    optionRow(
                                        title: option.title,
                                        detail: option.detail,
                                        isSelected: selectedImageSize == option
                                    ) {
                                        captureImageSizeRaw = option.rawValue
                                    }

                                    if option != CaptureImageSizeOption.allCases.last {
                                        Divider().padding(.leading, 12)
                                    }
                                }
                            }
                        }

                        Text("Image size changes apply to upcoming captures only.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 4)
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
            }
            .navigationTitle("Capture Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }

    private var selectedImageSize: CaptureImageSizeOption {
        CaptureImageSizeOption(rawValue: captureImageSizeRaw) ?? .below500kb
    }

    @ViewBuilder
    private func settingsCard<Content: View>(
        title: String,
        icon: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(title, systemImage: icon)
                .font(.caption)
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                content()
            }
            .background(Color(uiColor: .secondarySystemBackground))
            .clipShape(RoundedRectangle(cornerRadius: 16))
        }
        .padding(16)
        .background(Color(uiColor: .systemBackground))
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    @ViewBuilder
    private func optionRow(
        title: String,
        detail: String,
        isSelected: Bool,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.subheadline.weight(isSelected ? .semibold : .regular))
                        .foregroundStyle(.primary)
                    Text(detail)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary.opacity(0.35))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .background(isSelected ? Color(uiColor: .tertiarySystemFill) : Color.clear)
    }
}

extension SetupView {
    @ViewBuilder
    func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .padding(14)
        .background(Color(uiColor: .secondarySystemGroupedBackground))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    func addFolderSheet(title: String, onSave: @escaping (String) -> Void) -> some View {
        NavigationStack {
            VStack(spacing: 20) {
                TextField("Folder name", text: $newFolderName)
                    .font(.system(size: 17))
                    .padding(12)
                    .background(Color(uiColor: .secondarySystemGroupedBackground))
                    .clipShape(RoundedRectangle(cornerRadius: 10))
                    .focused($focusedField, equals: .newFolder)
                    .onAppear {
                        focusedField = .newFolder
                        newFolderName = ""
                    }

                Spacer()
            }
            .padding(20)
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        newFolderName = ""
                        showAddMainFolder = false
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        let trimmed = newFolderName.trimmingCharacters(in: .whitespaces)
                        onSave(trimmed)
                        newFolderName = ""
                        showAddMainFolder = false
                    }
                    .disabled(newFolderName.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
        }
        .presentationDetents([.height(200)])
    }
}
