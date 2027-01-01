import AVFoundation
import PhotosUI
import SwiftUI

/// Schmale Reihe mit den Fotos eines Skitags. Gibt es keine, erscheint nichts. `place` sagt, wo ein Foto entstanden ist.
struct DayPhotoStrip: View {
    @Environment(AppEnvironment.self) private var environment
    let dayID: UUID
    var place: (Date) -> String? = { _ in nil }
    @State private var open: DayPhotoStore.Photo?

    var body: some View {
        let photos = environment.dayPhotos.photos(of: dayID)
        if !photos.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Spacing.s) {
                    ForEach(photos) { p in
                        Button { open = p } label: {
                            FilePhoto(file: p.file, side: 320, fills: true)
                                .frame(width: 64, height: 64)
                                .background(Theme.field)
                                .clipShape(RoundedRectangle(cornerRadius: Radius.s, style: .continuous))
                        }
                        .buttonStyle(.pressable)
                        .accessibilityLabel("Foto um \(p.time.clockTime)")
                    }
                }
            }
            .accessibilityIdentifier("day.photos")
            .fullScreenCover(item: $open) { PhotoViewer(dayID: dayID, selection: $0.id, place: place) }
        }
    }
}

/// Ein Bild aus einer Datei, neben dem Hauptthread gelesen.
private struct FilePhoto: View {
    let file: URL
    let side: Int
    let fills: Bool
    @State private var image: UIImage?

    var body: some View {
        Color.clear
            .overlay {
                if let image { Image(uiImage: image).resizable().aspectRatio(contentMode: fills ? .fill : .fit) }
            }
            .clipped()
            .task(id: file) {
                let file = file, side = side
                image = await Task.detached(priority: .userInitiated) { DayPhotoStore.image(at: file, side: side) }.value
            }
    }
}

private struct PhotoViewer: View {
    @Environment(AppEnvironment.self) private var environment
    @Environment(\.dismiss) private var dismiss
    let dayID: UUID
    @State var selection: URL
    let place: (Date) -> String?
    @State private var confirm = false

    var body: some View {
        let photos = environment.dayPhotos.photos(of: dayID)
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(photos) { p in FilePhoto(file: p.file, side: DayPhotoStore.maxSide, fills: false).tag(p.id) }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(.black)
            .navigationTitle(title(photos))
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(.black, for: .navigationBar)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Fertig") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Foto löschen", systemImage: "trash") { confirm = true }
                        .accessibilityIdentifier("day.photo.delete")
                }
            }
            .confirmationDialog("Foto löschen?", isPresented: $confirm, titleVisibility: .visible) {
                Button("Löschen", role: .destructive) { delete(photos) }
            } message: {
                Text("Es verschwindet nur aus Skitracker, nicht aus deinen Fotos.")
            }
        }
        .preferredColorScheme(.dark)
    }

    private func title(_ photos: [DayPhotoStore.Photo]) -> String {
        guard let p = photos.first(where: { $0.id == selection }) else { return "" }
        return [p.time.clockTime, place(p.time)].compactMap { $0 }.joined(separator: " · ")
    }

    private func delete(_ photos: [DayPhotoStore.Photo]) {
        guard let i = photos.firstIndex(where: { $0.id == selection }) else { return }
        let next = i + 1 < photos.count ? photos[i + 1] : i > 0 ? photos[i - 1] : nil
        if let next { selection = next.id } else { dismiss() }
        environment.dayPhotos.delete(photos[i])
    }
}

extension View {
    /// Fotos aus der Mediathek für einen Skitag wählen (System-Auswahl ohne Berechtigung, die App sieht nur die gewählten).
    func dayPhotoPicker(isPresented: Binding<Bool>, dayID: UUID, dayStart: Date) -> some View {
        modifier(DayPhotoPicker(isPresented: isPresented, dayID: dayID, dayStart: dayStart))
    }

    /// Mit der Kamera ein Foto für den laufenden Skitag machen.
    func dayPhotoCamera(isPresented: Binding<Bool>, dayID: UUID?) -> some View {
        modifier(DayPhotoCamera(isPresented: isPresented, dayID: dayID))
    }
}

private struct DayPhotoPicker: ViewModifier {
    @Environment(AppEnvironment.self) private var environment
    @Binding var isPresented: Bool
    let dayID: UUID
    let dayStart: Date
    @State private var picked: [PhotosPickerItem] = []
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .photosPicker(isPresented: $isPresented, selection: $picked, maxSelectionCount: DayPhotoStore.limit, matching: .images)
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                picked = []
                Task { await save(items) }
            }
            .photoProblem($problem)
    }

    private func save(_ items: [PhotosPickerItem]) async {
        let store = environment.dayPhotos
        var saved = 0
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), await store.add(data, to: dayID, fallback: dayStart) { saved += 1 }
        }
        guard saved < items.count else { return }
        problem = store.room(for: dayID) == 0 ? String(localized: "Mehr als \(DayPhotoStore.limit) Fotos je Tag gehen nicht.")
            : String(localized: "\(items.count - saved) von \(items.count) Fotos ließen sich nicht lesen.")
    }
}

private struct DayPhotoCamera: ViewModifier {
    @Environment(AppEnvironment.self) private var environment
    @Binding var isPresented: Bool
    let dayID: UUID?
    @State private var showsCamera = false
    @State private var problem: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented) { _, wanted in
                guard wanted else { return }
                isPresented = false
                Task { await open() }
            }
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { image in
                    showsCamera = false
                    if let image { Task { await save(image) } }
                }
                .ignoresSafeArea()
            }
            .photoProblem($problem)
    }

    private func open() async {
        guard UIImagePickerController.isSourceTypeAvailable(.camera) else { problem = String(localized: "Hier gibt es keine Kamera."); return }
        guard await AVCaptureDevice.requestAccess(for: .video) else {
            problem = String(localized: "Skitracker darf die Kamera nicht benutzen. Erlaube es in den iOS-Einstellungen unter Skitracker.")
            return
        }
        showsCamera = true
    }

    private func save(_ image: UIImage) async {
        let store = environment.dayPhotos
        guard let dayID, let data = image.jpegData(compressionQuality: 0.9) else { return }
        if await !store.add(data, to: dayID, fallback: .now) {
            problem = store.room(for: dayID) == 0 ? String(localized: "Mehr als \(DayPhotoStore.limit) Fotos je Tag gehen nicht.")
                : String(localized: "Das Foto ließ sich nicht speichern.")
        }
    }
}

private extension View {
    func photoProblem(_ problem: Binding<String?>) -> some View {
        alert("Fotos", isPresented: Binding(get: { problem.wrappedValue != nil }, set: { if !$0 { problem.wrappedValue = nil } })) {
            Button("OK") {}
        } message: {
            Text(problem.wrappedValue ?? "")
        }
    }
}

/// Die Kamera von iOS. nil = abgebrochen.
private struct CameraPicker: UIViewControllerRepresentable {
    let onDone: (UIImage?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onDone: onDone) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let onDone: (UIImage?) -> Void
        init(onDone: @escaping (UIImage?) -> Void) { self.onDone = onDone }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onDone(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onDone(nil) }
    }
}
