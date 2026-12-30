import SwiftUI

/// Teksten die zowel de eerste start als de tab Zerophone gebruiken.
enum ZerophoneTexts {
    static let keeps = [
        String(localized: "Je chats en DM's"),
        String(localized: "Posts en stories van wie je volgt"),
        String(localized: "Zoeken en profielen"),
        String(localized: "Een video die een vriend je stuurt")
    ]
    static let removes = [
        String(localized: "Reels en Verkennen"),
        String(localized: "Voorgestelde posts: de feed stopt als je bij bent"),
        String(localized: "Doorswipen na een gedeelde video"),
        String(localized: "Automatisch afspelen")
    ]

    struct HonestItem: Hashable {
        let icon: String
        let text: String
    }

    static let honest: [HonestItem] = [
        HonestItem(icon: "bell.slash", text: String(localized: "Je krijgt geen meldingen van nieuwe berichten. Je kunt wel een herinnering op vaste tijden zetten.")),
        HonestItem(icon: "person.crop.circle.badge.questionmark", text: String(localized: "Profielen van accounts die je niet volgt blijven leeg. Dat is met opzet.")),
        HonestItem(icon: "hourglass", text: String(localized: "Iets openzetten kan pas na een bedenktijd, standaard 48 uur. Strenger zetten gaat direct.")),
        HonestItem(icon: "globe", text: String(localized: "Zerophone gebruikt de website van Instagram. Wat de website niet kan, kan Zerophone ook niet."))
    ]

    static let loginTitle = String(localized: "Instagram kan vragen of jij dit bent")
    static let loginHelp = String(localized: "Voor Instagram is Zerophone een nieuw apparaat. Daarom kun je bij het inloggen een code of een melding krijgen. Heb je net zelf ingelogd, bevestig dan dat jij het was. Kreeg je een melding terwijl je niet inlogde, bevestig dan niets en wijzig je wachtwoord.")

    /// Verwijderen staat voorop: volgens Apple geldt een tijdslimiet ook voor de website van een app,
    /// en die gebruikt Zerophone. Op een iPhone nog niet getest.
    static let screenTimeSteps = [
        String(localized: "Log eerst hier in Zerophone in."),
        String(localized: "Houd het Instagram-icoon ingedrukt en verwijder de app. Je account en je berichten blijven bestaan. Concepten die je in de app had bewaard, gaan weg."),
        String(localized: "Wil je de app houden? Zet dan in Instellingen > Schermtijd een limiet van 1 minuut op Instagram. Laat iemand anders de toegangscode kiezen."),
        String(localized: "Blijft Instagram met die limiet ook in Zerophone dicht, haal hem dan weg.")
    ]

    static let disclaimer = String(localized: "Zerophone is niet gelieerd aan, goedgekeurd door of gesponsord door Instagram of Meta Platforms. Instagram is een merk van de eigenaar. Zerophone toont de openbare website van de dienst; je logt in op hun eigen inlogpagina en Zerophone slaat geen wachtwoorden op en stuurt geen gegevens naar eigen servers.")
}

/// Eerste start: drie korte pagina's. Wat ook later kan (Schermtijd, pincode) staat in de tab
/// Zerophone onder "Maak het af"; daar blijft ook dezelfde uitleg te lezen.
struct OnboardingView: View {
    let onDone: () -> Void
    @State private var page = 0
    /// VoiceOver gaat mee naar de titel van de nieuwe pagina; anders blijft hij op de knop staan.
    @AccessibilityFocusState private var focusedPage: Int?
    /// Gewisseld vanaf de bolletjes: daar blijven staan, zodat je kunt doorvegen.
    @State private var keepFocus = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let lastPage = 2

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $page) {
                WelcomePage(focus: $focusedPage).tag(0)
                HonestPage(focus: $focusedPage).tag(1)
                StartPage(focus: $focusedPage).tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .task(id: page) {
                if keepFocus { keepFocus = false; return }
                guard page > 0 || focusedPage != nil else { return }   // bij het openen kiest iOS zelf
                try? await Task.sleep(nanoseconds: 500_000_000)        // tot de pagina er staat
                if !Task.isCancelled { focusedPage = page }
            }

            // Eigen bolletjes onder de tekst: die van iOS vallen er bij grote letters overheen.
            HStack(spacing: 8) {
                ForEach(0...lastPage, id: \.self) { i in
                    Circle()
                        .fill(i == page ? Color.primary : Color.secondary.opacity(0.35))
                        .frame(width: 8, height: 8)
                }
            }
            .padding(.vertical, 12)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Pagina")
            .accessibilityValue("\(page + 1) van \(lastPage + 1)")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment where page < lastPage: keepFocus = true; go(to: page + 1)
                case .decrement where page > 0: keepFocus = true; go(to: page - 1)
                default: break
                }
            }

            Button {
                if page < lastPage { go(to: page + 1) } else { onDone() }
            } label: {
                Text(page < lastPage ? String(localized: "Volgende") : String(localized: "Naar Instagram"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .interactiveDismissDisabled()
    }

    private func go(to new: Int) {
        withAnimation(reduceMotion ? nil : .default) { page = new }
    }
}

/// Titel van een pagina: een kop voor VoiceOver, en de plek waar hij op een nieuwe pagina begint.
private struct PageTitle: View {
    let text: LocalizedStringKey
    let page: Int
    let focus: AccessibilityFocusState<Int?>.Binding

    var body: some View {
        Text(text)
            .font(.largeTitle.weight(.bold))
            .accessibilityAddTraits(.isHeader)
            .accessibilityFocused(focus, equals: page)
    }
}

private struct WelcomePage: View {
    let focus: AccessibilityFocusState<Int?>.Binding

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageTitle(text: "Welkom bij Zerophone", page: 0, focus: focus)
                Text("Je vrienden blijven. De eindeloze video's niet.")
                    .font(.title3)
                ListBlock(title: "Blijft", items: ZerophoneTexts.keeps, icon: "checkmark.circle.fill", tint: .green)
                ListBlock(title: "Staat uit", items: ZerophoneTexts.removes, icon: "xmark.circle.fill", tint: .red)
            }
            .padding(24)
        }
    }
}

