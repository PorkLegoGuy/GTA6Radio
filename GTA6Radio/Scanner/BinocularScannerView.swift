import LinkPresentation
import PhotosUI
import SwiftUI
import UIKit

struct BinocularScannerView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var settings = ScannerSettingsStore.shared
    @ObservedObject private var coreMLManager = CoreMLVehicleModelManager.shared
    @ObservedObject private var history = VehicleScanHistoryStore.shared
    @ObservedObject private var l10n = LocalizationManager.shared
    @StateObject private var camera = BinocularCameraSession()

    enum InitialLaunchMode {
        case live
        case demoLoading
        case demoCompleted
    }

    let initialMode: InitialLaunchMode

    @State private var phase: ScanPhase = .aiming
    @State private var capturedImage: UIImage?
    @State private var livePolygons: [[CGPoint]] = []
    @State private var liveMaskImage: UIImage?
    @State private var liveBoundingBox = CGRect(x: 0.25, y: 0.35, width: 0.50, height: 0.30)
    @State private var liveImageSize = CGSize(width: 720, height: 1280)
    @State private var extractedContour: ExtractedVehicleContour?
    @State private var scanResult: VehicleScanResult?

    @State private var aimBreath = false
    @State private var fillProgress: CGFloat = 0
    @State private var lockFlash: CGFloat = 0
    @State private var isLegacyCroppedHistoryView = false
    @State private var isPressingScanButton = false
    @State private var acquireTimerTask: Task<Void, Never>?
    @State private var identifyTask: Task<Void, Never>?
    @State private var preflightShot: UIImage?
    @State private var preflightJPEG: Data?
    @State private var preflightContourTask: Task<ExtractedVehicleContour, Never>?
    @State private var isLiveContourBusy = false
    @State private var baseZoom: CGFloat = 1.0

    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var showHistorySheet = false
    @State private var showSettingsSheet = false
    @State private var statusBannerMessage: String?
    @State private var bannerDismissTask: Task<Void, Never>?
    @State private var missedLiveFrames = 0

    private enum ScanPhase {
        case aiming
        case acquired
        case identifying
        case completed
    }

    init(initialMode: InitialLaunchMode = .live) {
        self.initialMode = initialMode
    }

    var body: some View {
        GeometryReader { rootGeo in
            let isLandscape = rootGeo.size.width > rootGeo.size.height

            ZStack {
                // Full-screen bleed layer: Camera / Frozen Image + Vehicle Silhouette Mask
                // share the exact same `fullSize` coordinate space so overlays align 1:1.
                GeometryReader { fullGeo in
                    let fullSize = fullGeo.size
                    ZStack {
                        Color.black

                        if let capturedImage {
                            if isLegacyCroppedHistoryView {
                                let scale = min(
                                    fullSize.width / max(1, capturedImage.size.width),
                                    fullSize.height / max(1, capturedImage.size.height)
                                )
                                let fittedSize = CGSize(
                                    width: max(1, capturedImage.size.width * scale),
                                    height: max(1, capturedImage.size.height * scale)
                                )
                                Image(uiImage: capturedImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: fullSize.width, height: fullSize.height)
                                    .blur(radius: 26)
                                    .opacity(0.45)
                                    .clipped()

                                ZStack {
                                    Image(uiImage: capturedImage)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: fittedSize.width, height: fittedSize.height)
                                        .clipped()

                                    if (phase == .identifying || phase == .completed), let contour = extractedContour {
                                        vehicleSilhouetteFillOverlay(
                                            maskImage: contour.maskImage,
                                            polygons: contour.polygons,
                                            boundingBox: contour.normalizedBoundingBox,
                                            imageSize: contour.imageSize,
                                            viewportSize: fittedSize,
                                            fillFraction: 1.0,
                                            isScanning: false
                                        )
                                    }
                                }
                                .frame(width: fittedSize.width, height: fittedSize.height)
                                .clipped()
                            } else {
                                Image(uiImage: capturedImage)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: fullSize.width, height: fullSize.height)
                                    .clipped()
                            }
                        } else if !camera.isCameraUnavailable && camera.isAuthorized {
                            CameraPreviewRepresentable(session: camera.captureSession) { newOrient in
                                camera.updateInterfaceOrientation(newOrient)
                            }
                            .gesture(
                                MagnificationGesture()
                                    .onChanged { value in
                                        camera.setZoom(baseZoom * value)
                                    }
                                    .onEnded { _ in
                                        baseZoom = camera.zoomFactor
                                    }
                            )
                        } else {
                            simulatorStandbyView(viewportSize: fullSize)
                        }

                        if !isLegacyCroppedHistoryView {
                            if (phase == .acquired || (phase == .identifying && extractedContour == nil))
                                && (liveMaskImage != nil || !livePolygons.isEmpty) {
                                vehicleSilhouetteFillOverlay(
                                    maskImage: liveMaskImage,
                                    polygons: livePolygons,
                                    boundingBox: liveBoundingBox,
                                    imageSize: liveImageSize,
                                    viewportSize: fullSize,
                                    fillFraction: fillProgress,
                                    isScanning: true
                                )
                            } else if (phase == .identifying || phase == .completed), let contour = extractedContour {
                                vehicleSilhouetteFillOverlay(
                                    maskImage: contour.maskImage,
                                    polygons: contour.polygons,
                                    boundingBox: contour.normalizedBoundingBox,
                                    imageSize: contour.imageSize,
                                    viewportSize: fullSize,
                                    fillFraction: phase == .completed ? 1.0 : max(0.38, fillProgress),
                                    isScanning: phase == .identifying
                                )
                            }
                        }
                    }
                    .frame(width: fullSize.width, height: fullSize.height)
                }
                .ignoresSafeArea()

                // Completed Stage: Tap blank area to continue + Dossier Card + Share
                if phase == .completed, let result = scanResult {
                    Color.black.opacity(0.01)
                        .ignoresSafeArea()
                        .onTapGesture {
                            ScannerSoundEngine.shared.playDismiss()
                            resetToAiming()
                        }

                    completedDossierContent(result: result, isLandscape: isLandscape)
                }

                // 1:1 3-Stage Compact Focus Bracket + Inner 菊花 (Images 1, 2, 3)
                focusBracketOverlay

                if let statusBannerMessage {
                    VStack {
                        Spacer()
                        Text(statusBannerMessage)
                            .font(.system(size: 12.5, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .liquidGlassCapsule(tint: Color(hex: "#F25C78"))
                            .shadow(color: .black.opacity(0.5), radius: 6)
                            .padding(.horizontal, 24)
                            .padding(.bottom, isLandscape ? 24 : 146)
                    }
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .allowsHitTesting(false)
                }

                // Adaptive Portrait & Landscape HUD Toolbar + Scan Button
                if isLandscape {
                    VStack {
                        topToolbar(isLandscape: true)
                        Spacer()
                    }
                    .padding(.top, 8)

                    if phase == .aiming || phase == .acquired {
                        HStack {
                            Spacer()
                            bottomAimingControls(isLandscape: true)
                        }
                        .padding(.trailing, 20)
                    }
                } else {
                    VStack(spacing: 8) {
                        topToolbar(isLandscape: false)
                        Spacer()
                        if phase == .aiming || phase == .acquired {
                            bottomAimingControls(isLandscape: false)
                        }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 16)
                }
            }
            .frame(width: rootGeo.size.width, height: rootGeo.size.height)
        }
        .statusBarHidden(false)
        .onAppear {
            ScannerSoundEngine.shared.preload()
            VehicleIdentifierService.prewarmConnection()
            withAnimation(.easeInOut(duration: 1.55).repeatForever(autoreverses: true)) {
                aimBreath = true
            }
            camera.onLivePixelBuffer = { buffer, orient in
                handleLiveCameraFrame(buffer, orientation: orient)
            }
            switch initialMode {
            case .live:
                camera.isLiveDetectionEnabled = true
                camera.startIfAuthorized()
                coreMLManager.applyDerivedRadioSourceURLIfNeeded()
            case .demoLoading:
                triggerDemoLoadingPreview()
            case .demoCompleted:
                triggerDemoSampleScan()
            }
        }
        .onDisappear {
            ScannerSoundEngine.shared.stopScanningLoop()
            acquireTimerTask?.cancel()
            acquireTimerTask = nil
            identifyTask?.cancel()
            identifyTask = nil
            preflightContourTask?.cancel()
            preflightContourTask = nil
            preflightShot = nil
            preflightJPEG = nil
            camera.isLiveDetectionEnabled = false
            camera.stop()
        }
        .onChange(of: selectedPhotoItem) { _, item in
            guard let item else { return }
            Task { @MainActor in
                if let data = try? await item.loadTransferable(type: Data.self),
                   let img = UIImage(data: data) {
                    launchIdentification(with: img, fromHold: false)
                }
            }
        }
        .sheet(isPresented: $showHistorySheet) {
            ScannerHistorySheet(history: history) { item in
                openHistoryItem(item)
            }
            .liquidGlassSheetBackground()
        }
        .sheet(isPresented: $showSettingsSheet) {
            ScannerSettingsSheet(settings: settings, coreMLManager: coreMLManager)
                .liquidGlassSheetBackground()
        }
        .preferredColorScheme(.dark)
    }

    // MARK: - Top Minimal HUD Toolbar

    private func topToolbar(isLandscape: Bool) -> some View {
        LiquidGlassContainer(spacing: 8) {
            HStack(spacing: 10) {
                if !camera.isCameraUnavailable && camera.isAuthorized && (phase == .aiming || phase == .acquired) {
                    Button {
                        camera.toggleTorch()
                    } label: {
                        Image(systemName: camera.isTorchOn ? "bolt.fill" : "bolt.slash")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(camera.isTorchOn ? Color(hex: "#FFE592") : Color.white)
                            .frame(width: 34, height: 34)
                            .liquidGlassCircle(tint: camera.isTorchOn ? Color(hex: "#FFE592") : nil)
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    HapticManager.shared.softTap()
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 34, height: 34)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)

                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    Image(systemName: "photo.on.rectangle")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 34, height: 34)
                        .liquidGlassCircle()
                }

                Spacer()

                Button {
                    showHistorySheet = true
                } label: {
                    Image(systemName: "clock.arrow.circlepath")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 34, height: 34)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)

                Button {
                    showSettingsSheet = true
                } label: {
                    Image(systemName: "slider.horizontal.3")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle((settings.isBackendReady || coreMLManager.isModelInstalled) ? LeonidaTheme.cyanGlow : Color.white)
                        .frame(width: 34, height: 34)
                        .liquidGlassCircle(tint: (settings.isBackendReady || coreMLManager.isModelInstalled) ? LeonidaTheme.cyanGlow : nil)
                }
                .buttonStyle(.plain)

                Button {
                    settings.soundEffectsEnabled.toggle()
                } label: {
                    Image(systemName: settings.soundEffectsEnabled ? "speaker.wave.2.fill" : "speaker.slash.fill")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color.white)
                        .frame(width: 34, height: 34)
                        .liquidGlassCircle()
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, isLandscape ? 24 : 14)
            .shadow(color: .black.opacity(0.75), radius: 3)
        }
    }

    // MARK: - 1:1 3-Stage Compact Focus Bracket & Inner 菊花 (Matches Images 1, 2, 3)

    private var focusBracketOverlay: some View {
        let isScanning = (phase == .acquired || phase == .identifying)
        let isCompleted = (phase == .completed)
        let hasTarget = !livePolygons.isEmpty

        let bracketColor: Color = {
            if isScanning {
                return Color.white.opacity(0.96)
            } else if isCompleted {
                return Color.white.opacity(0.45)
            } else if hasTarget {
                return Color.white.opacity(0.86)
            } else {
                return Color.white.opacity(aimBreath ? 0.44 : 0.68)
            }
        }()
        let strokeWidth: CGFloat = isScanning ? 2.5 : (isCompleted ? 1.8 : 2.1)

        return ZStack {
            CornerBracketsShape(armLength: 16, cornerRadius: 3)
                .stroke(bracketColor, style: StrokeStyle(lineWidth: strokeWidth, lineCap: .round, lineJoin: .round))
                .frame(width: 76, height: 64)
                .shadow(color: Color.black.opacity(isScanning ? 0.55 : 0.45), radius: 3)

            if isScanning {
                SpinningReticlePetal()
            }
        }
        .animation(.easeOut(duration: 0.18), value: phase)
        .animation(.easeOut(duration: 0.18), value: hasTarget)
        .allowsHitTesting(false)
    }

    // MARK: - 1:1 Translucent Chromatic Glass Silhouette Fill (Zero Outer Halo)

    @ViewBuilder
    private func vehicleSilhouetteFillOverlay(
        maskImage: UIImage?,
        polygons: [[CGPoint]],
        boundingBox: CGRect,
        imageSize: CGSize,
        viewportSize: CGSize,
        fillFraction: CGFloat,
        isScanning: Bool
    ) -> some View {
        let clamped = max(0, min(1, fillFraction))
        let colors: [Color] = isScanning
            ? [
                Color(hex: "#00DCFF"),
                Color(hex: "#1CC8FF"),
                Color(hex: "#5882FF"),
                Color(hex: "#9560F8")
            ]
            : [
                Color(hex: "#00C8F0"),
                Color(hex: "#18B4EA"),
                Color(hex: "#4C6EF5"),
                Color(hex: "#8A50EB")
            ]

        let pMin = VisionContourExtractor.projectNormalizedPoint(
            CGPoint(x: boundingBox.minX, y: boundingBox.minY),
            imageSize: imageSize,
            viewportSize: viewportSize
        )
        let pMax = VisionContourExtractor.projectNormalizedPoint(
            CGPoint(x: boundingBox.maxX, y: boundingBox.maxY),
            imageSize: imageSize,
            viewportSize: viewportSize
        )
        let boxMinX = min(pMin.x, pMax.x)
        let boxMaxX = max(pMin.x, pMax.x)
        let boxMinY = min(pMin.y, pMax.y)
        let boxMaxY = max(pMin.y, pMax.y)

        // Start radial bloom directly from the center reticle clamped inside the vehicle bounds
        let originX = min(max(viewportSize.width * 0.5, boxMinX), boxMaxX)
        let originY = min(max(viewportSize.height * 0.5, boxMinY), boxMaxY)
        let maxDx = max(abs(originX - boxMinX), abs(boxMaxX - originX))
        let maxDy = max(abs(originY - boxMinY), abs(boxMaxY - originY))
        let maxRadius = max(80, hypot(maxDx, maxDy) + 36)

        let projectedPolys = polygons.filter { $0.count >= 3 }.map { poly in
            poly.map { VisionContourExtractor.projectNormalizedPoint($0, imageSize: imageSize, viewportSize: viewportSize) }
        }

        let gradient = LinearGradient(
            colors: colors,
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )

        if maskImage != nil || !projectedPolys.isEmpty {
            let revealMask = silhouetteRevealMask(
                maskImage: maskImage,
                projectedPolys: projectedPolys,
                viewportSize: viewportSize,
                origin: CGPoint(x: originX, y: originY),
                maxRadius: maxRadius,
                clampedProgress: clamped,
                isScanning: isScanning
            )

            ZStack {
                // Layer 1: High-chroma hue shift keeps dark windshields, tires, and reflections readable
                gradient
                    .frame(width: viewportSize.width, height: viewportSize.height)
                    .mask(revealMask)
                    .opacity(isScanning ? 0.78 : 0.72)
                    .blendMode(.color)

                // Layer 2: Translucent glass body wash visible over dark vehicles
                gradient
                    .frame(width: viewportSize.width, height: viewportSize.height)
                    .mask(revealMask)
                    .opacity(isScanning ? 0.34 : 0.30)

                // Layer 3: Subtle holographic scan & lock-in sheen
                gradient
                    .frame(width: viewportSize.width, height: viewportSize.height)
                    .mask(revealMask)
                    .opacity((isScanning ? 0.14 : 0.06) + Double(lockFlash) * 0.16)
                    .blendMode(.screen)
            }
            .frame(width: viewportSize.width, height: viewportSize.height)
            .allowsHitTesting(false)
        }
    }

    @ViewBuilder
    private func silhouetteRevealMask(
        maskImage: UIImage?,
        projectedPolys: [[CGPoint]],
        viewportSize: CGSize,
        origin: CGPoint,
        maxRadius: CGFloat,
        clampedProgress: CGFloat,
        isScanning: Bool
    ) -> some View {
        Group {
            if let maskImage {
                Image(uiImage: maskImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFill()
                    .frame(width: viewportSize.width, height: viewportSize.height)
                    .clipped()
            } else {
                Path { path in
                    for poly in projectedPolys {
                        path.move(to: poly[0])
                        for pt in poly.dropFirst() {
                            path.addLine(to: pt)
                        }
                        path.closeSubpath()
                    }
                }
                .fill(Color.white)
            }
        }
        .mask(
            Group {
                if clampedProgress >= 0.99 || !isScanning {
                    Color.white
                } else if clampedProgress <= 0.001 {
                    Color.clear
                } else {
                    let r = clampedProgress * maxRadius
                    let feather = max(36, maxRadius * 0.32)
                    RadialGradient(
                        colors: [.white, .white, .clear],
                        center: UnitPoint(
                            x: max(0, min(1, origin.x / max(1, viewportSize.width))),
                            y: max(0, min(1, origin.y / max(1, viewportSize.height)))
                        ),
                        startRadius: max(0, r - feather),
                        endRadius: max(1, r + feather * 0.45)
                    )
                }
            }
            .frame(width: viewportSize.width, height: viewportSize.height)
        )
    }

    // MARK: - Completed 1:1 Adaptive Portrait/Landscape Dossier Card & Footer

    private func completedDossierContent(result: VehicleScanResult, isLandscape: Bool) -> some View {
        Group {
            if isLandscape {
                VStack {
                    Spacer()
                    HStack(alignment: .bottom, spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            Button {
                                renderAndShareComposite(result: result)
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(Color.white)
                                    .frame(width: 44, height: 44)
                                    .liquidGlassCircle()
                            }
                            .buttonStyle(.plain)

                            Text(l10n.isChinese ? "点击空白位置继续" : "Tap blank area to continue")
                                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                                .foregroundStyle(Color.white.opacity(0.94))
                                .shadow(color: .black, radius: 4)

                            Text("FANMADE PARODY • VICE RADIO SCANNER")
                                .font(.system(size: 9, weight: .semibold, design: .monospaced))
                                .foregroundStyle(Color.white.opacity(0.68))
                        }
                        Spacer()
                        scannerDossierCard(result: result, compact: true)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)
                }
            } else {
                VStack {
                    Spacer().frame(height: 46)

                    HStack {
                        scannerDossierCard(result: result, compact: false)
                        Spacer()
                    }
                    .padding(.horizontal, 12)

                    Spacer()

                    VStack(spacing: 10) {
                        Button {
                            renderAndShareComposite(result: result)
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                                .font(.system(size: 18, weight: .semibold))
                                .foregroundStyle(Color.white)
                                .frame(width: 48, height: 48)
                                .liquidGlassCircle()
                        }
                        .buttonStyle(.plain)

                        Text(l10n.isChinese ? "点击空白位置继续" : "Tap an empty area to continue")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.white.opacity(0.94))
                            .shadow(color: .black, radius: 4)

                        Text("FANMADE PARODY • VICE RADIO SCANNER")
                            .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.70))
                    }
                    .padding(.bottom, 14)
                }
            }
        }
    }

    private func scannerDossierCard(result: VehicleScanResult, compact: Bool = false) -> some View {
        let brand = VehicleBrandCatalog.resolve(make: result.make)
        let displayedMake = brand.displayMake(style: settings.logoStyle)

        return VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(displayedMake)
                        .font(.system(size: compact ? 11 : 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(Color.white.opacity(0.84))
                    Text(result.model)
                        .font(.system(size: compact ? 16 : 18, weight: .black, design: .rounded))
                        .foregroundStyle(Color.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
                Spacer(minLength: 6)
                VehicleBrandLogoView(make: result.make, style: settings.logoStyle, size: compact ? 30 : 36)
                    .opacity(0.88)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, compact ? 7 : 9)
            .background(Color.black.opacity(0.35))

            Rectangle().fill(Color.white.opacity(0.14)).frame(height: 0.7)

            dossierRow(label: l10n.isChinese ? "型号" : "Model", value: result.chassisCode, compact: compact)
            dossierRow(label: l10n.isChinese ? "年份" : "Years", value: result.years, compact: compact)
            dossierRowWithBadge(
                label: l10n.isChinese ? "权限" : "Access",
                value: result.accessStatus,
                icon: result.isLockedStatus ? "lock.fill" : "lock.open.fill",
                badgeColor: result.isLockedStatus ? Color(hex: "#F25C78") : Color(hex: "#3EE6A8"),
                compact: compact
            )
            dossierRowWithBadge(
                label: l10n.isChinese ? "保全" : "Security",
                value: result.securityLevel,
                icon: "exclamationmark.shield.fill",
                badgeColor: Color(hex: "#F25C78"),
                compact: compact
            )
            dossierRowWithBadge(
                label: l10n.isChinese ? "追踪器" : "Tracker",
                value: result.trackerLevel,
                icon: "location.fill",
                badgeColor: Color(hex: "#F25C78"),
                compact: compact
            )
            dossierRow(label: l10n.isChinese ? "价格" : "Price", value: result.estimatedPrice, compact: compact)
            dossierRow(label: l10n.isChinese ? "特征" : "Highlights", value: result.distinctiveFeature, isLast: true, compact: compact)
        }
        .frame(maxWidth: compact ? 264 : 282)
        .liquidGlassRoundedRect(cornerRadius: 12, tint: Color(red: 0.08, green: 0.10, blue: 0.14).opacity(0.55), interactive: false)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .shadow(color: .black.opacity(0.45), radius: 12)
    }

    private func dossierRow(label: String, value: String, isLast: Bool = false, compact: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.84))
                Spacer(minLength: 8)
                Text(value)
                    .font(.system(size: compact ? 12 : 13, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, compact ? 4.2 : 5.0)

            if !isLast {
                Rectangle().fill(Color.white.opacity(0.11)).frame(height: 0.6)
            }
        }
    }

    private func dossierRowWithBadge(label: String, value: String, icon: String, badgeColor: Color, compact: Bool = false) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(label)
                    .font(.system(size: compact ? 11.5 : 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.84))
                Spacer(minLength: 8)
                HStack(spacing: 6) {
                    Text(value)
                        .font(.system(size: compact ? 12 : 13, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.white)
                    Image(systemName: icon)
                        .font(.system(size: compact ? 9.5 : 10, weight: .bold))
                        .foregroundStyle(badgeColor)
                        .frame(width: compact ? 17 : 19, height: compact ? 17 : 19)
                        .background(badgeColor.opacity(0.24), in: Circle())
                        .overlay(Circle().stroke(badgeColor.opacity(0.70), lineWidth: 1))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, compact ? 4.2 : 5.0)

            Rectangle().fill(Color.white.opacity(0.11)).frame(height: 0.6)
        }
    }

    // MARK: - Bottom / Right-Side Hold-to-Scan WAiNK Trigger Button

    private func bottomAimingControls(isLandscape: Bool) -> some View {
        let isHolding = isPressingScanButton && phase == .acquired

        let promptText: String = {
            if isHolding {
                return l10n.isChinese ? "正在扫描..." : "Scanning..."
            } else if !livePolygons.isEmpty {
                return l10n.isChinese ? "已对焦车辆 · 按住扫描" : "Focused · Hold"
            } else {
                return l10n.isChinese ? "瞄准车辆 · 按住扫描" : "Aim · Hold"
            }
        }()

        return VStack(spacing: isLandscape ? 8 : 12) {
            if !isLandscape {
                Text(promptText)
                    .font(.system(size: 13.5, weight: .bold, design: .rounded))
                    .foregroundStyle(!livePolygons.isEmpty && !isHolding ? Color(hex: "#6CE4FF") : Color.white.opacity(0.94))
                    .shadow(color: .black.opacity(0.85), radius: 4, x: 0, y: 1)
            }

            WAiNKGradientBadge(
                size: isLandscape ? 62 : 68,
                petalRotation: 0,
                petalScale: isHolding ? 0.92 : 1.0
            )
            .opacity(isHolding ? 1.0 : 0.90)
            .frame(width: 76, height: 76)
            .shadow(
                color: (isHolding ? Color(hex: "#58DCF0") : Color.black).opacity(isHolding ? 0.55 : 0.50),
                radius: isHolding ? 14 : 8
            )
            .contentShape(Circle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { _ in
                        if !isPressingScanButton {
                            startHoldToScan()
                        }
                    }
                    .onEnded { _ in
                        endHoldToScan()
                    }
            )
            .accessibilityLabel(l10n.isChinese ? "按住识别车辆" : "Hold to Scan Vehicle")

            if isLandscape {
                Text(promptText)
                    .font(.system(size: 11.5, weight: .bold, design: .rounded))
                    .foregroundStyle(!livePolygons.isEmpty && !isHolding ? Color(hex: "#6CE4FF") : Color.white.opacity(0.92))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 96)
                    .shadow(color: .black.opacity(0.85), radius: 3)
            }
        }
        .padding(.bottom, isLandscape ? 0 : 6)
    }

    private func simulatorStandbyView(viewportSize: CGSize) -> some View {
        Image(uiImage: Self.renderSyntheticStudioCarImage())
            .resizable()
            .scaledToFill()
            .frame(width: viewportSize.width, height: viewportSize.height)
            .clipped()
    }

    // MARK: - Strict Hold-to-Scan Tracking & Identifying State Machine

    private func handleLiveCameraFrame(_ pixelBuffer: CVPixelBuffer, orientation: CGImagePropertyOrientation) {
        guard (phase == .aiming || phase == .acquired),
              !isLiveContourBusy else { return }
        isLiveContourBusy = true
        Task {
            let det = await VisionContourExtractor.detectLiveVehicleContour(from: pixelBuffer, orientation: orientation)
            await MainActor.run {
                self.isLiveContourBusy = false
                guard (self.phase == .aiming || self.phase == .acquired) else { return }
                if let det {
                    let wasEmpty = self.livePolygons.isEmpty && self.liveMaskImage == nil
                    self.missedLiveFrames = 0
                    self.livePolygons = det.polygons
                    self.liveMaskImage = det.maskImage
                    self.liveBoundingBox = det.boundingBox
                    self.liveImageSize = det.imageSize
                    if wasEmpty && self.phase == .aiming {
                        HapticManager.shared.softTap()
                        ScannerSoundEngine.shared.playTargetAcquire()
                    }
                } else {
                    self.missedLiveFrames += 1
                    if self.missedLiveFrames >= 2 {
                        self.livePolygons = []
                        self.liveMaskImage = nil
                    }
                }
            }
        }
    }

    private func startHoldToScan() {
        guard phase == .aiming, !isPressingScanButton else { return }
        statusBannerMessage = nil
        isLegacyCroppedHistoryView = false
        preflightContourTask?.cancel()
        preflightContourTask = nil
        preflightShot = nil
        preflightJPEG = nil
        isPressingScanButton = true
        phase = .acquired
        fillProgress = 0

        if !camera.isCameraUnavailable && camera.isAuthorized {
            camera.isLiveDetectionEnabled = true
        }

        HapticManager.shared.softTap()
        ScannerSoundEngine.shared.startScanningFill()

        acquireTimerTask?.cancel()
        acquireTimerTask = Task { @MainActor in
            let steps = 9
            for i in 1...steps {
                try? await Task.sleep(nanoseconds: 50_000_000)
                guard !Task.isCancelled, isPressingScanButton, phase == .acquired else { return }
                withAnimation(.linear(duration: 0.055)) {
                    fillProgress = (CGFloat(i) / CGFloat(steps)) * 0.80
                }
                if i == 2, !camera.isCameraUnavailable && camera.isAuthorized, preflightShot == nil {
                    let knownBox = (!livePolygons.isEmpty || liveMaskImage != nil) ? liveBoundingBox : nil
                    Task { @MainActor in
                        if let shot = await camera.snapshotOrCaptureStill() {
                            guard isPressingScanButton, phase == .acquired else { return }
                            preflightShot = shot
                            preflightContourTask = Task.detached(priority: .userInitiated) {
                                await VisionContourExtractor.extractOutlineAndCrop(from: shot)
                            }
                            let fastJPEG = await Task.detached(priority: .userInitiated) {
                                VisionContourExtractor.prepareFastUploadJPEG(from: shot, normalizedBox: knownBox)
                            }.value
                            guard isPressingScanButton, phase == .acquired else { return }
                            preflightJPEG = fastJPEG
                        }
                    }
                }
            }
            guard !Task.isCancelled, isPressingScanButton, phase == .acquired else { return }
            isPressingScanButton = false
            camera.isLiveDetectionEnabled = false
            acquireTimerTask = nil

            if !camera.isCameraUnavailable && camera.isAuthorized {
                let resolvedShot: UIImage?
                if let preflightShot {
                    resolvedShot = preflightShot
                } else {
                    resolvedShot = await camera.snapshotOrCaptureStill()
                }
                if let shot = resolvedShot {
                    let jpeg = preflightJPEG
                    let contourTask = preflightContourTask
                    preflightShot = nil
                    preflightJPEG = nil
                    preflightContourTask = nil
                    launchIdentification(
                        with: shot,
                        precomputedJPEG: jpeg,
                        existingContourTask: contourTask,
                        fromHold: true
                    )
                } else {
                    cancelAcquiredToAiming()
                }
            } else {
                triggerDemoLoadingThenLock()
            }
        }
    }

    private func endHoldToScan() {
        guard isPressingScanButton else { return }
        isPressingScanButton = false
        if phase == .acquired {
            cancelAcquiredToAiming()
        }
    }

    private func cancelAcquiredToAiming() {
        ScannerSoundEngine.shared.stopScanningLoop()
        acquireTimerTask?.cancel()
        acquireTimerTask = nil
        identifyTask?.cancel()
        identifyTask = nil
        preflightContourTask?.cancel()
        preflightContourTask = nil
        preflightShot = nil
        preflightJPEG = nil
        isPressingScanButton = false
        camera.isLiveDetectionEnabled = (!camera.isCameraUnavailable && camera.isAuthorized)
        fillProgress = 0
        lockFlash = 0
        phase = .aiming
    }

    private func launchIdentification(
        with image: UIImage,
        precomputedJPEG: Data? = nil,
        existingContourTask: Task<ExtractedVehicleContour, Never>? = nil,
        fromHold: Bool
    ) {
        acquireTimerTask?.cancel()
        acquireTimerTask = nil
        identifyTask?.cancel()
        identifyTask = Task { @MainActor in
            await beginIdentifyingPhase(
                with: image,
                precomputedJPEG: precomputedJPEG,
                existingContourTask: existingContourTask,
                fromHold: fromHold
            )
        }
    }

    private func beginIdentifyingPhase(
        with image: UIImage,
        precomputedJPEG: Data? = nil,
        existingContourTask: Task<ExtractedVehicleContour, Never>? = nil,
        fromHold: Bool = false
    ) async {
        camera.isLiveDetectionEnabled = false

        isLegacyCroppedHistoryView = false
        capturedImage = image
        extractedContour = nil
        scanResult = nil
        lockFlash = 0
        if !fromHold {
            fillProgress = 0.0
        }
        phase = .identifying
        HapticManager.shared.detent()
        if !fromHold || !ScannerSoundEngine.shared.isScanningLoopActive {
            ScannerSoundEngine.shared.startScanningFill()
        }

        let knownBox: CGRect? = fromHold && (!livePolygons.isEmpty || liveMaskImage != nil) ? liveBoundingBox : nil
        let maskTask = existingContourTask ?? Task.detached(priority: .userInitiated) {
            await VisionContourExtractor.extractOutlineAndCrop(from: image)
        }

        let uploadJPEG: Data
        if let precomputedJPEG, !precomputedJPEG.isEmpty {
            uploadJPEG = precomputedJPEG
        } else {
            uploadJPEG = await Task.detached(priority: .userInitiated) {
                VisionContourExtractor.prepareFastUploadJPEG(from: image, normalizedBox: knownBox)
            }.value
        }
        guard !Task.isCancelled else {
            maskTask.cancel()
            return
        }

        async let apiOutcome = VehicleIdentifierService.identifyVehicle(
            jpegData: uploadJPEG,
            isVehicleDetected: true,
            isChinese: l10n.isChinese,
            currency: settings.currency
        )

        let contour = await maskTask.value
        guard !Task.isCancelled else { return }
        extractedContour = contour
        withAnimation(.easeOut(duration: 0.50)) {
            fillProgress = fromHold ? 0.94 : 0.88
        }

        let outcome = await apiOutcome
        guard !Task.isCancelled else { return }

        switch outcome {
        case .identified(let identified):
            scanResult = identified
            phase = .completed
            fillProgress = 1.0
            lockFlash = 1.0
            withAnimation(.easeOut(duration: 0.28)) {
                lockFlash = 0.0
            }
            HapticManager.shared.heavySwitch()
            ScannerSoundEngine.shared.playLockConfirm()
            let fallbackThumb = contour.croppedJPEGData.isEmpty ? uploadJPEG : contour.croppedJPEGData
            history.saveResult(
                identified,
                fullFrameImage: image,
                maskImage: contour.maskImage,
                normalizedBox: contour.normalizedBoundingBox,
                imageData: fallbackThumb
            )

        case .notAVehicle(let reason):
            ScannerSoundEngine.shared.playScanError()
            resetToAiming()
            showTemporaryBanner(reason, durationSeconds: 2.4)

        case .needsBackendConfiguration:
            ScannerSoundEngine.shared.playScanError()
            resetToAiming()
            showTemporaryBanner(
                l10n.isChinese
                    ? "请先在右上角设置填入识车 Worker 地址"
                    : "Configure a scanner Worker URL in Settings first",
                durationSeconds: 3.0
            )

        case .failed(let message):
            ScannerSoundEngine.shared.playScanError()
            resetToAiming()
            if !message.isEmpty {
                showTemporaryBanner(message, durationSeconds: 3.0)
            }
        }
    }

    private func showTemporaryBanner(_ message: String, durationSeconds: Double) {
        bannerDismissTask?.cancel()
        withAnimation(.easeOut(duration: 0.2)) {
            statusBannerMessage = message
        }
        bannerDismissTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(durationSeconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            withAnimation(.easeIn(duration: 0.2)) {
                statusBannerMessage = nil
            }
        }
    }

    private func triggerDemoLoadingPreview() {
        isLegacyCroppedHistoryView = false
        let img = Self.renderSyntheticStudioCarImage()
        capturedImage = img
        extractedContour = ExtractedVehicleContour(
            polygons: [Self.syntheticCarPolygon],
            imageSize: img.size,
            normalizedBoundingBox: CGRect(x: 0.24, y: 0.45, width: 0.54, height: 0.24),
            croppedJPEGData: img.jpegData(compressionQuality: 0.85) ?? Data(),
            dominantColorChinese: "钛银灰",
            dominantColorEnglish: "Silver",
            isFallbackOutline: false,
            isVehicleDetected: true
        )
        phase = .identifying
        fillProgress = 0.62
    }

    private func triggerDemoLoadingThenLock() {
        triggerDemoLoadingPreview()
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 1_500_000_000)
            guard phase == .identifying else { return }
            scanResult = VehicleScanResult.demoSample(isChinese: l10n.isChinese, currency: settings.currency)
            phase = .completed
            fillProgress = 1.0
            lockFlash = 1.0
            withAnimation(.easeOut(duration: 0.28)) {
                lockFlash = 0.0
            }
            HapticManager.shared.heavySwitch()
            ScannerSoundEngine.shared.playLockConfirm()
        }
    }

    private func triggerDemoSampleScan() {
        isLegacyCroppedHistoryView = false
        let img = Self.renderSyntheticStudioCarImage()
        capturedImage = img
        extractedContour = ExtractedVehicleContour(
            polygons: [Self.syntheticCarPolygon],
            imageSize: img.size,
            normalizedBoundingBox: CGRect(x: 0.24, y: 0.45, width: 0.54, height: 0.24),
            croppedJPEGData: img.jpegData(compressionQuality: 0.85) ?? Data(),
            dominantColorChinese: "钛银灰",
            dominantColorEnglish: "Silver",
            isFallbackOutline: false,
            isVehicleDetected: true
        )
        let sampleResult = VehicleScanResult.demoSample(isChinese: l10n.isChinese, currency: settings.currency)
        scanResult = sampleResult
        phase = .completed
        fillProgress = 1.0
        ScannerSoundEngine.shared.playLockConfirm()
        if ProcessInfo.processInfo.arguments.contains("--test-open-share") {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 800_000_000)
                guard phase == .completed else { return }
                renderAndShareComposite(result: sampleResult)
            }
        }
    }

    private func openHistoryItem(_ item: VehicleScanResult) {
        ScannerSoundEngine.shared.stopScanningLoop()
        acquireTimerTask?.cancel()
        acquireTimerTask = nil
        identifyTask?.cancel()
        identifyTask = nil
        camera.isLiveDetectionEnabled = false
        isPressingScanButton = false
        showHistorySheet = false

        scanResult = item
        fillProgress = 1.0
        lockFlash = 0
        phase = .completed

        if let url = history.imageURL(for: item),
           let img = UIImage(contentsOfFile: url.path) {
            capturedImage = img
            isLegacyCroppedHistoryView = (item.isFullFrameImage != true)

            if let maskURL = history.maskImageURL(for: item),
               let savedMask = UIImage(contentsOfFile: maskURL.path) {
                extractedContour = ExtractedVehicleContour(
                    polygons: [],
                    maskImage: savedMask,
                    imageSize: img.size,
                    normalizedBoundingBox: item.savedNormalizedBox ?? CGRect(x: 0.15, y: 0.25, width: 0.70, height: 0.50),
                    croppedJPEGData: Data(),
                    dominantColorChinese: "",
                    dominantColorEnglish: "",
                    isFallbackOutline: false,
                    isVehicleDetected: true
                )
            } else {
                extractedContour = nil
                let targetID = item.id
                identifyTask = Task { @MainActor in
                    let reContour = await VisionContourExtractor.extractOutlineAndCrop(from: img)
                    guard !Task.isCancelled, phase == .completed, scanResult?.id == targetID else { return }
                    extractedContour = reContour
                }
            }
        } else {
            isLegacyCroppedHistoryView = false
            let synth = Self.renderSyntheticStudioCarImage()
            capturedImage = synth
            extractedContour = ExtractedVehicleContour(
                polygons: [Self.syntheticCarPolygon],
                imageSize: synth.size,
                normalizedBoundingBox: CGRect(x: 0.25, y: 0.44, width: 0.50, height: 0.25),
                croppedJPEGData: Data(),
                dominantColorChinese: "钛银灰",
                dominantColorEnglish: "Silver",
                isFallbackOutline: false,
                isVehicleDetected: true
            )
        }
    }

    private func resetToAiming() {
        ScannerSoundEngine.shared.stopScanningLoop()
        HapticManager.shared.softTap()
        acquireTimerTask?.cancel()
        acquireTimerTask = nil
        identifyTask?.cancel()
        identifyTask = nil
        preflightContourTask?.cancel()
        preflightContourTask = nil
        preflightShot = nil
        preflightJPEG = nil
        isPressingScanButton = false
        isLegacyCroppedHistoryView = false
        capturedImage = nil
        livePolygons = []
        liveMaskImage = nil
        missedLiveFrames = 0
        extractedContour = nil
        scanResult = nil
        fillProgress = 0
        lockFlash = 0
        phase = .aiming
        camera.isLiveDetectionEnabled = (!camera.isCameraUnavailable && camera.isAuthorized)
    }

    private func renderAndShareComposite(result: VehicleScanResult) {
        let size = CGSize(width: 540, height: 960)
        let cardView = ZStack {
            if let img = capturedImage {
                let targetViewport: CGSize = {
                    guard isLegacyCroppedHistoryView else { return size }
                    let s = min(size.width / max(1, img.size.width), size.height / max(1, img.size.height))
                    return CGSize(width: max(1, img.size.width * s), height: max(1, img.size.height * s))
                }()
                if isLegacyCroppedHistoryView {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size.width, height: size.height)
                        .blur(radius: 26)
                        .opacity(0.45)
                        .clipped()
                }
                ZStack {
                    Image(uiImage: img)
                        .resizable()
                        .scaledToFill()
                        .frame(width: targetViewport.width, height: targetViewport.height)
                        .clipped()
                    if let contour = extractedContour {
                        let shareGradient = LinearGradient(
                            colors: [
                                Color(hex: "#00C8F0"),
                                Color(hex: "#18B4EA"),
                                Color(hex: "#4C6EF5"),
                                Color(hex: "#8A50EB")
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        let shareMask: AnyView? = {
                            if let maskImage = contour.maskImage {
                                return AnyView(
                                    Image(uiImage: maskImage)
                                        .resizable()
                                        .interpolation(.high)
                                        .scaledToFill()
                                        .frame(width: targetViewport.width, height: targetViewport.height)
                                        .clipped()
                                )
                            } else if !contour.polygons.isEmpty {
                                return AnyView(
                                    Path { p in
                                        for poly in contour.polygons where poly.count >= 3 {
                                            p.move(to: VisionContourExtractor.projectNormalizedPoint(poly[0], imageSize: contour.imageSize, viewportSize: targetViewport))
                                            for pt in poly.dropFirst() {
                                                p.addLine(to: VisionContourExtractor.projectNormalizedPoint(pt, imageSize: contour.imageSize, viewportSize: targetViewport))
                                            }
                                            p.closeSubpath()
                                        }
                                    }
                                    .fill(Color.white)
                                )
                            }
                            return nil
                        }()
                        if let shareMask {
                            ZStack {
                                shareGradient.frame(width: targetViewport.width, height: targetViewport.height).mask(shareMask).opacity(0.72).blendMode(.color)
                                shareGradient.frame(width: targetViewport.width, height: targetViewport.height).mask(shareMask).opacity(0.30)
                                shareGradient.frame(width: targetViewport.width, height: targetViewport.height).mask(shareMask).opacity(0.06).blendMode(.screen)
                            }
                        }
                    }
                }
                .frame(width: targetViewport.width, height: targetViewport.height)
                .clipped()
            } else {
                Color.black
            }
            VStack {
                HStack {
                    scannerDossierCard(result: result)
                    Spacer()
                }
                .padding(.top, 52)
                .padding(.horizontal, 16)
                Spacer()
                Text("FANMADE PARODY • VICE RADIO SCANNER")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.white.opacity(0.68))
                    .shadow(color: .black, radius: 3)
                    .padding(.bottom, 18)
            }
        }
        .frame(width: size.width, height: size.height)

        HapticManager.shared.softTap()
        let renderer = ImageRenderer(content: cardView)
        renderer.scale = 2.0
        guard let outImg = renderer.uiImage else {
            return
        }
        let brand = VehicleBrandCatalog.resolve(make: result.make)
        let title = "\(brand.displayMake(style: settings.logoStyle)) \(result.model) • 望尻相机"
        Self.presentSystemPhotoShareSheet(image: outImg, title: title)
    }

    @MainActor
    private static func presentSystemPhotoShareSheet(image: UIImage, title: String) {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        let rootVC = activeScene?.windows.first(where: \.isKeyWindow)?.rootViewController
            ?? activeScene?.windows.first?.rootViewController
        guard var topVC = rootVC else { return }
        while let presented = topVC.presentedViewController {
            topVC = presented
        }
        guard !(topVC is UIActivityViewController) else { return }

        let source = ScannerPhotoActivityItemSource(image: image, title: title)
        let activityVC = UIActivityViewController(activityItems: [source], applicationActivities: nil)
        if let popover = activityVC.popoverPresentationController {
            popover.sourceView = topVC.view
            popover.sourceRect = CGRect(
                x: topVC.view.bounds.midX,
                y: topVC.view.bounds.midY,
                width: 1,
                height: 1
            )
            popover.permittedArrowDirections = []
        }
        topVC.present(activityVC, animated: true)
    }

    private static let syntheticCarPolygon: [CGPoint] = [
        CGPoint(x: 0.25, y: 0.61),
        CGPoint(x: 0.28, y: 0.54),
        CGPoint(x: 0.37, y: 0.47),
        CGPoint(x: 0.57, y: 0.46),
        CGPoint(x: 0.69, y: 0.53),
        CGPoint(x: 0.77, y: 0.56),
        CGPoint(x: 0.77, y: 0.63),
        CGPoint(x: 0.69, y: 0.66),
        CGPoint(x: 0.34, y: 0.66)
    ]

    private static func renderSyntheticStudioCarImage() -> UIImage {
        let size = CGSize(width: 720, height: 1280)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { ctx in
            let cg = ctx.cgContext
            let bgColors = [UIColor(white: 0.14, alpha: 1).cgColor, UIColor(white: 0.05, alpha: 1).cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0, 1]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            }

            // Warm metallic sedan paint with body highlight & dark glass / wheels so translucency is clearly verifiable
            cg.setFillColor(UIColor(red: 0.72, green: 0.73, blue: 0.68, alpha: 1).cgColor)
            let path = UIBezierPath()
            for (idx, pt) in syntheticCarPolygon.enumerated() {
                let p = CGPoint(x: pt.x * size.width, y: pt.y * size.height)
                if idx == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            path.close()
            path.fill()

            // Specular highlight stripe along beltline
            cg.setStrokeColor(UIColor.white.withAlphaComponent(0.65).cgColor)
            cg.setLineWidth(4)
            cg.move(to: CGPoint(x: size.width * 0.29, y: size.height * 0.565))
            cg.addLine(to: CGPoint(x: size.width * 0.75, y: size.height * 0.585))
            cg.strokePath()

            // Tinted greenhouse cabin glass
            cg.setFillColor(UIColor(white: 0.10, alpha: 0.92).cgColor)
            let cabin = UIBezierPath(roundedRect: CGRect(x: size.width * 0.35, y: size.height * 0.485, width: size.width * 0.24, height: size.height * 0.068), cornerRadius: 14)
            cabin.fill()

            // Dark wheel wells & alloy rims
            for wx in [0.35, 0.67] {
                let cx = size.width * wx
                let cy = size.height * 0.642
                cg.setFillColor(UIColor(white: 0.07, alpha: 1).cgColor)
                cg.fillEllipse(in: CGRect(x: cx - 32, y: cy - 32, width: 64, height: 64))
                cg.setFillColor(UIColor(white: 0.62, alpha: 1).cgColor)
                cg.fillEllipse(in: CGRect(x: cx - 16, y: cy - 16, width: 32, height: 32))
            }
        }
    }
}

