#if DEBUG
import SwiftUI
import SwiftData

/// Launch-argument driven screenshot harness for automated App Store captures.
/// Completely compiled out in Release builds (`#if DEBUG`).
///
/// Usage:
///   xcrun simctl launch <UDID> com.quizzerai.app \
///     -AppleLanguages "(tr)" \
///     --screenshot-screen=deck \
///     --screenshot-theme=2 \
///     --screenshot-appearance=light
enum ScreenshotScreen: String {
    case welcome
    case decks
    case deck
    case quiz
    case cram
    case profile

    static var current: ScreenshotScreen? {
        for arg in ProcessInfo.processInfo.arguments {
            if arg.hasPrefix("--screenshot-screen=") {
                let value = String(arg.dropFirst("--screenshot-screen=".count))
                return ScreenshotScreen(rawValue: value)
            }
        }
        return nil
    }

    static var requestedTheme: Int? {
        for arg in ProcessInfo.processInfo.arguments {
            if arg.hasPrefix("--screenshot-theme="),
               let val = Int(arg.dropFirst("--screenshot-theme=".count)) {
                return val
            }
        }
        return nil
    }

    static var requestedColorScheme: ColorScheme? {
        for arg in ProcessInfo.processInfo.arguments {
            if arg == "--screenshot-appearance=light" { return .light }
            if arg == "--screenshot-appearance=dark"  { return .dark }
        }
        return nil
    }
}

/// Renders the exact target screen populated with rich, locale-matched demo data
/// so App Store screenshots look alive in all 6 languages (`en, tr, es, de, fr, pt`).
struct ScreenshotShowcaseView: View {
    let screen: ScreenshotScreen

    @Environment(\.modelContext) private var modelContext
    @Environment(StudyStreakManager.self) private var streakManager
    @Namespace private var screenshotNamespace
    @State private var seededDeck: Deck? = nil
    @State private var ready = false

    var body: some View {
        Group {
            if ready {
                switch screen {
                case .welcome:
                    WelcomeStepView(namespace: screenshotNamespace) {}
                case .decks:
                    DecksView()
                case .deck:
                    if let deck = seededDeck {
                        NavigationStack {
                            DeckGridView(deck: deck)
                        }
                    }
                case .quiz:
                    if let deck = seededDeck {
                        QuizModeView(deck: deck)
                    }
                case .cram:
                    if let deck = seededDeck {
                        NavigationStack {
                            CramModeView(deck: deck)
                        }
                    }
                case .profile:
                    ProfileView()
                }
            } else {
                Color("BG").ignoresSafeArea()
            }
        }
        .onAppear {
            guard !ready else { return }
            seedDemoLibraryIfNeeded()
            ready = true
        }
    }

