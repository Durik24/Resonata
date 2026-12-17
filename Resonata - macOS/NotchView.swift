import AppKit
import SwiftUI

struct NotchView: View {
    @ObservedObject var model: NotchModel

    var notchSize: CGSize { model.notchSize }
    /// No hardware cutout means the middle of the pill is usable space.
    private var hasRealNotch: Bool { model.hasRealNotch }

    /// Non-nil while the user owns the playhead — during a drag, and briefly
    /// after, so the once-a-second poll doesn't yank the knob back to where the
    /// track was before the seek landed.
    // Not private: the expanded panel lives in an extension in
    // NotchView+Expanded.swift and reads this state and the animations.
    @State var scrubFraction: Double?
    @State var isScrubbing = false
    @State var isHoveringBar = false

    /// The song has been the same one for a moment. A song's length can
    /// arrive a beat after its title; only one still without a length once
    /// this is set is a live stream — see `isLiveStream`.
    @State var liveSettled = false

    /// Accent pulled from the album art, used for the background wash.
    // Not private: the expanded panel and its calendar take their colour
    // from it too.
    @State var accent: Color?

    // Settings, read here so a change in the settings window re-renders.
    @AppStorage(Preferences.Key.animationSpeed) private var speedSetting = AnimationSpeed.normal.rawValue
    /// The open panel's content is still in the view, closing — see `content`.
    /// The pointer is on one of Claude Code's rings in the top bar.
    @State var claudeHover = false
    @State private var lingering = false
    /// The cover's flight between the pill and the panel — see `flyingCover`.
    /// `landed` is the state the last open or close has finished arriving
    /// at; `inFlight` covers a flight turned round halfway, when the two
    /// agree again although nothing has landed.
    @State private var landed = false
    @State private var inFlight = false
    /// Where the big cover sits in the music page, as the page lays it out.
    @State var coverInPage = CGRect(x: 0, y: 0, width: NotchView.coverSize, height: NotchView.coverSize)
    @AppStorage(Preferences.Key.waveColour) private var waveColourSetting = WaveColour.album.rawValue
    @AppStorage(Preferences.Key.customWaveColour) private var customWaveHex = "#FFFFFF"
    @AppStorage(Preferences.Key.showLyrics) var showLyricsSetting = true
    @AppStorage(Preferences.Key.showCalendar) var showCalendarSetting = true

    /// The open panel with the calendar beside the player, and without it.
    static let expandedWidth: CGFloat = 640
    static let expandedWidthWithoutCalendar: CGFloat = 470
    /// The calendar column, right of the divider.
    static let calendarWidth: CGFloat = 196
    /// Tall enough to seat the content below the cutout without cramping it.
    /// The same for every page and every song: the lyric is one line under
    /// the artist now, so the panel no longer grows when lyrics turn up.
    static let expandedHeight: CGFloat = 204
    /// The wave's strip along the bottom of the expanded panel.
    static let waveHeight: CGFloat = 26

    /// The song-change peek: the playing pill, slid out to the right past the
    /// bars by this much, with the title and artist in the new space.
    static let peekExtraWidth: CGFloat = 118

    /// A message that drops down: the pill at its own width, taller by this
    /// much, with the file's picture and two lines under the cutout.
    static let dropHeight: CGFloat = 62

    /// The peek's shape — shared with `NotchPanelController` so the window,
    /// the shape and the click target agree. Sideways it keeps the pill's
    /// height and grows by `peekExtraWidth`, to either side; downwards it
    /// keeps the width and grows by `dropHeight`.
    static func peekSize(notch: CGSize, scale: CGFloat, side: PeekSide = .right) -> CGSize {
        let width = notch.width + NotchMetrics.contentWidth(scale: scale)
        let height = notch.height + NotchMetrics.collapsedExtraHeight
        switch side {
        case .right, .left: return CGSize(width: width + peekExtraWidth, height: height)
        case .down: return CGSize(width: width, height: height + dropHeight)
        }
    }

    /// The window during a peek: symmetric about the notch, so the notch
    /// stays at its centre, and wide enough for the shape shifted to its
    /// side. Dropped down, the shape isn't shifted at all.
    static func peekWindowSize(notch: CGSize, scale: CGFloat, side: PeekSide = .right) -> CGSize {
        let shape = peekSize(notch: notch, scale: scale, side: side)
        return CGSize(width: shape.width + abs(2 * peekShift(side)), height: shape.height)
    }

    /// How far to the right the peeking shape sits, so the edge on the far
    /// side of the slide doesn't move: half of what it grew by, negative to
    /// the left.
    static func peekShift(_ side: PeekSide) -> CGFloat {
        switch side {
        case .right: peekExtraWidth / 2
        case .left: -peekExtraWidth / 2
        case .down: 0
        }
    }

    /// The pill's bottom corners while a file hangs under it: rounder, as a
    /// taller shape wants.
    static let dropRadius: CGFloat = 16

    /// One spring, one clock.
    ///
    /// Everything that moves during an expand — the frame, the shape's radii,
    /// the padding, the artwork — has to be driven by *this and nothing else*.
    /// Stacking a `withAnimation` at the call site on top of `.animation`
    /// modifiers gives the container and its contents separate springs, and two
    /// springs that disagree by even a little read as broken.
    ///
    /// A quick spring: visible as motion, over before it registers as a wait.
    ///
    /// This was walked all the way down to a hard cut while chasing an
    /// "opens slowly" report that turned out to be SwiftUI not rendering at
    /// all until something unrelated woke it (see `NotchPanelController`).
    /// With rendering fixed, a 0.22s spring is what the open should feel like.
    ///
    /// Everything that changes size — the panel opening and closing, the pill
    /// widening for a track, narrowing when it stops, the lyrics row arriving
    /// — settles on this one spring. Unhurried on purpose: long enough to be
    /// watched, damped enough to land without a wobble.
    var settle: Animation { (AnimationSpeed(rawValue: speedSetting) ?? .normal).spring }

