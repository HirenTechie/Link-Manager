import PhotosUI
import SwiftUI

/// Settings › your name (canvas: 3 · Edit Profile). Your photo, cropped in a circle, and your
/// name. Your email comes from Google or Apple, so it isn't here.
struct EditProfileView: View {
    @Environment(AccountSession.self) private var account
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var photo: PhotoChange = .keep
    @State private var pickedItem: PhotosPickerItem?
    @State private var cropping: CroppingPhoto?
    @State private var isSaving = false
    @State private var failed = false

    private struct CroppingPhoto: Identifiable {
        let id = UUID()
        let image: UIImage
    }

    private var preview: AccountUser? {
        guard var user = account.user else { return nil }
        switch photo {
        case .keep: break
        case .remove: user.photoData = nil; user.photoURL = nil
        case .set(let data): user.photoData = data
        }
        user.displayName = name.isEmpty ? user.displayName : name
        return user
    }

    private var hasOwnPhoto: Bool {
        switch photo {
        case .keep: account.user?.photoData != nil
        case .remove: false
        case .set: true
        }
    }

    var body: some View {
        List {
                Section {
                    VStack(spacing: 8) {
                        PhotosPicker(selection: $pickedItem, matching: .images) {
                            if let preview {
                                AccountAvatar(user: preview, size: 112)
                                    .overlay(alignment: .bottomTrailing) {
                                        Image(systemName: "camera.fill")
                                            .font(.system(size: 13, weight: .semibold))
                                            .foregroundStyle(.white)
                                            .frame(width: 34, height: 34)
                                            .background(Color.accentColor, in: Circle())
                                            .overlay(Circle().stroke(Color(.systemGroupedBackground), lineWidth: 3))
                                    }
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(hasOwnPhoto ? "Change photo" : "Choose photo")
                        if hasOwnPhoto {
                            Button("Remove Photo", role: .destructive) { photo = .remove }
                                .font(.subheadline)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }

                Section {
                    TextField("Name", text: $name)
                        .textContentType(.name)
                        .submitLabel(.done)
                        .onChange(of: name) { _, value in
                            if value.count > AccountSession.maxNameLength {
                                name = String(value.prefix(AccountSession.maxNameLength))
                            }
                        }
                } header: {
                    Text("Name")
                } footer: {
                    Text("People in your shared folders see your name and photo.")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Edit Profile")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if isSaving {
                        ProgressView()
                    } else {
                        Button("Save", role: .confirm, action: save)
                            .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            .onAppear { name = account.user?.displayName ?? "" }
            .onChange(of: pickedItem) { _, item in
                guard let item else { return }
                Task {
                    if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                        cropping = CroppingPhoto(image: image)
                    }
                    pickedItem = nil
                }
            }
            .fullScreenCover(item: $cropping) { item in
                CirclePhotoCropper(image: item.image) { data in
                    photo = .set(data)
                }
            }
            .alert("Couldn't save your profile", isPresented: $failed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Check your internet connection and try again.")
            }
            .navigationBarBackButtonHidden(isSaving)
            .interactiveDismissDisabled(isSaving)
    }

    private func save() {
        isSaving = true
        Task {
            do {
                try await account.saveProfile(name: name, photo: photo)
                dismiss()
            } catch {
                failed = true
            }
            isSaving = false
        }
    }
}

/// Move and pinch the photo inside a circle, like setting a LinkedIn photo. Choose gives a
/// 150 × 150 JPEG of what's inside the circle.
struct CirclePhotoCropper: View {
    let image: UIImage
    var onChoose: (Data) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var zoom: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero

    var body: some View {
        GeometryReader { geometry in
            let viewport = min(geometry.size.width - 32, 360)
            let liveZoom = min(max(zoom * pinch, 1), PhotoCrop.maxZoom)
            let liveOffset = PhotoCrop.clamp(
                offset: CGSize(width: offset.width + drag.width, height: offset.height + drag.height),
                imageSize: image.size, viewport: viewport, zoom: liveZoom)
            let scale = PhotoCrop.baseScale(imageSize: image.size, viewport: viewport) * liveZoom

            ZStack {
                Color.black.ignoresSafeArea()

                Image(uiImage: image)
                    .resizable()
                    .frame(width: image.size.width * scale, height: image.size.height * scale)
                    .offset(liveOffset)
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()

                // Dim everything outside the circle; the circle shows exactly what you'll get.
                Path { path in
                    path.addRect(CGRect(origin: .zero, size: geometry.size))
                    path.addEllipse(in: CGRect(x: (geometry.size.width - viewport) / 2, y: (geometry.size.height - viewport) / 2,
                                               width: viewport, height: viewport))
                }
                .fill(.black.opacity(0.85), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
                Circle()
                    .stroke(.white.opacity(0.8), lineWidth: 1)
                    .frame(width: viewport, height: viewport)
                    .allowsHitTesting(false)

                VStack {
                    Text("Move and Scale")
                        .font(.headline)
                        .foregroundStyle(.white)
                        .padding(.top, 16)
                    Spacer()
                    HStack {
                        Button("Cancel") { dismiss() }
                        Spacer()
                        Button("Choose") {
                            if let data = PhotoCrop.render(image, viewport: viewport, zoom: liveZoom, offset: liveOffset) {
                                onChoose(data)
                            }
                            dismiss()
                        }
                        .fontWeight(.semibold)
                    }
                    .font(.body)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                }
            }
            .contentShape(Rectangle())
            .gesture(
                SimultaneousGesture(
                    MagnifyGesture()
                        .updating($pinch) { value, state, _ in state = value.magnification }
                        .onEnded { value in
                            zoom = min(max(zoom * value.magnification, 1), PhotoCrop.maxZoom)
                            offset = PhotoCrop.clamp(offset: offset, imageSize: image.size, viewport: viewport, zoom: zoom)
                        },
                    DragGesture()
                        .updating($drag) { value, state, _ in state = value.translation }
                        .onEnded { value in
                            offset = PhotoCrop.clamp(
                                offset: CGSize(width: offset.width + value.translation.width, height: offset.height + value.translation.height),
                                imageSize: image.size, viewport: viewport, zoom: zoom)
                        }
                )
            )
        }
        .statusBarHidden()
    }
}
