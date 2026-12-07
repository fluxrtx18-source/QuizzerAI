# QuizzerAI — App Store Preview Video Storyboard

## Specs
| Field | Value |
|-------|-------|
| Duration | 15–28 seconds (sweet spot: 20s) |
| Orientation | Portrait |
| Resolution | 1080 × 1920 px (iPhone 15 Pro Max) |
| Format | MP4 or MOV, H.264, 30fps |
| Audio | Optional — most users watch muted |
| First frame | Poster frame shown in search (make it the scanner) |
| Apple requirement | No static title cards in first 3 seconds |

---

## Scene Breakdown

### Scene 1: The Problem (0–3s)
**Visual:** Textbook open on desk. Close-up of handwritten notes.
**No text overlay** — pure visual hook.
**Action:** Hand reaches for phone.
**Goal:** Instant relatability for students.

---

### Scene 2: Scan (3–9s)
**Visual:** Live viewfinder over a textbook page. The shutter button taps.
**Overlay text (bottom):** `"Point. Tap. Done."`
**Action:**
1. Phone camera aligns over textbook page
2. Tap the large shutter button
3. Green scan progress animation
4. DocumentCamera captures multiple pages (show 2–3 page thumbnails appear)

**Why this scene:** This is the core value prop — it must feel effortless.

---

### Scene 3: AI Magic (9–14s)
**Visual:** Processing animation → flashcard appears with question/answer extracted from the scanned page.
**Overlay text:** `"AI creates flashcards instantly"`
**Action:**
1. Show the processing spinner (brief — under 1s)
2. Flashcard slides in with clean question on front
3. Tap to flip → answer revealed
4. Show 3–4 cards rapidly (convey quantity)

**Why this scene:** Demonstrates the payoff immediately after scanning.

---

### Scene 4: Smart Study (14–19s)
**Visual:** CramModeView swipe interface. Cards being swiped left/right.
**Overlay text:** `"Study smarter with spaced repetition"`
**Action:**
1. Swipe card right (correct) → green flash
2. Swipe card left (wrong) → will review again
3. SM-2 scheduling animation (subtle "Next review: Tomorrow")
4. Streak counter increments

**Why this scene:** Shows the study loop, not just card creation.

---

### Scene 5: CTA (19–23s)
**Visual:** App icon + clean background (brand purple).
**Overlay text:**
- Large: `"QuizzerAI"`
- Sub: `"Scan. Learn. Ace it."`
- Small: `"Free to start"`
**Action:** Subtle scale-in of app icon.

---

## Poster Frame (Search Thumbnail)
Use **Scene 2 frame** (scanner over textbook) — most compelling, immediately communicates function.

---

## Captions (for muted viewing — add as burned-in subtitles or text overlays)
| Timestamp | Text |
|-----------|------|
| 3–6s | "Scan any textbook page" |
| 9–12s | "AI builds your flashcards" |
| 14–18s | "Smart review — never forget again" |
| 19–23s | "Free to start" |

---

## Tools to Create This
| Tool | Use | Cost |
|------|-----|------|
| **Xcode Simulator** | Record the actual UI flows | Free |
| **QuickTime Screen Recording** | Capture on real device | Free |
| **Final Cut Pro / CapCut** | Edit, add text overlays, transitions | $0–$300 |
| **Rotato / ScreenSnapAI** | Add device frame (iPhone mockup) | $29–$79 |
| **Canva (video)** | Simple text overlays | Free tier |

---

## Recording Checklist
- [ ] Enable Do Not Disturb — no notification banners
- [ ] Set battery to 100% (no low-battery UI)
- [ ] Use a real textbook page with clear text (not Lorem Ipsum)
- [ ] Warm up the AI engine before recording (avoid cold-start lag)
- [ ] Record at 2× speed, slow down in edit if needed
- [ ] Test on an actual device (not simulator) for authentic UI feel
- [ ] Export at 1080×1920 for iPhone 6.9" (iPhone 15 Pro Max)

---

## App Store Submission Notes
- Upload under **App Preview** (not Screenshots) in App Store Connect
- One preview per device size (6.9" and 6.1" recommended)
- Poster frame: tap the camera icon when uploading to select your thumbnail frame
- Apple review: previews are manually reviewed — avoid UI bugs on screen