    /// The same, for the panel opening — see `AnimationSpeed.openSpring`.
    var settleOpen: Animation { (AnimationSpeed(rawValue: speedSetting) ?? .normal).openSpring }

    /// The same, for the panel closing — see `AnimationSpeed.closeSpring`.
    var settleClosed: Animation { (AnimationSpeed(rawValue: speedSetting) ?? .normal).closeSpring }

    /// Fades for content swapping in place: artwork, titles, glyphs.
    var fade: Animation { (AnimationSpeed(rawValue: speedSetting) ?? .normal).fade }

    /// The content swap is a crossfade, deliberately *not* a spring. A scale or
    /// slide transition here competes with the box stretching underneath it,
    /// which is the other half of what looks wrong.
    private static let crossfade = AnyTransition.opacity
        .animation(.easeInOut(duration: 0.22))

    /// The closed row fades back in on close as before, but on open it's
    /// gone in the first frame. Fading it out — 0.22 s, and even 0.08 s —
    /// drew it, the song peek's title included, into the panel growing
    /// around it: a blip of text at the top of every open from a hover peek.
    ///
    /// On close it waits for the open content's 0.1 s fade before coming
    /// in, so the two never show at once.
    private static let closedSwap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeOut(duration: 0.2).delay(0.12)),
        removal: .identity
    )

    /// The wave fades in with the panel and is gone early on the way back:
    /// it rides the bottom edge, which on a close is heading for the pill.
    private static let waveSwap = AnyTransition.asymmetric(
        insertion: .opacity.animation(.easeInOut(duration: 0.22)),
        removal: .opacity.animation(.easeOut(duration: 0.1))
    )

    /// The open panel's content zooms out of the notch and comes into focus
    /// rather than just fading: NotchNook's scale-and-blur. The scale rides
    /// the box's own spring (see `content`); the blur and the fade keep
    /// their own, shorter clock.
    ///
    /// On close it goes back the way it came — but not as this transition's
    /// removal. See `content` and `Recede`.
    private var focusIn: AnyTransition {
        .asymmetric(
            insertion: AnyTransition.modifier(
                active: Zoom(scale: closedScale),
                identity: Zoom(scale: 1)
            ).animation(settleOpen).combined(with: AnyTransition.modifier(
                active: Defocus(radius: 10, opacity: 0),
                identity: Defocus(radius: 0, opacity: 1)
            ).animation(.easeOut(duration: 0.32))),
            removal: .identity
        )
    }

    /// The pill's height as a share of the open panel's: how small the
    /// content is when the box around it has closed.
    private var closedScale: CGFloat {
        (notchSize.height + NotchMetrics.collapsedExtraHeight) / model.expandedHeight
    }

    /// The closed pill's size, swollen by `hoverGrowth` when asked — shared
    /// with `NotchPanelController`, so the window and the click target grow
    /// with the shape.
    static func collapsedSize(model: NotchModel, grown: Bool) -> CGSize {
        let base = CGSize(
            width: model.notchSize.width
                + (model.showsCollapsedContent ? NotchMetrics.contentWidth(scale: model.pillScale) : 0),
            height: model.notchSize.height + NotchMetrics.collapsedExtraHeight)
        guard grown else { return base }
        return CGSize(width: base.width + NotchMetrics.hoverGrowth.width,
                      height: base.height + NotchMetrics.hoverGrowth.height)
    }

    /// Device-space black, deliberately not `Color.black`.
    ///
    /// `Color.black` is sRGB and gets colour-managed into the display's
    /// profile, which on a wide-gamut panel can land a hair above zero — enough
    /// that the pill reads as very dark grey next to the bezel rather than
    /// disappearing into it. Device space skips the conversion and drives the
    /// pixels to a true 0,0,0.
    ///
    /// That's as dark as a display can go. On the laptop the real cutout is
    /// unlit hardware, so it will always be a touch darker than any lit pixel;
    /// no colour value can close that gap.
    static let panelBlack = Color(
        nsColor: NSColor(deviceRed: 0, green: 0, blue: 0, alpha: 1)
    )

    private var size: CGSize {
        if !model.isExpanded, model.peeking {
            // The swell stays on through a hover peek — the pointer is still there.
            let peek = Self.peekSize(notch: notchSize, scale: model.pillScale, side: model.peekSide)
            guard model.hovering else { return peek }
            return CGSize(width: peek.width + NotchMetrics.hoverGrowth.width,
                          height: peek.height + NotchMetrics.hoverGrowth.height)
        }
        if !model.isExpanded, model.hovering { return Self.collapsedSize(model: model, grown: true) }
        return model.isExpanded
            ? CGSize(width: model.expandedWidth, height: model.expandedHeight)
            // Idle shrinks the pill back to the bare cutout, not just blacks it
            // out — an idle pill that keeps the full playing width stays
            // visibly longer than the hardware notch.
            : CGSize(width: notchSize.width
                        + (model.showsCollapsedContent ? NotchMetrics.contentWidth(scale: model.pillScale) : 0),
                     // Height offset applies in every collapsed state, playing
                     // or not — otherwise the pill changes height when the
                     // music stops, which is visible as a twitch.
                     height: notchSize.height + NotchMetrics.collapsedExtraHeight)
    }

    private var shape: NotchShape {
        // Collapsed top radius is 0 on purpose: it's the concave flare that
        // curves the top corners *outward* into the bezel, and at this size it
        // reads as the shape tapering off rather than as a notch. Zero gives
        // straight vertical sides, rounded only along the bottom.
        //
        // It also happens to be the floor on how far out content can sit — the
        // shape's body starts that many points in from the edge — so at 0
        // nothing is held back either.
        NotchShape(
            topRadius: model.isExpanded ? 12 : 0,
            bottomRadius: model.isExpanded ? 24 : 7 * model.pillScale
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                // A soft wave along the bottom edge, in the album's colour.
                // It has the bottom strip to itself — the content stops above
                // it (see `expanded`) — so it never runs through the lyrics.
                if model.isExpanded && model.shownTab == .music {
                    MusicWave(color: waveColour,
                              isAnimating: isLive)
                        .frame(height: Self.waveHeight)
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: .bottom)
                        .padding(.horizontal, 22)
                        .padding(.bottom, 8)
                        .allowsHitTesting(false)
                        .transition(Self.waveSwap)
                }

                content
            }
            // The notch itself: size, radii, fills, clip and hit shape, all
            // in one animatable modifier — see `NotchFrame` for why it has
            // to be one, and why the top alignment lives inside it.
            .modifier(NotchFrame(
                size: size,
                topRadius: model.isExpanded ? 12 : 0,
                bottomRadius: model.isExpanded ? 24 : (dropped ? Self.dropRadius : 7 * model.pillScale),
                xOffset: !model.isExpanded && model.peeking ? Self.peekShift(model.peekSide) : 0,
                background: { shape in
                    // Plain rectangles, not `shape.fill`: `NotchFrame` clips
                    // them to the silhouette anyway. A gradient filling a
                    // custom shape is painted by Core Graphics on the main
                    // thread, again for every frame the shape changes on —
                    // profiled at about 60 ms of an open, in the frames where
                    // the panel moves fastest. A bare gradient is a layer the
                    // GPU stretches.
                    AnyView(ZStack {
                        Self.panelBlack
                        // The wash sits *over* solid black, never replacing
                        // it — the collapsed pill has to stay black enough to
                        // pass for the bezel, and a gradient that bottoms out
                        // anywhere above black would give the illusion away.
                        accentWash
                    })
                }
            ))
            // Size animations live *here*, on the shape, and never at the
            // root: the root frame fills the window, whose height jumps
            // 32 → 280 on open, and animating that frame centred the whole
            // panel mid-window and slid it up. Here, the shape grows out of
            // the notch and the frame around it simply snaps to fit.
            .animation(model.isExpanded ? settleOpen : settleClosed, value: model.isExpanded)
            .animation(settle, value: model.showsCollapsedContent)
            .animation(settle, value: model.peeking)
            // A message taking over from the song's peek, or handing back to
            // it: out one way, straight to out the other.
            .animation(settle, value: model.peekSide)
            .animation(settle, value: model.tab)
            // The hover swell eases in and out without overshoot. A bouncy
            // one, on top of the song sliding out, looked like the notch
            // wobbling.
            .animation(.spring(response: 0.3, dampingFraction: 1), value: model.hovering)
            // Opening and closing are both handled in AppKit — see
            // `NotchPanel.onMouseDown` and the global monitor in the
            // controller. Nothing here reacts to clicks; the buttons and the
            // scrubber take their own.

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // Keyed on the artwork URL, so it runs once per track rather than on
        // every one-second poll.
        .task(id: model.track?.artworkURL) {
            let (image, colour) = await ArtworkAccent.load(model.track?.artworkURL)
            // Skipped on meanwhile: the next song's task has the picture.
            // Without this, a skip's cancelled load could finish last and
            // put back nothing over the new song's cover.
            guard !Task.isCancelled else { return }
            accent = colour
            model.artwork = image
        }
        .animation(.easeInOut(duration: 0.5), value: accent)
        .task(id: songIdentity) {
            liveSettled = false
            try? await Task.sleep(for: .milliseconds(1500))
            guard !Task.isCancelled else { return }
            liveSettled = true
        }
    }

    /// The song, whatever its length turns out to be.
    private var songIdentity: String? {
        model.track.map { "\($0.title)\u{1F}\($0.artist)\u{1F}\($0.source)" }
    }

    /// Whether the panel may carry colour at all. Nothing playing means no
    /// colour: a tinted pill sitting on the bezel with the music stopped reads
    /// as a smudge on the screen rather than as part of the hardware.
    private var colourable: Bool { model.isExpanded || model.showsCollapsedContent }

    /// The wave's colour, per the setting: the album's accent, white (nil),
    /// or the user's own.
    private var waveColour: Color? {
        switch WaveColour(rawValue: waveColourSetting) ?? .album {
        case .album: accent
        case .white: nil
        case .custom: Color(hex: customWaveHex)
        }
    }

    /// Something is playing: the bars and the wave move.
    private var isLive: Bool {
        model.track?.isPlaying == true || NotchModel.debugForceLive
    }

    /// Colour bleeding out of the top-left, fading to clear before the opposite
    /// corner. Stronger when expanded, where there's room for it to read as
    /// deliberate rather than as a smudge.
    private var accentWash: LinearGradient {
        let tint = colourable ? (accent ?? .clear) : .clear
        return LinearGradient(
            stops: [
                // The collapsed wash is deliberately faint. Any tint at all
                // lifts the pill off true black, and on the bezel that's the
                // difference between "part of the hardware" and "a dark shape
                // on the screen". The expanded panel can afford the colour.
                .init(color: tint.opacity(model.isExpanded ? 0.55 : 0.38), location: 0),
                .init(color: tint.opacity(model.isExpanded ? 0.16 : 0.18), location: 0.45),
                // The collapsed pill keeps a trace of colour into the far
                // corner; the expanded panel runs out to clear, as it did
                // before. Falling to nothing is what makes a wash read as a
                // smudge in one corner rather than as a coloured surface, which
                // matters more on something this small.
                .init(color: tint.opacity(model.isExpanded ? 0 : 0.06), location: 1)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    private var content: some View {
        ZStack {
            if model.isExpanded || lingering {
                // The panel's content is laid out once, at its final size,
                // and revealed by the growing box — and since the box grows
                // from the top centre, the first thing visible would be the
                // *middle* of the panel, the content popping out from there.
                // So it is scaled with the box, anchored at the top centre:
                // the whole panel zooms out of the notch and back into it.
                //
                // On the way out the scale is the transition's (`focusIn`),
                // on the way back `Recede`'s, both on the box's own spring:
                // the box's height and the scale are straight lines in the
                // spring's progress, so they stay each other's share on
                // every frame. The scale used to be read back from the box
                // with a `GeometryReader`, which rebuilt and re-laid-out the
                // whole panel on every frame of the animation — 6 to 12 ms
                // of each 16.7, and the frames that didn't make it were the
                // stutter in the open.
                Color.clear
                    .overlay(alignment: .top) {
                        expanded.frame(height: model.expandedHeight, alignment: .top)
                    }
                    .modifier(Recede(progress: model.isExpanded ? 0 : 1, smallest: closedScale))
                    // Nothing under this may change its layout on the frame
                    // `isExpanded` flips, or this spring takes that change
                    // too: the margin once did, 20 to 6, and the content
                    // jumped sideways at the start of every close. (The
                    // scoped form, `animation(_:body:)`, would rule that
                    // out, but photographed it drew `Recede` late and at
                    // full size, like a removal transition.)
                    .animation(model.isExpanded ? settleOpen : settleClosed, value: model.isExpanded)
                    // The panel's own margin, open or closing; the pill's
                    // is the closed row's.
                    .padding(.horizontal, 20)
                    // Still there while it shrinks away, but no longer the
                    // panel: nothing in it takes a click or is read out.
                    .allowsHitTesting(model.isExpanded)
                    .accessibilityHidden(!model.isExpanded)
                    .transition(focusIn)
            }
            if !model.isExpanded {
                closedRow
                    .padding(.horizontal, 6)
                    // A file hanging under the pill: the row keeps the
                    // pill's own height at the top of the taller shape, and
                    // the file goes under it. Any other time the row fills
                    // the pill, as it always did.
                    .frame(height: rowSide == .down ? closedRowHeight : nil)
                    .frame(maxHeight: .infinity, alignment: .top)
                    .overlay(alignment: .top) {
                        dropContent.padding(.top, closedRowHeight)
                    }
                    .transition(Self.closedSwap)
            }
        }
        // The open content outlives `isExpanded` by the length of the close,
        // so that it can be seen leaving. As a removal transition it
        // couldn't: photographed frame by frame, a view on its way out was
        // drawn at full size, and faded a tenth of a second late, whatever
        // the transition said — the panel's text cut off by the box closing
        // over it.
        .task(id: model.isExpanded) {
            let expanded = model.isExpanded
            if expanded { lingering = true }
            let wait = (AnimationSpeed(rawValue: speedSetting) ?? .normal).settleTime
            try? await Task.sleep(for: .seconds(wait))
            guard !Task.isCancelled else { return }
            if !expanded { lingering = false }
            landed = expanded
            inFlight = false
        }
        .onChange(of: model.isExpanded) { inFlight = true }
        .overlay(alignment: .top) { flyingCover }
    }

    // MARK: The cover's flight

    /// The cover is on its way between the pill and the panel.
    ///
    /// True from the render `isExpanded` flips in — `landed` still holds the
    /// old state then, before any task or `onChange` has run — until the
    /// spring has landed. Only when there is a cover at both ends: the pill
    /// showing one, and the panel open on the music page.
    var coverFlies: Bool {
        (inFlight || model.isExpanded != landed)
            && Self.pillShowsCover(onMusicPage: model.shownTab == .music, hasTrack: model.track != nil,
                                   collapsedContent: model.showsCollapsedContent,
                                   activity: model.activity != nil, ringInCoverSlot: model.pillRings.cover != nil)
    }

    /// The pill's cover slot holds the song's cover, and the panel will show
    /// it too. Not when a Claude Code or Vibe ring stands in the slot —
    /// nothing playing, the pill is theirs — or the song's cover flew out
    /// over the ring on every open and back over it on every close.
    nonisolated static func pillShowsCover(onMusicPage: Bool, hasTrack: Bool, collapsedContent: Bool,
                                           activity: Bool, ringInCoverSlot: Bool) -> Bool {
        onMusicPage && hasTrack && collapsedContent && !activity && !ringInCoverSlot
    }

    /// The cover growing out of the pill into the panel, and shrinking back.
    ///
    /// One picture travelling, rather than the small one vanishing with the
    /// pill while the big one zooms in with the rest of the panel: the cover
    /// is the one thing both states share, so it is the thing to follow.
    ///
    /// It is a third cover, laid over the other two, and only seen in
    /// flight: the pill's and the panel's are hidden for exactly as long
    /// (`coverFlies`) and it starts and lands on their frames, so the swaps
    /// at either end change nothing on screen. Always in the view, because a
    /// view inserted on the frame the state flips would start at its
    /// destination. Drawn at its real size on every frame — not a scaled
    /// picture — so its corners, hairline and shadow are the resting covers'
    /// at both ends.
    private var flyingCover: some View {
        FlyingCover(progress: model.isExpanded ? 1 : 0,
                    swell: model.hovering ? 1 : 0,
                    closed: Self.closedCoverFrame(notch: notchSize, scale: model.pillScale, swollen: false),
                    swollen: Self.closedCoverFrame(notch: notchSize, scale: model.pillScale, swollen: true),
                    open: Self.openCoverFrame(notch: notchSize, panelWidth: model.expandedWidth,
                                              inPage: coverInPage),
                    cover: { AnyView(artwork(size: $0)) },
                    badge: AnyView(sourceBadgePicture), badgeOverhang: Self.badgeOverhang)
            // The box's own springs, and the swell's — see `body`.
            .animation(model.isExpanded ? settleOpen : settleClosed, value: model.isExpanded)
            .animation(.spring(response: 0.3, dampingFraction: 1), value: model.hovering)
            .opacity(coverFlies ? 1 : 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The pill's cover: its left edge from the notch's centre line, its top
    /// from the screen's, and its side. The pill is `closedRow` in its
    /// margins (6, and the inset), the cover centred in its height; a peek
    /// leaves the left edge where it is, so it's the same peeking or not.
    static func closedCoverFrame(notch: CGSize, scale: CGFloat, swollen: Bool) -> CGRect {
        let grown = swollen ? NotchMetrics.hoverGrowth : .zero
        let width = notch.width + NotchMetrics.contentWidth(scale: scale) + grown.width
        let height = notch.height + NotchMetrics.collapsedExtraHeight + grown.height
        let side = notch.height - 8 * scale
        return CGRect(x: -width / 2 + 6 + NotchMetrics.collapsedInset * scale,
                      y: (height - side) / 2, width: side, height: side)
    }

    /// The panel's cover, in the same terms: the page starts 20 in from the
    /// panel's edge and 8 below the cutout, and the cover is where the page
    /// put it.
    static func openCoverFrame(notch: CGSize, panelWidth: CGFloat, inPage: CGRect) -> CGRect {
        CGRect(x: -panelWidth / 2 + 20 + inPage.minX, y: notch.height + 8 + inPage.minY,
               width: inPage.width, height: inPage.height)
    }

    /// The closed pill's content, peeking or not.
    ///
    /// One row for both, never a swap. Crossfading between a "closed" view
    /// and a "peek" view drew two sets of bars for a moment — the old one
    /// re-centred in the growing pill — a ghost mid-slide. Here the artwork
    /// and bars are the same views the whole time. The artwork is pinned to
    /// the left edge, which stays put; the bars ride the right edge, so they
    /// travel out with the slide and back in with it. The title and artist
    /// fade into the slot the bars leave behind, just past the cutout.
    private var closedRow: some View {
        // A message that slides left is the row mirrored: the cover's slot
        // and the cutout hold still against the *right* edge — closed, that
        // is exactly where they are anyway — the symbol goes in the bars'
        // place, and the text is uncovered leftwards by the edge moving out.
        let left = rowSide == .left
        let barsSlot = collapsedSlot + NotchMetrics.waveformNudge + 12 * (model.pillScale - 1)
        return HStack(spacing: 0) {
            coverSlot
                .opacity(emptySlots ? 0 : 1)
            middle
                .frame(width: collapsedMiddleWidth)
        }
        .padding(.trailing, left ? barsSlot : 0)
        .frame(maxWidth: .infinity, alignment: left ? .trailing : .leading)
        // The title and artist are an overlay, not part of the row, so they
        // never push on its layout. In the row, their fixed width overflowed
        // the pill mid-slide and the overflow got centred — measured: the
        // artwork and bars both stepping 3.6pt left and back.
        .overlay(alignment: .leading) {
            // A clear box exactly as wide as the room left of the bars — a
            // flexible frame would size itself to the text instead — with the
            // text laid on it at its full width and clipped. Sliding back,
            // the bars push the text out of sight instead of running over it.
            //
            // Always there, only its opacity changing. A view being removed
            // keeps its last frame for the length of its fade, so a text that
            // came and went with `peeking` was never clipped on the way out.
            Color.clear
                // Sliding left, the text is pinned to the box's right end —
                // the end by the cutout, which holds still — at its full
                // width, so it stands still too while the left edge moves.
                .overlay(alignment: left ? .trailing : .leading) {
                    // A fixed width, not "whatever is left": a flexible one
                    // re-truncated the title on every frame of the slide back.
                    peekText
                        .frame(width: left
                                   ? Self.peekExtraWidth + collapsedSlot - Self.peekTextEdge - Self.peekTextIndent
                                   : Self.peekExtraWidth - Self.peekTextGap - Self.peekTextIndent
                                      + peekTextSpare,
                               alignment: .leading)
                        // The fade is scoped to the opacity alone. An
                        // `.animation` keyed on `peeking` around the row also
                        // animated the row's *position* on the fade's curve,
                        // against the shape's spring — measured: artwork and
                        // bars drifting 8pt right mid-slide and creeping back.
                        .animation(fade) { $0.opacity(model.peeking && rowSide != .down ? 1 : 0) }
                }
                .mask {
                    HStack(spacing: 0) {
                        if left {
                            LinearGradient(colors: [.clear, .black],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: Self.peekTextEdge)
                        }
                        Color.black
                        if !left {
                            LinearGradient(colors: [.black, .clear],
                                           startPoint: .leading, endPoint: .trailing)
                                .frame(width: Self.peekTextGap)
                        }
                    }
                }
                .padding(.leading, left ? 0 : collapsedSlot + collapsedMiddleWidth + Self.peekTextIndent)
                .padding(.trailing, left
                    ? barsSlot + collapsedMiddleWidth + Self.peekTextIndent
                    : collapsedSlot - peekTextSpare + NotchMetrics.waveformNudge + Self.peekTextGap)
        }
        // The bars are laid over the row against its trailing edge, which is
        // the pill's own right edge less the inset — the same margin the
        // artwork keeps on the left, closed or peeking.
        .overlay(alignment: .trailing) { waveform.opacity(emptySlots ? 0 : 1) }
        .padding(.horizontal, NotchMetrics.collapsedInset * model.pillScale)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .opacity(model.showsCollapsedContent ? 1 : 0)
        .animation(fade, value: model.showsCollapsedContent)
    }

    // MARK: Collapsed — artwork on the left of the notch, waveform on the right

    /// What sits between the artwork and the bars when closed.
    @ViewBuilder
    private var middle: some View {
        if !hasRealNotch, let look = rowActivity?.look {
            Text(look.title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .padding(.horizontal, 8)
        } else if hasRealNotch {
            // The hardware cutout. Nothing can go in it — there are no pixels
            // there — so the title has nowhere to live on the laptop screen.
            Color.clear
        } else {
            // On an external display that same gap is ordinary black, so the
            // title goes where the cutout would have been. Same shape, same
            // positions either side — just with the middle used.
            Text(model.track?.title ?? "")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.white.opacity(0.9))
                .lineLimit(1)
                .truncationMode(.tail)
                .contentTransition(.opacity)
                .animation(fade, value: model.track?.title)
                .padding(.horizontal, 8)
        }
    }

    /// The cover, or an activity's picture in its place.
    private var coverSlot: some View {
        // A message that slides left has its symbol across the cutout, in
        // the bars' place, and its text runs through here. The slot keeps
        // whatever it held and only fades: this slot stands still on the
        // screen while the row's left end moves out, and a view *removed*
        // keeps its place in the row for the length of its fade —
        // photographed, the cover rode out to the far left with the edge.
        let left = rowSide == .left
        let shown = left ? nil : rowActivity
        return ZStack {
            if let start = model.holdHint {
                // A finger held on the notch: how long until Claude Code opens.
                HoldRing(start: start, duration: NotchTap.shared.holdTime, lineWidth: 2.2)
                    .frame(width: collapsedSlot - 6, height: collapsedSlot - 6)
                    .transition(.opacity)
            } else if let vibe = shown?.waitingRing {
                // Its ring, amber and pulsing, with the limit in it.
                pillRing(fraction: vibe ? model.vibe?.fraction : model.claude?.fraction, state: .waiting,
                         tint: vibe ? ClaudeRingView.vibe : ClaudeRingView.tint)
                    .overlay(alignment: .topTrailing) { waitingBadge }
                    .transition(.opacity)
            } else if let look = shown?.look {
                activitySymbol(look)
                    .frame(width: collapsedSlot, height: collapsedSlot)
                    .transition(.opacity)
            } else if model.track == nil, model.timerRunning {
                // Nothing playing, just the timer: its symbol, not an empty cover.
                Image(systemName: "timer")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ActivityLook.orange)
                    .transition(.opacity)
            } else if let ring = model.pillRings.cover {
                // Nothing playing: a ring where the cover goes, and another
                // opposite it — see `PillRing.placed`.
                pillRing(ring)
                    .transition(.opacity)
            } else {
                artwork(size: collapsedSlot)
                    // The flying cover is standing in — see `flyingCover`.
                    .opacity(coverFlies ? 0 : 1)
                    .animation(nil, value: coverFlies)
                    .transition(.opacity)
            }
        }
        .frame(width: collapsedSlot, height: collapsedSlot)
        .animation(fade) { $0.opacity(left ? 0 : 1) }
        // A crossfade between cover and symbol. Scoped here, on a fixed-size
        // slot, so it can't animate anything's position — see the note on
        // the peek text below. Not for a message sliding left: nothing in
        // the slot changes for one, and the slot's place in the row does.
        .animation(left ? nil : fade, value: model.activity)
        .animation(fade, value: model.musicLive)
        .animation(fade, value: model.holdHint)
    }

    /// A ring is what stands in the bars' place right now — the same
    /// conditions, in the same order, as `waveform` chooses by.
    private var ringInBarsPlace: Bool {
        rowActivity == nil && !model.timerRunning && model.pillRings.bars != nil
    }

    // MARK: Messages that slide left, or drop down

    /// How the row is laid out for the message in it — its own side, kept
    /// until the message has slid all the way back in.
    private var rowSide: PeekSide { model.activity?.side ?? .right }

    /// The message the row itself shows. One that drops down has its own
    /// place under the row, and leaves the cover and the bars as they are.
    private var rowActivity: NotchActivity? {
        model.activity?.side == .down ? nil : model.activity
    }

    /// A file is dropping from a notch that had nothing in it: no cover and
    /// no bars to show beside the cutout, so nothing is.
    private var emptySlots: Bool { rowSide == .down && !model.showsOwnContent }

    /// The pill is out downwards.
    private var dropped: Bool { model.peeking && model.peekSide == .down }

    /// The row's height while a file hangs under it: the pill's own.
    private var closedRowHeight: CGFloat { notchSize.height + NotchMetrics.collapsedExtraHeight }

    /// A message's symbol, on its plate when it has one — see `ActivityLook.Plate`.
    @ViewBuilder
    private func activitySymbol(_ look: ActivityLook) -> some View {
        switch look.plate {
        case .none:
            Image(systemName: look.symbol)
                .font(.system(size: look.symbol == "xmark.circle" ? 19 : 15, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(look.tint)
        case .solid:
            Image(systemName: look.symbol)
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.black.opacity(0.82))
                .frame(width: collapsedSlot - 8, height: collapsedSlot - 8)
                .background(Circle().fill(look.tint))
        case .soft:
            Image(systemName: look.symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(look.tint)
                .frame(width: collapsedSlot - 8, height: collapsedSlot - 8)
                .background(Circle().fill(look.tint.opacity(0.24)))
        }
    }

    /// How many sessions are waiting, on the corner of an amber ring — only
    /// from two up: one is what the ring already says.
    @ViewBuilder
    private var waitingBadge: some View {
        let count = model.waitingSessions
        if count >= 2 {
            Text("\(min(count, 9))")
                .font(.system(size: 8, weight: .heavy).monospacedDigit())
                .foregroundStyle(.black.opacity(0.85))
                .frame(width: 12, height: 12)
                .background(Circle().fill(ActivityLook.amber))
                .overlay(Circle().strokeBorder(Self.panelBlack, lineWidth: 1.25).padding(-1.25))
                .offset(x: 4, y: -3)
                .accessibilityLabel(NotchActivity.waitingTitle(count))
        }
    }

    /// The file under the pill: its picture, and what it is.
    @ViewBuilder
    private var dropContent: some View {
        if let file = model.activity?.file {
            HStack(spacing: 10) {
                FilePicture(file: file)
                VStack(alignment: .leading, spacing: 2) {
                    Text(file.title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                    Text(file.detail)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.78))
                        .truncationMode(.middle)
                }
                .lineLimit(1)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 13)
            // A little above the middle of the drop: the rounded bottom
            // takes the last few points of it.
            .frame(height: Self.dropHeight - 6)
            .frame(width: closedWidth)
            .animation(fade) { $0.opacity(dropped ? 1 : 0) }
            .accessibilityElement(children: .combine)
            .accessibilityHint(L.t("Click to show in Finder, or drag it out",
                                   "Klik ho ukáže ve Finderu, nebo ho odtáhni"))
        }
    }

    /// The closed pill's width with something in it.
    private var closedWidth: CGFloat {
        notchSize.width + NotchMetrics.contentWidth(scale: model.pillScale)
    }

    /// A ring as `PillRing.placed` hands it out, in its tool's colour and
    /// with what it stands for said to VoiceOver.
    private func pillRing(_ ring: PillRing) -> some View {
        let label = switch ring.tool {
        case .claude: model.claude?.summary(now: Date()) ?? "Claude"
        case .claudeWeek: L.t("Week: \(model.claude?.usage?.weekPercent ?? 0) %",
                              "Týden: \(model.claude?.usage?.weekPercent ?? 0) %")
        case .vibe: model.vibe?.summary(now: Date()) ?? "Vibe"
        }
        return pillRing(fraction: ring.fraction, state: ring.state, tint: ring.tint)
            .overlay(alignment: .topTrailing) { if ring.state == .waiting { waitingBadge } }
            .accessibilityLabel(label)
    }

    /// One of Claude Code's or Vibe's rings in the closed pill, with its
    /// number in it.
    private func pillRing(fraction: Double?, state: ClaudeStatus.State = .idle,
                          tint: NSColor = ClaudeRingView.tint) -> some View {
        ClaudeRing(fraction: fraction, state: state, lineWidth: 2.5, showsNumber: true, tint: tint)
            .frame(width: collapsedSlot - 8, height: collapsedSlot - 8)
    }

    /// The time left, in the bars' place while the timer runs.
    private var timerBadge: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let timer = CountdownTimer.shared
            Text(CountdownTimer.format(timer.remaining(at: context.date)))
                .font(.system(size: 10, weight: .semibold).monospacedDigit())
                .foregroundStyle((timer.phase == .rest ? ActivityLook.green : ActivityLook.orange)
                    .opacity(timer.isPaused ? 0.5 : 1))
                .lineLimit(1)
                .fixedSize()
        }
    }

    /// Title over artist, left-aligned, while peeking — or the activity's.
    private var peekText: some View {
        let look = rowActivity?.look
        return VStack(alignment: .leading, spacing: 1) {
            // Without a cutout the title is already in the pill's middle.
            if hasRealNotch {
                Text(look?.title ?? model.track?.title ?? "")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.white)
            }
            Text(look?.detail ?? model.track?.artist ?? "")
                .font(.system(size: 10, weight: look != nil ? .semibold : .regular))
                .foregroundStyle(look?.tint ?? .white.opacity(0.55))
        }
        .lineLimit(1)
        .truncationMode(.tail)
    }

    /// The bars' slot, when the message out has nothing to put in it —
    /// Claude Code's, which say which session and what it wants and need
    /// the width: without it "Claude Code čeká" ran into the fade.
    private var peekTextSpare: CGFloat {
        rowActivity?.look.trailing.isEmpty == true ? collapsedSlot : 0
    }

    /// Sliding left: the margin the text keeps from the pill's left end,
    /// and the length of the fade it comes out from under that edge through.
    private static let peekTextEdge: CGFloat = 6

    /// How far past the cutout's gap the peek text starts. Flush with the
    /// slot the bars left, it sat tight against the notch.
    private static let peekTextIndent: CGFloat = 8

    /// Room kept between the peek text and the bars to its right, and the
    /// length of the fade the text runs out through when it doesn't fit.
    private static let peekTextGap: CGFloat = 10

    /// The artwork's square and the bars' slot opposite it — the same width,
    /// so the outer margins and the gaps to the cutout both match.
    private var collapsedSlot: CGFloat { notchSize.height - 8 * model.pillScale }

    /// The closed row between the artwork and the bars: the cutout plus a
    /// small gap either side of it.
    private var collapsedMiddleWidth: CGFloat {
        collapsedContentWidth - 2 * collapsedSlot - NotchMetrics.waveformNudge
    }

    /// Usable width inside the collapsed pill, once the padding and the inset
    /// are taken out.
    private var collapsedContentWidth: CGFloat {
        let scale = model.pillScale
        return notchSize.width + NotchMetrics.contentWidth(scale: scale) - 12 * scale
            - (2 * NotchMetrics.collapsedInset * scale)
    }

    /// Always rendered, so the right-hand side never collapses to nothing when
    /// playback is paused — that asymmetry is most of what reads as "off".
    private var waveform: some View {
        let live = isLive
        return Group {
            if let look = rowActivity?.look {
                if rowSide == .left {
                    // Sliding left, this is the side that holds still: the
                    // message's own symbol stands here.
                    activitySymbol(look)
                } else if !look.trailing.isEmpty {
                    // Claude Code's messages leave this side to their text.
                    Image(systemName: look.trailing)
                        .font(.system(size: 13))
                        // One colour for outline and fill alike. (The debug
                        // snapshots draw battery symbols white; the screen doesn't.)
                        .symbolRenderingMode(.monochrome)
                        .foregroundStyle(look.tint)
                }
            } else if model.timerRunning {
                timerBadge
            } else if let ring = model.pillRings.bars {
                // Music, and a session working or waiting: its ring takes
                // the bars' place until it is done. Nothing playing: the
                // ring opposite the one in the cover's place.
                pillRing(ring)
            } else if model.pillRings.cover != nil {
                // A ring on its own, with nothing to put opposite it.
                EmptyView()
            } else {
                MusicBars(barCount: 3,
                          isAnimating: live,
                          tint: .white.opacity(live ? 0.85 : 0.35))
            }
        }
            // Same width as the artwork opposite it, not the width the bars
            // happen to need. Both sit against their own edge of the pill, so
            // unequal widths put them at unequal distances from the cutout —
            // 7pt one side, 13pt the other. Matching widths is the only way to
            // have the outer margins *and* the gaps to the notch both line up.
            // The bars are 16 high, and fill whatever height they are given;
            // only a ring gets the cover's height. Keyed on Claude Code
            // being switched on, the bars stood the full height of the pill.
            .frame(width: collapsedSlot,
                   height: ringInBarsPlace || (rowSide == .left && rowActivity != nil) ? collapsedSlot : 16)
            // Trailing padding shifts only the wave inward — the artwork sits
            // on the far side of the cutout and stays put.
            .padding(.trailing, NotchMetrics.waveformNudge)
    }
}

/// The open panel's content on its way back into the notch, for
/// `NotchView.content`: one number, 0 open to 1 closed, on the box's spring.
///
/// The size follows the box all the way, so the content stays the box's
/// share of itself — the opening, backwards. The blur and the fade are done
/// by 0.65: the last third of the way the box is nearly a pill and the
/// artwork and bars are fading in, and a smudge of the old panel under them
/// was two things at once.
private struct Recede: ViewModifier, Animatable {
    var progress: CGFloat
    /// The scale at `progress` 1.
    var smallest: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let fade = min(1, max(0, progress / 0.65))
        content
            .scaleEffect(max(0.05, 1 + (smallest - 1) * progress), anchor: .top)
            .blur(radius: 8 * fade)
            .opacity(1 - fade)
    }
}

