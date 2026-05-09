import SwiftUI

struct SetupView: View {
    @EnvironmentObject var session: VMISession
    @Environment(\.dismiss) private var dismiss
    let fixedMainFolder: String?

    @State private var showAddMainFolder = false
    @State private var newFolderName = ""
    @FocusState private var focusedField: Field?

    enum Field { case ar, newFolder }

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

    var canStart: Bool {
        !session.arNumber.trimmingCharacters(in: .whitespaces).isEmpty &&
        !resolvedMainFolder.isEmpty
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
                            Label("Reference / AR Number", systemImage: "number")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)

                            TextField("e.g. 20012345", text: $session.arNumber)
                                .font(.system(size: 17, weight: .medium, design: .monospaced))
                                .keyboardType(.numberPad)
                                .focused($focusedField, equals: .ar)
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

                        if !resolvedMainFolder.isEmpty {
                            HStack(spacing: 4) {
                                Image(systemName: "folder.badge.questionmark")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text("Files → \(resolvedMainFolder) / \(session.baseFileName)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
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