/// 6-petal WAiNK emblem matching the GTA VI reticle, scanner button, & entry icon.
struct WAiNKPetalGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) * 0.49
        let inner = radius * 0.18
        for i in 0..<6 {
            let angle = (Double(i) * .pi / 3.0) - .pi / 2.0
            let tip = CGPoint(x: c.x + CGFloat(cos(angle)) * radius, y: c.y + CGFloat(sin(angle)) * radius)
            let base = CGPoint(x: c.x + CGFloat(cos(angle)) * inner, y: c.y + CGFloat(sin(angle)) * inner)
            let spread: Double = 0.24
            let c1 = CGPoint(x: c.x + CGFloat(cos(angle - spread)) * radius * 0.58, y: c.y + CGFloat(sin(angle - spread)) * radius * 0.58)
            let c2 = CGPoint(x: c.x + CGFloat(cos(angle + spread)) * radius * 0.58, y: c.y + CGFloat(sin(angle + spread)) * radius * 0.58)
            path.move(to: base)
            path.addQuadCurve(to: tip, control: c1)
            path.addQuadCurve(to: base, control: c2)
            path.closeSubpath()
        }
        return path
    }
}

private struct SpinningReticlePetal: View {
    @State private var angle: Double = 0

    var body: some View {
        ZStack {
            WAiNKPetalGlyph()
                .stroke(Color.black.opacity(0.55), style: StrokeStyle(lineWidth: 2.2, lineJoin: .round))
                .frame(width: 28, height: 28)
            WAiNKPetalGlyph()
                .fill(Color.white)
                .frame(width: 28, height: 28)
        }
        .rotationEffect(.degrees(angle))
        .onAppear {
            angle = 0
            withAnimation(.linear(duration: 0.85).repeatForever(autoreverses: false)) {
                angle = 360
            }
        }
    }
}