/// A scale from the top centre, for `NotchView.focusIn`.
private struct Zoom: ViewModifier {
    var scale: CGFloat

    func body(content: Content) -> some View {
        content.scaleEffect(max(0.05, scale), anchor: .top)
    }
}

/// Blur plus opacity, for `NotchView.focusIn`.
private struct Defocus: ViewModifier {
    var radius: CGFloat
    var opacity: Double

    func body(content: Content) -> some View {
        content.blur(radius: radius).opacity(opacity)
    }
}

/// The cover between the pill and the panel, for `NotchView.flyingCover`.
///
/// Frames are measured from the top of the notch's centre line, which is
/// where the overlay it lives in is anchored and the one point that stays
/// put while the box around it grows. `progress` runs on the box's spring,
/// 0 in the pill to 1 in the panel, and the frame is a straight line in it,
/// like the box's own size — so the cover keeps its place in the box all
/// the way, overshoot included. `swell` is the pill grown under the
/// pointer, on the swell's spring, so a cover landing on a swollen pill
/// lands where that pill's cover is.
struct FlyingCover: View, Animatable {
    var progress: CGFloat
    var swell: CGFloat
    var closed: CGRect
    var swollen: CGRect
    var open: CGRect
    var cover: (CGFloat) -> AnyView
    /// The player's badge on the panel's cover, hanging off its corner.
    var badge: AnyView
    var badgeOverhang: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(progress, swell) }
        set { progress = newValue.first; swell = newValue.second }
    }

    /// The frame `progress` of the way from `closed` (or `swollen`) to `open`.
    static func frame(progress: CGFloat, swell: CGFloat,
                      closed: CGRect, swollen: CGRect, open: CGRect) -> CGRect {
        func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
        func mix(_ a: CGRect, _ b: CGRect, _ t: CGFloat) -> CGRect {
            CGRect(x: mix(a.minX, b.minX, t), y: mix(a.minY, b.minY, t),
                   width: mix(a.width, b.width, t), height: mix(a.height, b.height, t))
        }
        return mix(mix(closed, swollen, swell), open, progress)
    }

    /// Nothing until halfway out, all there by the time the cover lands.
    static func badgeOpacity(progress: CGFloat) -> Double {
        Double(min(1, max(0, (progress - 0.5) / 0.4)))
    }

    var body: some View {
        let frame = Self.frame(progress: progress, swell: swell,
                               closed: closed, swollen: swollen, open: open)
        let side = max(1, frame.width)
        // The badge is the panel's, not the pill's: it keeps its share of
        // the cover as that shrinks, and is there only for the half of the
        // flight nearer the panel — gone before the cover is small enough
        // for it to be a smudge on the corner.
        let share = side / max(1, open.width)
        cover(side)
            .overlay(alignment: .bottomTrailing) {
                badge
                    .scaleEffect(share, anchor: .bottomTrailing)
                    .offset(x: badgeOverhang * share, y: badgeOverhang * share)
                    .opacity(Self.badgeOpacity(progress: progress))
            }
            .offset(x: frame.minX + side / 2, y: frame.minY)
    }
}