    @MainActor
    private func seedDemoLibraryIfNeeded() {
        if screen == .welcome {
            UserDefaults.standard.set(OnboardingStep.welcome.rawValue, forKey: UserDefaultsKeys.onboardingStep)
        }
        // Clear any prior demo records for a clean, deterministic screenshot.
        if let existingClasses = try? modelContext.fetch(FetchDescriptor<StudyClass>()) {
            for cls in existingClasses { modelContext.delete(cls) }
        }
        if let existingDecks = try? modelContext.fetch(FetchDescriptor<Deck>()) {
            for d in existingDecks { modelContext.delete(d) }
        }

        let lang = Locale.preferredLanguages.first?.prefix(2).lowercased() ?? "en"
        let content = LocalizedDemoContent.forLanguage(String(lang))

        let bioClass = StudyClass(name: content.class1Name, colorHex: "#14B8A6")
        let histClass = StudyClass(name: content.class2Name, colorHex: "#F59E0B")
        modelContext.insert(bioClass)
        modelContext.insert(histClass)

        let bioDeck = Deck(title: content.deck1Title)
        bioDeck.studyClass = bioClass
        modelContext.insert(bioDeck)

        for (idx, item) in content.cards.enumerated() {
            let card = Flashcard()
            card.capturedAt = Date().addingTimeInterval(Double(idx) * 60)
            card.question = item.q
            card.answer = item.a
            card.explanation = item.exp
            card.difficulty = item.diff
            card.state = .active
            card.reviewCount = item.reviews
            card.correctCount = item.reviews
            card.intervalDays = item.reviews >= 2 ? 7 : (item.reviews == 1 ? 1 : 0)
            card.deck = bioDeck
            bioDeck.flashcards.append(card)
            modelContext.insert(card)
        }

        let deck2 = Deck(title: content.deck2Title)
        deck2.studyClass = bioClass
        modelContext.insert(deck2)
        for idx in 0..<4 {
            let c = Flashcard()
            c.state = .active
            c.question = content.cards[idx % content.cards.count].q
            c.answer = content.cards[idx % content.cards.count].a
            c.difficulty = 3
            c.reviewCount = idx % 3
            c.deck = deck2
            deck2.flashcards.append(c)
            modelContext.insert(c)
        }

        let deck3 = Deck(title: content.deck3Title)
        deck3.studyClass = histClass
        modelContext.insert(deck3)
        for idx in 0..<3 {
            let c = Flashcard()
            c.state = .active
            c.question = content.cards[(idx + 2) % content.cards.count].q
            c.answer = content.cards[(idx + 2) % content.cards.count].a
            c.difficulty = 2
            c.reviewCount = 2
            c.deck = deck3
            deck3.flashcards.append(c)
            modelContext.insert(c)
        }

        // Populate realistic daily streak progress
        for _ in 0..<7 {
            streakManager.recordReview()
        }

        try? modelContext.save()
        seededDeck = bioDeck
    }
}

private struct DemoCardSpec {
    let q: String
    let a: String
    let exp: String
    let diff: Int
    let reviews: Int
}

private struct LocalizedDemoContent {
    let class1Name: String
    let class2Name: String
    let deck1Title: String
    let deck2Title: String
    let deck3Title: String
    let cards: [DemoCardSpec]