/// Cyan -> Lavender -> Pink diagonal gradient WAiNK badge matching the reference HUD emblem.
struct CornerBracketsShape: Shape {
    let armLength: CGFloat
    let cornerRadius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let r = min(cornerRadius, armLength * 0.4)
        let arm = armLength

        path.move(to: CGPoint(x: rect.minX, y: rect.minY + arm))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + r))
        path.addQuadCurve(to: CGPoint(x: rect.minX + r, y: rect.minY), control: CGPoint(x: rect.minX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.minX + arm, y: rect.minY))

        path.move(to: CGPoint(x: rect.maxX - arm, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - r, y: rect.minY))
        path.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.minY + r), control: CGPoint(x: rect.maxX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + arm))

        path.move(to: CGPoint(x: rect.maxX, y: rect.maxY - arm))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        path.addQuadCurve(to: CGPoint(x: rect.maxX - r, y: rect.maxY), control: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.maxX - arm, y: rect.maxY))

        path.move(to: CGPoint(x: rect.minX + arm, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        path.addQuadCurve(to: CGPoint(x: rect.minX, y: rect.maxY - r), control: CGPoint(x: rect.minX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY - arm))

        return path
    }
}

struct WAiNKGradientBadge: View {
    let size: CGFloat
    var petalRotation: Double = 0
    var petalScale: CGFloat = 1.0