private struct HonestPage: View {
    let focus: AccessibilityFocusState<Int?>.Binding

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageTitle(text: "Goed om te weten", page: 1, focus: focus)
                ForEach(ZerophoneTexts.honest, id: \.self) { item in
                    Label {
                        Text(item.text)
                    } icon: {
                        Image(systemName: item.icon).foregroundStyle(.secondary).frame(minWidth: 28)
                            .accessibilityHidden(true)
                    }
                    .labelStyle(.adaptive)
                }
            }
            .padding(24)
        }
    }
}

private struct StartPage: View {
    let focus: AccessibilityFocusState<Int?>.Binding
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                PageTitle(text: "Waar wil je beginnen?", page: 2, focus: focus)
                Text("Met Berichten lees je wat je vrienden stuurden en ben je zo weer weg. Je feed blijft gewoon bereikbaar. Je kunt dit altijd wijzigen in de tab Zerophone.")
                if size.isAccessibilitySize {
                    StartChoices()   // de letters in een segmented control groeien niet mee
                } else {
                    StartPicker()
                        .pickerStyle(.segmented)
                }
                LoginHelp()
                    .padding(.top, 12)
            }
            .padding(24)
        }
    }
}

/// Staat vlak voor het inloggen, zodat een controle door Instagram niet als verrassing komt.
struct LoginHelp: View {
    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 4) {
                Text(ZerophoneTexts.loginTitle).font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text(ZerophoneTexts.loginHelp)
            }
        } icon: {
            Image(systemName: "person.badge.key").foregroundStyle(.secondary).frame(minWidth: 28)
                .accessibilityHidden(true)
        }
        .labelStyle(.adaptive)
    }
}

/// Een voorkeur, geen slot: geen bedenktijd en geen pincode.
struct StartPicker: View {
    @ObservedObject private var settings = ZerophoneSettings.shared

    var body: some View {
        Picker("Begin bij", selection: Binding(get: { settings.startInMessages },
                                               set: { settings.setStartInMessages($0) })) {
            Text("Berichten").tag(true)
            Text("Feed").tag(false)
        }
    }
}

/// Dezelfde keuze als `StartPicker`, met grote tekst onder elkaar.
private struct StartChoices: View {
    @ObservedObject private var settings = ZerophoneSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            choice("Berichten", messages: true)
            choice("Feed", messages: false)
        }
    }

    private func choice(_ title: LocalizedStringKey, messages: Bool) -> some View {
        let selected = settings.startInMessages == messages
        return Button { settings.setStartInMessages(messages) } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    .accessibilityHidden(true)
                Text(title)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// Wat na de eerste start nog openstaat. Elke regel verdwijnt als hij klaar is of niet hoeft.
enum SetupStep {
    static let screenTimeKey = "zerophone.setup.screenTimeDone"
    static let pinKey = "zerophone.setup.pinDone"
}

struct ScreenTimeSetupView: View {
    @AppStorage(SetupStep.screenTimeKey) private var done = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                ScreenTimeSteps()
            } footer: {
                Text("Zonder deze stap tik je uit gewoonte toch op het Instagram-icoon, en daar staan Reels gewoon aan.")
            }
            Section {
                Button("Dit heb ik gedaan") { finish() }
                Button("Niet nodig") { finish() }
            }
        }
        .navigationTitle("Zet de echte app vast")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func finish() {
        done = true
        dismiss()
    }
}

struct PinIntroView: View {
    @AppStorage(SetupStep.pinKey) private var done = false
    @Environment(\.dismiss) private var dismiss
    @State private var showSetup = false

    var body: some View {
        List {
            Section {
                Button("Pincode instellen") { showSetup = true }
                Button("Niet nodig") { finish() }
            } footer: {
                Text("Met een pincode kom je in een zwak moment niet bij de instellingen. Laat hem het liefst door iemand anders kiezen. Je kunt dit later ook in de instellingen doen.")
            }
        }
        .navigationTitle("Pincode")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $showSetup) {
            PinSetupView { set in
                showSetup = false
                if set { finish() }
            }
        }
    }

    private func finish() {
        done = true
        dismiss()
    }
}

struct ScreenTimeSteps: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(ZerophoneTexts.screenTimeSteps.enumerated()), id: \.offset) { index, step in
                AdaptiveRow(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(index + 1)")
                        .font(.headline)
                        .frame(minWidth: 24)
                    Text(step)
                }
                .accessibilityElement(children: .combine)   // nummer en stap in één keer voorlezen
            }
        }
    }
}

struct ListBlock: View {
    let title: LocalizedStringKey
    let items: [String]
    let icon: String
    let tint: Color
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        VStack(alignment: .leading, spacing: size.isAccessibilitySize ? 16 : 8) {
            Text(title).font(.headline)
                .accessibilityAddTraits(.isHeader)
            ForEach(items, id: \.self) { item in
                Label {
                    Text(item)
                } icon: {
                    Image(systemName: icon).foregroundStyle(tint)
                        .accessibilityHidden(true)
                }
                .labelStyle(.adaptive)
            }
        }
    }
}
