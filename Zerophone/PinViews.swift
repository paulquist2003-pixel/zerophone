import SwiftUI

/// Cijfertoetsen met vier bolletjes. Roept `onComplete` aan zodra er vier cijfers zijn en
/// wist ze daarna zelf; de aanroeper bepaalt wat er met de code gebeurt.
struct PinPadView: View {
    let title: String
    var message: String?
    /// Gaat omhoog bij elke fout, ook als de tekst gelijk blijft: trilling en VoiceOver.
    var errors = 0
    /// Tijdens een wachttijd doen de toetsen niets.
    var locked = false
    let onComplete: (String) -> Void

    @State private var digits = ""
    @Environment(\.dynamicTypeSize) private var size
    private let length = 4

    var body: some View {
        CenteredScroll { pad }
            .dynamicTypeSize(...DynamicTypeSize.accessibility3)   // ruim 200%; groter past het cijfer niet in de toets
            .sensoryFeedback(.error, trigger: errors)
            .onChange(of: errors) { _, _ in
                if let message { VoiceOver.say(message) }
            }
            // Bij een nieuwe pincode verandert alleen de titel; zonder dit merkt VoiceOver dat niet.
            .onChange(of: title) { _, new in
                if message == nil { VoiceOver.say(new) }
            }
    }

    private var pad: some View {
        VStack(spacing: size.isAccessibilitySize ? 16 : 28) {
            Text(title)
                .font(.title2.weight(.semibold))
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)

            HStack(spacing: 16) {
                ForEach(0..<length, id: \.self) { index in
                    ZStack {
                        Circle().stroke(Color.primary, lineWidth: 1.5)
                        Circle().fill(index < digits.count ? Color.primary : Color.clear)
                    }
                    .frame(width: 16, height: 16)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(digits.count) van \(length) cijfers ingevoerd")

            Text(message ?? " ")
                .font(.subheadline.weight(.semibold))   // vet: rood haalt op wit anders te weinig contrast
                .foregroundStyle(.red)
                .multilineTextAlignment(.center)
                .frame(minHeight: 40)
                .accessibilityHidden(message == nil)

            VStack(spacing: 14) {
                ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"]], id: \.self) { row in
                    HStack(spacing: 24) {
                        ForEach(row, id: \.self) { digit in key(digit) }
                    }
                }
                HStack(spacing: 24) {
                    Color.clear.frame(width: 72, height: 72)
                    key("0")
                    Button {
                        guard !digits.isEmpty else { return }
                        digits.removeLast()
                        sayCount()
                    } label: {
                        Image(systemName: "delete.left")
                            .font(.title2)
                            .frame(width: 72, height: 72)
                    }
                    .foregroundStyle(.primary)
                    .accessibilityLabel("Wis laatste cijfer")
                }
            }
            .disabled(locked)
            .opacity(locked ? 0.35 : 1)
        }
        .padding()
    }

    private func key(_ digit: String) -> some View {
        Button {
            tap(digit)
        } label: {
            Text(digit)
                .font(.title.weight(.medium))
                .frame(width: 72, height: 72)
                .background(Circle().fill(Color(.secondarySystemBackground)))
        }
        .foregroundStyle(.primary)
    }

    private func tap(_ digit: String) {
        guard digits.count < length else { return }
        digits.append(digit)
        if digits.count == length {
            let code = digits
            digits = ""
            onComplete(code)
        } else {
            sayCount()
        }
    }

    private func sayCount() {
        VoiceOver.say(String(localized: "\(digits.count) van \(length) cijfers ingevoerd"))
    }
}

/// Vraagt om de pincode voor de instellingen.
struct PinGateView: View {
    @ObservedObject private var pin = PinStore.shared
    @ObservedObject private var settings = ZerophoneSettings.shared
    let onUnlock: () -> Void
    @State private var message: String?
    @State private var confirmReset = false
    @State private var errors = 0

    var body: some View {
        VStack(spacing: 0) {
            // Elke seconde opnieuw, zodat de wachttijd zichtbaar aftelt.
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let wait = Int(settings.pinLockRemaining(now: context.date).rounded(.up))
                PinPadView(title: String(localized: "Pincode voor de instellingen"),
                           message: wait > 0 ? Self.waitMessage(wait) : message,
                           errors: errors, locked: wait > 0) { code in
                    switch pin.verify(code) {
                    case .ok:
                        settings.cancelPinReset()   // de pincode is dus niet vergeten
                        onUnlock()
                    case .wrong(let left):
                        errors += 1
                        message = String(localized: "Onjuiste pincode. Nog \(left) pogingen.")   // enkelvoud: zie de catalogus
                    case .locked:
                        errors += 1
                        message = nil
                    }
                }
            }
            .onAppear { settings.capPinLock() }
            if let date = settings.pinResetDate {
                Text("De pincode vervalt op \(date.formatted(date: .abbreviated, time: .shortened)).")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
                Button("Verzoek intrekken") { settings.cancelPinReset() }
                    .font(.footnote)
                    .padding(.vertical, 12)
            } else {
                Button("Pincode vergeten?") { confirmReset = true }
                    .font(.footnote)
                    .padding(.vertical, 12)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility3)
        .confirmationDialog("De pincode vervalt over \(settings.pinResetHours) uur. Tot die tijd blijven de instellingen op slot.",
                            isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Reset aanvragen") { settings.requestPinReset() }
        }
    }
}

extension PinGateView {
    /// Enkelvoud en meervoud kiest de catalogus.
    static func waitMessage(_ seconds: Int) -> String {
        if seconds < 60 { return String(localized: "Te veel pogingen. Probeer het over \(seconds) seconden opnieuw.") }
        let minutes = (seconds + 59) / 60
        return String(localized: "Te veel pogingen. Probeer het over \(minutes) minuten opnieuw.")
    }
}

/// Nieuwe pincode kiezen: twee keer invoeren.
struct PinSetupView: View {
    /// `true` als er een pincode is ingesteld, `false` bij annuleren.
    let onFinish: (Bool) -> Void

    @State private var firstEntry: String?
    @State private var message: String?
    @State private var errors = 0

    var body: some View {
        NavigationStack {
            PinPadView(title: firstEntry == nil ? String(localized: "Kies een pincode van 4 cijfers")
                                                : String(localized: "Voer dezelfde pincode nog een keer in"),
                       message: message, errors: errors) { code in
                if let first = firstEntry {
                    if code == first {
                        PinStore.shared.set(code)
                        onFinish(true)
                    } else {
                        errors += 1
                        firstEntry = nil
                        message = String(localized: "De codes komen niet overeen. Begin opnieuw.")
                    }
                } else {
                    firstEntry = code
                    message = nil
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuleer") { onFinish(false) }
                }
            }
        }
    }
}