    static func forLanguage(_ lang: String) -> LocalizedDemoContent {
        switch lang {
        case "tr":
            return LocalizedDemoContent(
                class1Name: "Biyoloji 101",
                class2Name: "Modern Tarih",
                deck1Title: "Hücre Biyolojisi",
                deck2Title: "Genetik & DNA",
                deck3Title: "Sanayi Devrimi",
                cards: [
                    DemoCardSpec(q: "Mitokondri hücre içinde ATP'yi hangi süreçle üretir?", a: "Oksidatif fosforilasyon", exp: "Elektron taşıma zinciri boyunca proton gradyanı kullanılarak ATP sentezlenir.", diff: 3, reviews: 3),
                    DemoCardSpec(q: "Aktif taşıma pasif taşımadan nasıl ayrılır?", a: "ATP enerjisi harcayarak yoğunluk farkına karşı madde taşır", exp: "Sodyum-potasyum pompası klasik bir aktif taşıma örneğidir.", diff: 2, reviews: 2),
                    DemoCardSpec(q: "DNA replikasyonu hücre döngüsünün hangi evresinde gerçekleşir?", a: "İnterfazın S (Sentez) evresinde", exp: "Hücre bölünmeden önce genetik materyalini eksiksiz kopyalar.", diff: 2, reviews: 3),
                    DemoCardSpec(q: "Golgi aygıtının temel görevi nedir?", a: "Proteinleri paketlemek, işaretlemek ve hedef organellere yönlendirmek", exp: "Hücrenin kargo ve dağıtım merkezi gibi çalışır.", diff: 1, reviews: 2),
                    DemoCardSpec(q: "Enzimler biyokimyasal tepkimeleri nasıl hızlandırır?", a: "Aktivasyon enerjisini düşürerek", exp: "Tepkimenin sonunda tükenmez ve tekrar tekrar kullanılırlar.", diff: 4, reviews: 1),
                    DemoCardSpec(q: "Osmoz nedir?", a: "Suyun yarı geçirgen zardan az yoğun ortamdan çok yoğun ortama geçişi", exp: "Hücre içi su dengesini koruyan özel bir difüzyon türüdür.", diff: 2, reviews: 1),
                    DemoCardSpec(q: "Ribozomların hücredeki görevi nedir?", a: "mRNA şifresine göre protein sentezi yapmak", exp: "Hem prokaryot hem ökaryot hücrelerde bulunur.", diff: 1, reviews: 0),
                    DemoCardSpec(q: "Kloroplastlarda ışığa bağımlı tepkimeler nerede gerçekleşir?", a: "Tilakoit zarlarda", exp: "Klorofil ışık enerjisini yakalayarak ATP ve NADPH üretir.", diff: 5, reviews: 0)
                ]
            )
        case "es":
            return LocalizedDemoContent(
                class1Name: "Biología 101",
                class2Name: "Historia Moderna",
                deck1Title: "Biología Celular",
                deck2Title: "Genética y ADN",
                deck3Title: "Era Industrial",
                cards: [
                    DemoCardSpec(q: "¿Cómo generan las mitocondrias la mayor parte del ATP celular?", a: "Fosforilación oxidativa", exp: "Los protones fluyen por la ATP sintasa en la membrana interna.", diff: 3, reviews: 3),
                    DemoCardSpec(q: "¿En qué se diferencia el transporte activo de la difusión pasiva?", a: "Usa ATP para mover moléculas contra su gradiente", exp: "La bomba de sodio-potasio es el ejemplo clásico.", diff: 2, reviews: 2),
                    DemoCardSpec(q: "¿En qué fase del ciclo celular se replica el ADN?", a: "Fase S (síntesis) de la interfase", exp: "Cada cromosoma se duplica antes de la mitosis.", diff: 2, reviews: 3),
                    DemoCardSpec(q: "¿Cuál es la función principal del aparato de Golgi?", a: "Modificar, clasificar y empaquetar proteínas", exp: "Actúa como el centro de distribución de la célula.", diff: 1, reviews: 2),
                    DemoCardSpec(q: "¿Cómo aceleran las enzimas las reacciones bioquímicas?", a: "Reduciendo la energía de activación", exp: "No se consumen durante la reacción.", diff: 4, reviews: 1),
                    DemoCardSpec(q: "¿Qué define a la ósmosis?", a: "Paso de agua por una membrana semipermeable hacia mayor soluto", exp: "Equilibra la presión osmótica sin gastar ATP.", diff: 2, reviews: 1),
                    DemoCardSpec(q: "¿Cuál es la función de los ribosomas?", a: "Traducir el ARNm en cadenas de proteínas", exp: "Presentes en células procariotas y eucariotas.", diff: 1, reviews: 0),
                    DemoCardSpec(q: "¿Dónde ocurren las reacciones luminosas de la fotosíntesis?", a: "En las membranas de los tilacoides", exp: "La clorofila captura fotones para producir ATP y NADPH.", diff: 5, reviews: 0)
                ]
            )
        case "de":
            return LocalizedDemoContent(
                class1Name: "Biologie 101",
                class2Name: "Moderne Geschichte",
                deck1Title: "Zellbiologie",
                deck2Title: "Genetik & DNA",
                deck3Title: "Industrialisierung",
                cards: [
                    DemoCardSpec(q: "Wie erzeugen Mitochondrien den Großteil des zellulären ATP?", a: "Oxidative Phosphorylierung", exp: "Protonen fließen durch die ATP-Synthase der inneren Membran.", diff: 3, reviews: 3),
                    DemoCardSpec(q: "Wie unterscheidet sich aktiver Transport von passiver Diffusion?", a: "Er nutzt ATP gegen das Konzentrationsgefälle", exp: "Die Natrium-Kalium-Pumpe ist ein klassisches Beispiel.", diff: 2, reviews: 2),
                    DemoCardSpec(q: "In welcher Phase des Zellzyklus wird die DNA repliziert?", a: "In der S-Phase (Synthesephase) der Interphase", exp: "Jedes Chromosom wird vor der Mitose kopiert.", diff: 2, reviews: 3),
                    DemoCardSpec(q: "Was ist die Hauptaufgabe des Golgi-Apparats?", a: "Proteine modifizieren, sortieren und verpacken", exp: "Er arbeitet wie das Verteilzentrum der Zelle.", diff: 1, reviews: 2),
                    DemoCardSpec(q: "Wie beschleunigen Enzyme biochemische Reaktionen?", a: "Durch Senken der Aktivierungsenergie", exp: "Enzyme werden dabei nicht verbraucht.", diff: 4, reviews: 1),
                    DemoCardSpec(q: "Was beschreibt die Osmose?", a: "Wasserfluss durch eine semipermeable Membran zu höherer Konzentration", exp: "Sie gleicht den osmotischen Druck ohne ATP aus.", diff: 2, reviews: 1),
                    DemoCardSpec(q: "Welche Funktion haben Ribosomen?", a: "Übersetzung von mRNA in Proteinketten", exp: "Sie kommen in allen lebenden Zellen vor.", diff: 1, reviews: 0),
                    DemoCardSpec(q: "Wo laufen die lichtabhängigen Reaktionen der Fotosynthese ab?", a: "In den Thylakoidmembranen der Chloroplasten", exp: "Chlorophyll nutzt Lichtenergie für ATP und NADPH.", diff: 5, reviews: 0)
                ]
            )
        case "fr":
            return LocalizedDemoContent(
                class1Name: "Biologie 101",
                class2Name: "Histoire Moderne",
                deck1Title: "Biologie Cellulaire",
                deck2Title: "Génétique & ADN",
                deck3Title: "Ère Industrielle",
                cards: [
                    DemoCardSpec(q: "Comment les mitochondries produisent-elles la majorité de l'ATP ?", a: "Phosphorylation oxydative", exp: "Le gradient de protons alimente l'ATP synthase.", diff: 3, reviews: 3),
                    DemoCardSpec(q: "Quelle différence entre transport actif et diffusion passive ?", a: "Le transport actif consomme de l'ATP contre le gradient", exp: "La pompe sodium-potassium en est l'exemple type.", diff: 2, reviews: 2),
                    DemoCardSpec(q: "Pendant quelle phase du cycle cellulaire l'ADN est-il répliqué ?", a: "La phase S (synthèse) de l'interphase", exp: "Chaque chromosome est copié avant la mitose.", diff: 2, reviews: 3),
                    DemoCardSpec(q: "Quel est le rôle principal de l'appareil de Golgi ?", a: "Modifier, trier et emballer les protéines", exp: "C'est le centre de tri et d'expédition de la cellule.", diff: 1, reviews: 2),
                    DemoCardSpec(q: "Comment les enzymes accélèrent-elles une réaction ?", a: "En abaissant l'énergie d'activation", exp: "Elles restent intactes à la fin de la réaction.", diff: 4, reviews: 1),
                    DemoCardSpec(q: "Qu'est-ce que l'osmose ?", a: "Passage de l'eau vers le milieu le plus concentré en soluté", exp: "Équilibre la pression osmotique sans dépenser d'ATP.", diff: 2, reviews: 1),
                    DemoCardSpec(q: "Quel est le rôle des ribosomes ?", a: "Traduire l'ARNm en chaînes de protéines", exp: "Présents chez les procaryotes et les eucaryotes.", diff: 1, reviews: 0),
                    DemoCardSpec(q: "Où ont lieu les réactions photochimiques de la photosynthèse ?", a: "Dans les membranes des thylakoïdes", exp: "La chlorophylle capte la lumière pour produire ATP et NADPH.", diff: 5, reviews: 0)
                ]
            )
        case "pt":
            return LocalizedDemoContent(
                class1Name: "Biologia 101",
                class2Name: "História Moderna",
                deck1Title: "Biologia Celular",
                deck2Title: "Genética e DNA",
                deck3Title: "Era Industrial",
                cards: [
                    DemoCardSpec(q: "Como as mitocôndrias geram a maior parte do ATP celular?", a: "Fosforilação oxidativa", exp: "Os prótons passam pela ATP sintase na membrana interna.", diff: 3, reviews: 3),
                    DemoCardSpec(q: "Como o transporte ativo difere da difusão passiva?", a: "Usa ATP para mover moléculas contra o gradiente", exp: "A bomba de sódio-potássio é o exemplo clássico.", diff: 2, reviews: 2),
                    DemoCardSpec(q: "Em qual fase do ciclo celular ocorre a replicação do DNA?", a: "Fase S (síntese) da interfase", exp: "Cada cromossomo é duplicado antes da mitose.", diff: 2, reviews: 3),
                    DemoCardSpec(q: "Qual é a função principal do complexo de Golgi?", a: "Modificar, classificar e empacotar proteínas", exp: "Funciona como o centro de distribuição da célula.", diff: 1, reviews: 2),
                    DemoCardSpec(q: "Como as enzimas aceleram reações bioquímicas?", a: "Reduzindo a energia de ativação", exp: "Não são consumidas ao final da reação.", diff: 4, reviews: 1),
                    DemoCardSpec(q: "O que define a osmose?", a: "Movimento da água por membrana semipermeável rumo a maior soluto", exp: "Equilibra a pressão osmótica sem gastar ATP.", diff: 2, reviews: 1),
                    DemoCardSpec(q: "Qual é a função dos ribossomos?", a: "Traduzir o mRNA em cadeias de proteínas", exp: "Presentes em células procariontes e eucariontes.", diff: 1, reviews: 0),
                    DemoCardSpec(q: "Onde ocorrem as reações luminosas da fotossíntese?", a: "Nas membranas dos tilacoides", exp: "A clorofila capta fótons para produzir ATP e NADPH.", diff: 5, reviews: 0)
                ]
            )
        default:
            return LocalizedDemoContent(
                class1Name: "Biology 101",
                class2Name: "Modern History",
                deck1Title: "Cell Biology",
                deck2Title: "Genetics & DNA",
                deck3Title: "Industrial Era",
                cards: [
                    DemoCardSpec(q: "How do mitochondria generate most of a cell's ATP?", a: "Oxidative phosphorylation", exp: "Protons flow down their gradient through ATP synthase along the inner membrane.", diff: 3, reviews: 3),
                    DemoCardSpec(q: "How does active transport differ from passive diffusion?", a: "It uses ATP to move molecules against their concentration gradient", exp: "The sodium-potassium pump is a classic active transport example.", diff: 2, reviews: 2),
                    DemoCardSpec(q: "During which phase of the cell cycle does DNA replicate?", a: "The S (Synthesis) phase of interphase", exp: "Each chromosome is copied before mitosis begins.", diff: 2, reviews: 3),
                    DemoCardSpec(q: "What is the primary role of the Golgi apparatus?", a: "Modifying, sorting, and packaging proteins for secretion", exp: "Think of it as the cell's postal distribution hub.", diff: 1, reviews: 2),
                    DemoCardSpec(q: "How do enzymes accelerate biochemical reactions?", a: "By lowering the activation energy barrier", exp: "Enzymes are not consumed and can catalyze repeated cycles.", diff: 4, reviews: 1),
                    DemoCardSpec(q: "What defines osmosis across a cell membrane?", a: "Water moving through a semipermeable membrane toward higher solute concentration", exp: "It balances osmotic pressure without spending cellular ATP.", diff: 2, reviews: 1),
                    DemoCardSpec(q: "What is the core function of ribosomes?", a: "Translating mRNA into polypeptide chains (proteins)", exp: "Present in both prokaryotic and eukaryotic cells.", diff: 1, reviews: 0),
                    DemoCardSpec(q: "Where do light-dependent photosynthesis reactions occur?", a: "In the thylakoid membranes of chloroplasts", exp: "Chlorophyll captures photons to produce ATP and NADPH.", diff: 5, reviews: 0)
                ]
            )
        }
    }
}
#endif
