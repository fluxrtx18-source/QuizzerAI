import Foundation

// MARK: - Step

enum OnboardingStep: Int, CaseIterable {
    case welcome          = 0
    case carousel         = 1
    case goalQ            = 2
    case levelQ           = 3
    case painPoints       = 4
    case socialProof      = 5
    case solution         = 6
    case cameraPermission = 7
    case appDemo          = 8
    case processing       = 9
    case valueDelivery    = 10
    case paywall          = 11
}

// MARK: - Question

struct OnboardingQuestion {
    let speechBubble: String
    let options: [String]
}

enum OnboardingQuestions {
    // Named keys for the two goal options that drive a personalised headline in
    // PersonalisedSolutionData.headline(for:). Keeping them here (next to the
    // canonical option strings) means a copy update only needs to be made in ONE
    // place — the constant, the options array, and the switch all stay in sync.
    static let goalMemorize = "📚 Memorize lecture notes faster"
    static let goalAceExam  = "🎯 Ace an upcoming exam"

    static let goal = OnboardingQuestion(
        speechBubble: "What's your main goal with QuizzerAI?",
        options: [
            goalMemorize,
            goalAceExam,
            "📖 Review textbook chapters",
            "🧠 Build long-term memory",
            "💼 Professional certification",
            "✏️ Something else"
        ]
    )

    static let level = OnboardingQuestion(
        speechBubble: "Where are you in your learning journey?",
        options: [
            "🏫 High School",
            "🎓 College / University",
            "🔬 Grad School",
            "🌱 Self-Learning",
            "💼 Professional Training",
            "🗺️ Other"
        ]
    )
}

// MARK: - Pain Points

enum OnboardingPainPoints {
    static let speechBubble = "What gets in the way of studying?"
    static let options: [String] = [
        "⏱️ Making flashcards takes forever",
        "😴 Re-reading notes doesn't help me remember",
        "📱 I forget to study consistently",
        "💸 Other apps make me pay before I try",
        "☁️ I don't want my notes going to the cloud",
        "📝 Writing out cards is tedious",
        "📊 I can't tell if I'm actually making progress"
    ]
}

// MARK: - Social Proof

struct Testimonial: Identifiable {
    let id = UUID()
    let initials: String
    let name: String
    let persona: String          // e.g. "College Student", "Med Student"
    let stars: Int               // 1–5
    let review: String
}

enum SocialProofData {
    static let headline = "Join thousands of students studying smarter"
    static let subtitle = "Here's what learners like you are saying"

    static let testimonials: [Testimonial] = [
        Testimonial(
            initials: "JM",
            name: "Jake M.",
            persona: "Pre-Med Student",
            stars: 5,
            review: "I scanned 40 pages of anatomy notes and had a full deck in under a minute. Saved me hours before my midterm."
        ),
        Testimonial(
            initials: "SR",
            name: "Sofia R.",
            persona: "College Sophomore",
            stars: 5,
            review: "Finally an app that actually works offline. I study on the subway and never worry about data or privacy."
        ),
        Testimonial(
            initials: "DK",
            name: "David K.",
            persona: "Self-Learner",
            stars: 5,
            review: "I've tried Anki, Quizlet, you name it. Nothing beats pointing your camera at a page and getting cards instantly."
        )
    ]
}

// MARK: - Personalised Solution

struct SolutionItem: Identifiable {
    let id = UUID()
    let icon: String           // SF Symbol
    let painPoint: String      // grey "before" label
    let solution: String       // bold "after" label
}

enum PersonalisedSolutionData {
    static let items: [SolutionItem] = [
        SolutionItem(
            icon: "bolt.fill",
            painPoint: "Hours making flashcards",
            solution: "Your full deck is ready in seconds — just scan the page"
        ),
        SolutionItem(
            icon: "brain.head.profile",
            painPoint: "Notes that don't stick",
            solution: "AI pulls out the testable facts, not filler text"
        ),
        SolutionItem(
            icon: "lock.shield.fill",
            painPoint: "Privacy worries",
            solution: "100% on-device — your notes never leave your phone"
        ),
        SolutionItem(
            icon: "gift.fill",
            painPoint: "Paying before you try",
            solution: "Your first 5 page scans are completely free"
        )
    ]

    static func headline(for goal: String) -> String {
        // Case-insensitive keyword match so emoji-prefixed option strings and
        // free-form goals both resolve to the right personalised headline.
        if goal.localizedCaseInsensitiveContains("exam") {
            return "Here's how QuizzerAI gets you exam-ready"
        }
        if goal.localizedCaseInsensitiveContains("memor") {
            return "Here's how QuizzerAI makes things stick"
        }
        return "Here's how QuizzerAI works for you"
    }
}

// MARK: - Demo Flashcards

struct DemoFlashcard: Identifiable {
    let id = UUID()
    let subject: String
    let question: String
    let answer: String
    let accentHex: String
}

enum DemoFlashcards {
    static let cards: [DemoFlashcard] = [
        DemoFlashcard(
            subject: "Physics",
            question: "What is Newton's First Law of Motion?",
            answer: "An object at rest stays at rest, and an object in motion stays in motion — unless acted on by an external force.",
            accentHex: "#0EA5E9"
        ),
        DemoFlashcard(
            subject: "Biology",
            question: "What is photosynthesis?",
            answer: "The process plants use to convert sunlight, CO₂, and water into glucose and oxygen.",
            accentHex: "#10B981"
        ),
        DemoFlashcard(
            subject: "Maths",
            question: "What is the quadratic formula?",
            answer: "x = (−b ± √(b² − 4ac)) / 2a\nSolves any equation of the form ax² + bx + c = 0.",
            accentHex: "#F59E0B"
        )
    ]
}

// MARK: - Feature card (carousel step)

struct FeatureCard: Identifiable {
    let id = UUID()
    let icon: String          // SF Symbol name
    let label: String
    let headline: String
    let body: String
    let accentHex: String
}

extension FeatureCard {
    static let all: [FeatureCard] = [
        FeatureCard(
            icon: "camera.viewfinder",
            label: "Scan Anything",
            headline: "Point. Shoot. Done.",
            body: "Capture any textbook page or handwritten note with your camera.",
            accentHex: "#0EA5E9"
        ),
        FeatureCard(
            icon: "sparkles",
            label: "AI Extracts Cards",
            headline: "On-device AI, zero cloud.",
            body: "Apple Intelligence reads your scan and generates question & answer pairs — no internet needed.",
            accentHex: "#00C6FF"
        ),
        FeatureCard(
            icon: "bolt.fill",
            label: "Cram Anywhere",
            headline: "Flip. Track. Repeat.",
            body: "Study with tap-to-flip cards and track your score session by session.",
            accentHex: "#FF6B6B"
        )
    ]
}

// UserDefaultsKeys is defined in Utilities/UserDefaultsKeys.swift