    var body: some View {
        ZStack {
            Circle()
                .fill(
                    LinearGradient(
                        colors: [
                            Color(hex: "#58DCF0"),
                            Color(hex: "#A989E8"),
                            Color(hex: "#F261A6")
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    Circle()
                        .stroke(Color.white.opacity(0.28), lineWidth: max(1, size * 0.025))
                )

            WAiNKPetalGlyph()
                .fill(Color.white.opacity(0.95))
                .frame(width: size * 0.72, height: size * 0.72)
                .scaleEffect(petalScale)
                .rotationEffect(.degrees(petalRotation))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - History & Scanner Settings (Vision API + R2 CoreML Car Model)

private struct ScannerHistorySheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var history: VehicleScanHistoryStore
    @ObservedObject private var l10n = LocalizationManager.shared
    let onSelect: (VehicleScanResult) -> Void

    var body: some View {
        NavigationStack {
            List {
                if history.items.isEmpty {
                    Text(l10n.isChinese ? "暂无车辆扫描记录" : "No vehicle scan history yet")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(history.items) { item in
                        Button {
                            onSelect(item)
                        } label: {
                            HStack(spacing: 12) {
                                if let url = history.imageURL(for: item),
                                   let img = UIImage(contentsOfFile: url.path) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFill()
                                        .frame(width: 56, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 6))
                                }
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("\(item.make) \(item.model)")
                                        .font(.subheadline.weight(.bold))
                                    Text("\(item.chassisCode) • \(item.years) • \(item.estimatedPrice)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(l10n.isChinese ? "望尻相机扫描记录" : "WAiNK Scan History")
            .toolbar {
                if !history.items.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(l10n.isChinese ? "清空" : "Clear", role: .destructive) {
                            history.clearAll()
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l10n.isChinese ? "关闭" : "Done") { dismiss() }
                }
            }
        }
    }
}

struct ScannerSettingsSheet: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var settings: ScannerSettingsStore
    @ObservedObject var coreMLManager: CoreMLVehicleModelManager
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker(l10n.isChinese ? "识别模式" : "Recognition Mode", selection: $settings.backendMode) {
                        Text(l10n.isChinese ? "自建 Worker" : "Self-Hosted Worker").tag(ScannerBackendMode.worker)
                        Text(l10n.isChinese ? "自定义视觉 API" : "Custom Vision API").tag(ScannerBackendMode.customVisionAPI)
                    }
                    .pickerStyle(.segmented)

                    HStack {
                        Text(l10n.isChinese ? "当前状态" : "Backend Status")
                        Spacer()
                        Text(settings.isBackendReady
                             ? (l10n.isChinese ? "已就绪" : "Ready")
                             : (l10n.isChinese ? "待配置" : "Needs Setup"))
                            .font(.caption.monospaced())
                            .foregroundStyle(settings.isBackendReady ? LeonidaTheme.cyanGlow : LeonidaTheme.coralPink)
                    }

                    if settings.backendMode == .worker {
                        TextField(
                            l10n.isChinese ? "自建 Worker 地址（如 https://scan.example.com）" : "Self-Hosted Worker URL (e.g. https://scan.example.com)",
                            text: $settings.customEndpoint
                        )
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        SecureField(
                            l10n.isChinese ? "可选访问口令（SCANNER_TOKEN）" : "Optional Bearer Token (SCANNER_TOKEN)",
                            text: $settings.workerAuthToken
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        if !settings.customEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            Button {
                                settings.customEndpoint = ""
                            } label: {
                                Label(
                                    l10n.isChinese ? "清空自定义 Worker 地址" : "Clear Custom Worker URL",
                                    systemImage: "xmark.circle"
                                )
                                .font(.caption)
                            }
                        }
                    } else {
                        TextField(
                            l10n.isChinese ? "API 地址（兼容 OpenAI /v1/chat/completions）" : "Vision API URL (OpenAI-compatible /v1/chat/completions)",
                            text: $settings.visionAPIEndpoint
                        )
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        SecureField(
                            l10n.isChinese ? "API Key（仅保存在本机）" : "API Key (stored locally on device)",
                            text: $settings.visionAPIKey
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        TextField(
                            l10n.isChinese ? "视觉模型名称（如 gpt-4o-mini / gemini-2.5-flash / qwen-vl-plus）" : "Model Name (e.g. gpt-4o-mini / gemini-2.5-flash)",
                            text: $settings.visionModelName
                        )
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(l10n.isChinese ? "前置提示词（留空自动使用内置标准提示词）" : "System Prompt (blank = built-in prompt)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if settings.visionCustomPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Button(l10n.isChinese ? "载入默认模板编辑" : "Load Template") {
                                        settings.visionCustomPrompt = ScannerSettingsStore.defaultVisionPrompt(
                                            isChinese: l10n.isChinese,
                                            currency: settings.currency
                                        )
                                    }
                                    .font(.caption)
                                } else {
                                    Button(l10n.isChinese ? "恢复默认提示词" : "Reset Default") {
                                        settings.visionCustomPrompt = ""
                                    }
                                    .font(.caption)
                                }
                            }
                            TextEditor(text: $settings.visionCustomPrompt)
                                .font(.system(size: 11.5, design: .monospaced))
                                .frame(minHeight: 88)
                        }
                    }

                    if let guideURL = URL(string: ScannerSettingsStore.scannerGuideURL) {
                        Link(destination: guideURL) {
                            Label(
                                l10n.isChinese ? "查看自建 Worker 与视觉模型配置说明" : "View Self-Host & Vision API Setup Guide",
                                systemImage: "doc.text.fill"
                            )
                            .font(.caption.weight(.semibold))
                        }
                    }
                } header: {
                    Text(l10n.isChinese ? "云端车型识别（自建 Worker / 自定义视觉模型）" : "Vehicle Recognition Backend")
                } footer: {
                    Text(l10n.isChinese
                         ? "开源版本不包含公共识车额度；请部署自建 Cloudflare Worker，或直接填入支持视觉输入的 OpenAI 兼容模型接口。"
                         : "Public builds do not bundle shared cloud quota. Deploy your own Cloudflare Worker or connect any OpenAI-compatible Vision API.")
                }

                Section {
                    TextField(
                        l10n.isChinese ? "输入 R2 模型清单 car_model_manifest.json 地址" : "Enter R2 car_model_manifest.json URL",
                        text: $coreMLManager.manifestURL
                    )
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                    if let derived = CoreMLVehicleModelManager.deriveDefaultModelManifestURL(
                        fromRadioSourceURL: RadioLibraryManager.shared.remoteManifestOrBaseURL
                    ), coreMLManager.manifestURL.trimmingCharacters(in: .whitespacesAndNewlines) != derived {
                        Button {
                            coreMLManager.manifestURL = derived
                        } label: {
                            Label(
                                l10n.isChinese ? "自动填入当前电台 R2 模型地址" : "Use Current Radio R2 Model URL",
                                systemImage: "wand.and.stars"
                            )
                            .font(.caption)
                        }
                    }

                    HStack {
                        Button {
                            Task {
                                await coreMLManager.downloadAndCompileModel()
                            }
                        } label: {
                            if coreMLManager.isDownloading {
                                ProgressView()
                            } else {
                                Label(
                                    l10n.isChinese ? "下载 R2 遮罩分割包（YOLO + FastSAM）" : "Download R2 Silhouette Pack",
                                    systemImage: "arrow.down.circle.fill"
                                )
                            }
                        }
                        .disabled(coreMLManager.isDownloading)

                        Spacer()

                        Text(coreMLManager.isFullThreeModelPackInstalled
                             ? (l10n.isChinese ? "三模型已就绪" : "All 3 Ready")
                             : (coreMLManager.isModelInstalled ? (l10n.isChinese ? "已安装" : "Installed") : (l10n.isChinese ? "内置 Vision" : "Built-in Vision")))
                            .font(.caption.monospaced())
                            .foregroundStyle(coreMLManager.isModelInstalled ? LeonidaTheme.cyanGlow : .secondary)
                    }

                    if coreMLManager.isDownloading {
                        VStack(alignment: .leading, spacing: 4) {
                            ProgressView(value: coreMLManager.downloadProgress)
                            if !coreMLManager.downloadDetailText.isEmpty {
                                Text(coreMLManager.downloadDetailText)
                                    .font(.caption.monospaced())
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    if coreMLManager.isModelInstalled {
                        Button(role: .destructive) {
                            coreMLManager.removeInstalledModel()
                        } label: {
                            Label(l10n.isChinese ? "删除本地分割模型缓存" : "Remove Segmentation Cache", systemImage: "trash")
                        }
                    }

                    if let msg = coreMLManager.statusMessage {
                        Text(msg)
                            .font(.caption)
                            .foregroundStyle(LeonidaTheme.coralPink)
                    }
                } header: {
                    Text(l10n.isChinese ? "高清车体分割模型" : "High-Res Segmentation Model")
                } footer: {
                    Text(l10n.isChinese
                         ? "未安装时自动使用系统内置 Vision 分割。"
                         : "Falls back to built-in Apple Vision when not installed.")
                }

                Section {
                    Picker(l10n.isChinese ? "清单品牌 Logo 风格" : "Dossier Logo Style", selection: $settings.logoStyle) {
                        ForEach(ScannerLogoStyle.allCases) { s in
                            Text(l10n.isChinese ? s.displayName : s.displayNameEnglish).tag(s)
                        }
                    }
                    Picker(l10n.isChinese ? "估值货币单位" : "Valuation Currency", selection: $settings.currency) {
                        ForEach(ScannerCurrency.allCases) { cur in
                            Text(cur.rawValue).tag(cur)
                        }
                    }
                    Toggle(l10n.isChinese ? "扫描提示音效" : "Scanner HUD SFX", isOn: $settings.soundEffectsEnabled)
                } header: {
                    Text(l10n.isChinese ? "Logo、货币与音效" : "Logos, Currency & Audio")
                }
            }
            .navigationTitle(l10n.isChinese ? "望尻相机设置" : "WAiNK Scanner")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(l10n.isChinese ? "完成" : "Done") { dismiss() }
                }
            }
        }
    }
}

private final class ScannerPhotoActivityItemSource: NSObject, UIActivityItemSource {
    let image: UIImage
    let title: String

    init(image: UIImage, title: String) {
        self.image = image
        self.title = title
        super.init()
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        image
    }

    func activityViewController(
        _ activityViewController: UIActivityViewController,
        itemForActivityType activityType: UIActivity.ActivityType?
    ) -> Any? {
        image
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = title
        let provider = NSItemProvider(object: image)
        metadata.imageProvider = provider
        metadata.iconProvider = provider
        return metadata
    }
}
