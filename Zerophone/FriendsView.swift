import SwiftUI

/// De vriendenlijst zit achter dezelfde pincode als de instellingen: wie iemand op de lijst zet,
/// maakt het filter losser.
struct FriendsGate: View {
    var showInstagram: () -> Void = {}
    @ObservedObject private var settings = ZerophoneSettings.shared
    @Environment(\.scenePhase) private var scenePhase
    @State private var unlocked = false

    var body: some View {
        Group {
            if unlocked || !settings.hasPin {
                FriendsView(showInstagram: showInstagram)
            } else {
                PinGateView { unlocked = true }
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { unlocked = false }
        }
    }
}

/// De vriendenregel: aanzetten, de lijst, wat in de wacht staat, en accounts toevoegen.
struct FriendsView: View {
    var showInstagram: () -> Void = {}
    @ObservedObject private var friends = FriendsStore.shared
    @ObservedObject private var settings = ZerophoneSettings.shared
    @State private var typed = ""
    @State private var message: String?

    private var setup: Bool { !settings.state.friendsEverOn }

    var body: some View {
        List {
            Section {
                SectionToggleRow(section: .friendsOnly)
                    // Met een lege lijst zou er niets overblijven.
                    .disabled(friends.names.isEmpty && !settings.isOn(.friendsOnly))
            } footer: {
                Text(friends.names.isEmpty
                     ? "Zet eerst je vrienden op de lijst. Daarna kun je dit aanzetten."
                     : "Je ziet alleen posts, reels en stories van mensen op deze lijst. Berichten blijven gewoon werken, ook een video die iemand je stuurt.")
            }

            Section {
                Button {
                    friends.startReading()
                    showInstagram()
                } label: {
                    Label("Vrienden ophalen", systemImage: "person.2.badge.plus")
                }
            } footer: {
                Text("Volg je elkaar, dan is iemand een vriend. Jij scrolt zelf door je lijsten Volgers en Volgend, Zerophone leest mee. De lijst blijft op je iPhone.")
            }

            if !friends.pending.isEmpty {
                Section("In de wacht") {
                    ForEach(friends.pending) { item in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(item.name)
                                Text("Vanaf \(FriendsStore.label(item.at))")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { friends.cancel(item.name) } label: { SmallAction("Annuleer") }
                                .buttonStyle(.borderless)
                        }
                    }
                }
            }

            Section {
                HStack {
                    TextField("Gebruikersnaam", text: $typed)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(add)
                    Button("Voeg toe", action: add)
                        .buttonStyle(.borderless)
                        .disabled(FriendsState.clean(typed) == nil)
                }
                if let message {
                    Text(message).font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Iemand anders toevoegen")
            } footer: {
                Text(setup || settings.delayHours == 0
                     ? "Dit gaat nu direct in."
                     : "Dit gaat in na je bedenktijd van \(settings.delayHours) uur. Een echte keuze staat dan nog steeds, een opwelling niet.")
            }

            if !friends.candidates.isEmpty {
                Section("Volg je, maar volgt jou niet") {
                    ForEach(friends.candidates, id: \.self) { name in
                        HStack {
                            Text(name)
                            Spacer()
                            Button { message = friends.request(name) } label: { SmallAction("Voeg toe") }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Voeg \(name) toe")
                        }
                    }
                }
            }

            if !friends.names.isEmpty {
                Section {
                    ForEach(friends.names, id: \.self) { name in
                        LabeledContent(name) {
                            Text(friends.state.friends[name] == true ? "Volgt elkaar" : "Zelf gekozen").font(.footnote)
                        }
                    }
                    .onDelete { offsets in
                        let names = friends.names
                        offsets.forEach { friends.remove(names[$0]) }
                    }
                } header: {
                    Text("Je vrienden (\(friends.names.count))")
                } footer: {
                    Text("Veeg naar links om iemand weg te halen. Dat gaat direct; binnen tien minuten kan diegene ook direct terug.")
                }
            }
        }
        .navigationTitle("Alleen vrienden")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { friends.applyDue() }
    }

    private func add() {
        guard FriendsState.clean(typed) != nil else { return }
        message = friends.request(typed)
        typed = ""
    }
}

/// Onder Instagram zolang de gebruiker zijn lijsten doorloopt.
struct FriendsReadingBar: View {
    let onDone: () -> Void
    @ObservedObject private var friends = FriendsStore.shared

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(step).font(.subheadline)
                Text("Volgers \(friends.followers.count), Volgend \(friends.following.count), vrienden \(friends.names.count)")
                    .font(.footnote)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button("Klaar") {
                friends.stopReading()
                onDone()
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(12)
        .background(.bar)
    }

    private var step: String {
        if friends.state.selfName == nil { return "Open je eigen profiel." }
        if friends.followers.isEmpty { return "Tik op je profiel op Volgers en scroll tot het einde." }
        if friends.following.isEmpty { return "Nu hetzelfde bij Volgend." }
        return "Beide tot het einde gescrold? Dan ben je klaar."
    }
}
