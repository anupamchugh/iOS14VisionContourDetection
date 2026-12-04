#if DEBUG
import ContourLabKit
import ImagePlayground
import PhotosUI
import SwiftUI

/// Debug only: a fridge or pantry photo in, recipe ideas out. The model lists the food; code keeps the list and
/// drops any recipe that needs food not on it.
struct PantrySheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.supportsImagePlayground) private var supportsImagePlayground
    @State private var pickedItem: PhotosPickerItem?
    @State private var items: [String] = []
    @State private var ideas: [RecipeIdea] = []
    @State private var status: String?
    @State private var isWorking = false
    @State private var pictured: RecipeIdea?
    @State private var dishImage: URL?
    private let chef = PantryChef()

    var body: some View {
        NavigationStack {
            List {
                Section {
                    PhotosPicker(selection: $pickedItem, matching: .images) {
                        Label("Choose a fridge or pantry photo", systemImage: "photo")
                    }
                    .disabled(chef == nil || isWorking)
                    if chef == nil {
                        Text("Apple Intelligence isn't available on this device.").foregroundStyle(Theme.secondary)
                    }
                    if isWorking { ProgressView() }
                    if let status { Text(status).foregroundStyle(Theme.secondary) }
                }
                if !items.isEmpty {
                    Section("Food in the photo") {
                        Text(items.joined(separator: ", "))
                    }
                }
                if !ideas.isEmpty {
                    Section("Recipe ideas from that list") {
                        ForEach(ideas, id: \.title) { idea in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(idea.title).font(.headline)
                                Text("Uses " + idea.uses.joined(separator: ", ")).font(.subheadline).foregroundStyle(Theme.secondary)
                                if supportsImagePlayground {
                                    Button("Picture this dish", systemImage: "wand.and.stars") { pictured = idea }
                                        .font(.subheadline)
                                }
                            }
                        }
                    }
                }
                if let dishImage, let image = UIImage(contentsOfFile: dishImage.path) {
                    Section("Pictured") {
                        Image(uiImage: image).resizable().scaledToFit()
                    }
                }
            }
            .navigationTitle("Pantry ideas")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .imagePlaygroundSheet(isPresented: Binding(get: { pictured != nil }, set: { if !$0 { pictured = nil } }),
                                  concepts: pictured.map { [.text($0.title)] + $0.uses.map { .text($0) } } ?? []) { url in
                dishImage = url
            }
        }
        .tint(Theme.accent)
        .task(id: pickedItem) { await read(pickedItem) }
    }

    private func read(_ item: PhotosPickerItem?) async {
        guard let item, let chef else { return }
        isWorking = true
        defer { isWorking = false }
        items = []; ideas = []; dishImage = nil; status = nil
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data)?.cgImage else {
                status = "That photo couldn't be read."
                return
            }
            items = try await chef.foodItems(in: image)
            guard !items.isEmpty else {
                status = "No food was found in that photo."
                return
            }
            ideas = try await chef.recipes(using: items)
            if ideas.isEmpty { status = "No recipe idea used only the food on the list." }
        } catch {
            status = "The on-device model couldn't read that photo. Try another one."
        }
    }
}
#endif
