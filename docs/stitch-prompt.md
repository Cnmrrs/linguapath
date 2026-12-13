# Google Stitch prompt: LinguaPath (Apple HIG, Liquid Glass)

Paste the block below into Stitch (Mobile, iPhone 16 Pro 393×852). Then ask for each screen separately, using the "Screens" list.

---

```
Design a native iOS 26 app called "LinguaPath", an AI language-learning app for English and German learners. It must look 100% like a first-party Apple app (think Fitness, Journal, Health, Freeform). Follow Apple's Human Interface Guidelines strictly. No Material Design, no Android patterns, no web-dashboard look, no generic gradient blobs.

PLATFORM AND STRUCTURE
- iPhone, portrait, 393×852 points, status bar and home indicator visible, content respects safe areas.
- Top-level navigation: a floating Liquid Glass tab bar at the bottom, a rounded capsule inset ~16pt from the screen edges, 4 tabs: Today, Practice, Progress, Settings. Single-word labels, filled SF Symbols (house.fill, bubble.left.and.text.bubble.right.fill, chart.bar.fill, gearshape.fill). The selected tab sits on a soft glass "lens" pill that looks like it could slide between tabs.
- Large titles (34pt bold) that collapse into an inline glass navigation bar on scroll.
- Tabs navigate and never act. Screen actions live in the toolbar or in one floating primary button above the tab bar.

LIQUID GLASS (match Apple's material exactly)
- Glass is ONLY for the floating functional layer: tab bar, nav/toolbar buttons, sheets, the floating primary action, toasts. NEVER on content cards, list rows or backgrounds.
- Look: translucent, slightly brightened and saturated backdrop blur; a thin bright specular rim along the top-left edge that fades around the shape; a faint inner glow at the top; a subtle edge refraction that bends content behind the rim; soft shadow underneath. Capsule and circle shapes, concentric corner radii.
- Two variants: Regular (default, readable everywhere) and Clear (more transparent, only over rich media, with a dimming layer under the labels).
- Glass stays monochrome. Color appears only on the single primary action (tinted glass in the accent color with white label).
- Scroll edge effect: content softly blurs and fades under the top bar and the tab bar instead of a hard divider.
- Glass buttons near each other merge like liquid droplets (GlassEffectContainer behavior).

COLOR (semantic, light and dark)
- Accent: Indigo #4F4BD8 (light) / #5E5CE6 (dark). Only on primary actions, selection and progress.
- Skill colors (each one means only one thing): Speaking #C4472B, Listening #2F6FDB, Reading/Vocabulary #17784F, Grammar #7A4FD6. Used as small symbol tiles and ring segments, never as large backgrounds.
- Backgrounds: grouped background #F2F2F7 (light) / #000000 (dark); cells #FFFFFF / #1C1C1E; secondary cells #F2F2F7 / #2C2C2E.
- Labels: primary #000 / #FFF, secondary rgba(60,60,67,.6) / rgba(235,235,245,.6). Separators hairline.
- Success #248A3D / #30D158, error #D70015 / #FF453A. Never convey meaning by color alone: pair with a symbol and text.
- All text at least 4.5:1 contrast (3:1 for 18pt+ or bold).

TYPOGRAPHY
- SF Pro only (SF Pro Rounded allowed for big numbers like streak count). Dynamic Type scale:
  Large Title 34 bold, Title 1 28 bold, Title 2 22 bold, Headline 17 semibold, Body 17 regular, Subheadline 15, Footnote 13, Caption 11.
- Title-style capitalization for buttons and titles ("Start Lesson", "Continue"). Short, direct copy.

LAYOUT AND COMPONENTS
- iOS inset grouped lists (corner radius 26, 16pt side margins), 8pt grid, generous whitespace.
- Touch targets at least 44×44pt. Circular glass icon buttons are 44pt.
- System components: segmented controls, toggles, steppers, sheets with grabber and medium/large detents, SF Symbols in matching weight to adjacent text.
- One signature element: the "Today ring", a single large activity-style ring made of the four skill-color segments showing today's goal progress, with the day streak in SF Pro Rounded in the center. Everything else is quiet.

SCREENS
1. Today: large title "Today"; the Today ring card; "Next Lesson" card (unit name, skill tile, duration, chevron); daily plan list with 3–4 rows (skill symbol tile, title, minutes, checkmark when done); floating tinted-glass "Start Lesson" button above the tab bar.
2. Lesson (full-screen, no tab bar): glass close button (xmark, 44pt circle) top-left, thin progress capsule top-center, exercise content (a sentence with a missing word, 4 answer options as large grouped rows), bottom floating glass bar with "Check" as the tinted primary button. Feedback state: a glass panel rises from the bottom with a green checkmark or red xmark, the correct answer, and a "Continue" button.
3. Practice / AI Tutor chat: inline title "Tutor", messages as iOS-style bubbles (user in accent, tutor in secondary cell color), inline grammar correction chips; bottom floating glass input bar with a 44pt glass mic button, a rounded glass text field and a send button. Recording state tints only the mic red.
4. Progress: large title; weekly bar chart in Swift Charts style (one color, rounded bars, axis labels in secondary); skill breakdown rows with small rings; streak and XP stat cells; vocabulary count.
5. Settings: inset grouped list. Sections: Account (avatar, name, "Signed in with Apple", sync status "Synced just now"), Learning (language, level, daily goal stepper), Appearance (segmented control Automatic / Light / Dark; segmented control Glass: Clear / Regular / Tinted; a live preview tile showing a draggable glass capsule floating over the four skill-color stripes), AI (provider picker, API key row with lock symbol), Siri & Widgets, About. Destructive "Delete Account" in red at the bottom, with confirmation.
6. Sign-in sheet (medium detent, grabber): app symbol, "Save Your Progress" title, black "Continue with Apple" button (white in dark mode) at full width, height 50; divider "or"; email and password fields as grouped rows; segmented "Create Account / Sign In"; "Forgot Password?" text button; "Not Now" in the toolbar.
7. Onboarding (3 steps, no tab bar): glass back button, big friendly SF Symbol hero, title, short body, choice rows (language, level, goal); floating tinted-glass "Continue" button; "I Have an Account" text button on the first step.

STATES AND ACCESSIBILITY
- Provide each screen in Light and Dark mode.
- Show one screen with Reduce Transparency (glass becomes solid opaque cells with a hairline border) and one with Increase Contrast.
- Empty states invite the next action ("No lessons yet. Build Your Plan").
- Layouts must survive the largest Dynamic Type sizes; nothing truncates critical info.

MOTION (annotate, Stitch can't animate)
- Critically damped springs (no bounce on functional UI), tab-bar lens pill slides between tabs, glass buttons scale up slightly (1.08) and brighten on press, sheets follow the finger 1:1 and settle with momentum.

AVOID: neon, glassmorphism on cards, heavy drop shadows, Material FABs, hamburger menus, top tab strips, emoji as icons, cream/serif/terracotta templates, more than one accent color on a screen.
```

---

## Follow-up prompts (one per screen)

- "Now the Today screen in Light mode, then the same in Dark mode."
- "Lesson screen in the feedback state (correct answer), Dark mode."
- "Settings, scrolled to the Appearance section; the glass preview capsule is mid-drag."
- "Sign-in sheet over the Today screen, medium detent, Light mode."
- "Today screen with Reduce Transparency on: glass replaced by solid cells."
