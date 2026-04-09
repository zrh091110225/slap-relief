import AppKit
import SceneKit

@MainActor
final class CharacterSceneController {
    let scene = SCNScene()
    let cameraNode = SCNNode()

    private let stageRoot = SCNNode()
    private var rig: CharacterRig?
    private var highlightMaterials: [SCNMaterial] = []

    init() {
        setupScene()
        _ = replaceCharacter(with: .trainingDummy)
    }

    @discardableResult
    func replaceCharacter(
        with choice: CharacterChoice,
        customModelURL: URL? = nil,
        customModelCalibration: CustomModelCalibration = .default
    ) -> String? {
        rig?.root.node.removeFromParentNode()
        let rig: CharacterRig

        if let customModelURL {
            do {
                rig = try buildCustomRig(from: customModelURL, calibration: customModelCalibration)
            } catch {
                return "自定义模型加载失败：\(error.localizedDescription)"
            }
        } else {
            rig = buildRig(for: choice)
        }

        self.rig = rig
        highlightMaterials = rig.materials

        stageRoot.addChildNode(rig.root.node)
        startIdleLoop(for: rig)
        return nil
    }

    func applyCustomModelCalibration(_ calibration: CustomModelCalibration) {
        guard let customModelRoot = rig?.customModelRoot else { return }
        applyCustomModelCalibration(calibration, to: customModelRoot)
    }

    func trigger(hit event: HitEvent) {
        guard let rig else { return }

        stopIdleLoop(for: rig)
        stopMotion(for: rig)

        let profile = motionProfile(for: event.finalTier, choice: rig.choice)
        let root = rig.root
        let torso = rig.torso
        let head = rig.head
        let leftArm = rig.leftArm
        let rightArm = rig.rightArm
        let leftLeg = rig.leftLeg
        let rightLeg = rig.rightLeg

        root.node.runAction(sequence(
            on: root,
            anticipationPosition: root.baseline.position + profile.anticipationOffset,
            anticipationRotation: root.baseline.rotation + profile.anticipationRotation,
            anticipationScale: root.baseline.scale + profile.anticipationScale,
            hitPosition: root.baseline.position + profile.rootOffset,
            hitRotation: root.baseline.rotation + profile.rootRotation,
            hitScale: root.baseline.scale + profile.rootScaleOffset,
            reboundPosition: root.baseline.position - profile.rootOffset * 0.18,
            reboundRotation: root.baseline.rotation - profile.rootRotation * 0.24,
            reboundScale: root.baseline.scale - profile.rootScaleOffset * 0.20,
            profile: profile
        ), forKey: MotionKey.impact.rawValue)

        torso.node.runAction(sequence(
            on: torso,
            hitRotation: torso.baseline.rotation + profile.torsoRotation,
            hitScale: torso.baseline.scale + profile.torsoScaleOffset,
            reboundRotation: torso.baseline.rotation - profile.torsoRotation * 0.28,
            reboundScale: torso.baseline.scale - profile.torsoScaleOffset * 0.18,
            profile: profile
        ), forKey: MotionKey.impact.rawValue)

        head.node.runAction(sequence(
            on: head,
            hitPosition: head.baseline.position + profile.headOffset,
            hitRotation: head.baseline.rotation + profile.headRotation,
            reboundPosition: head.baseline.position - profile.headOffset * 0.22,
            reboundRotation: head.baseline.rotation - profile.headRotation * 0.35,
            profile: profile
        ), forKey: MotionKey.impact.rawValue)

        leftArm.node.runAction(sequence(
            on: leftArm,
            hitRotation: leftArm.baseline.rotation + profile.leftArmRotation,
            reboundRotation: leftArm.baseline.rotation - profile.leftArmRotation * 0.30,
            profile: profile
        ), forKey: MotionKey.impact.rawValue)

        rightArm.node.runAction(sequence(
            on: rightArm,
            hitRotation: rightArm.baseline.rotation + profile.rightArmRotation,
            reboundRotation: rightArm.baseline.rotation - profile.rightArmRotation * 0.30,
            profile: profile
        ), forKey: MotionKey.impact.rawValue)

        leftLeg.node.runAction(sequence(
            on: leftLeg,
            hitRotation: leftLeg.baseline.rotation + profile.leftLegRotation,
            reboundRotation: leftLeg.baseline.rotation - profile.leftLegRotation * 0.18,
            profile: profile
        ), forKey: MotionKey.impact.rawValue)

        rightLeg.node.runAction(sequence(
            on: rightLeg,
            hitRotation: rightLeg.baseline.rotation + profile.rightLegRotation,
            reboundRotation: rightLeg.baseline.rotation - profile.rightLegRotation * 0.18,
            profile: profile
        ), forKey: MotionKey.impact.rawValue)

        for extra in rig.extras {
            extra.node.runAction(sequence(
                on: extra,
                hitPosition: extra.baseline.position + profile.extraOffset,
                hitRotation: extra.baseline.rotation + profile.extraRotation,
                reboundPosition: extra.baseline.position - profile.extraOffset * 0.20,
                reboundRotation: extra.baseline.rotation - profile.extraRotation * 0.35,
                profile: profile
            ), forKey: MotionKey.impact.rawValue)
        }

        if profile.burstLevel > 0 {
            addFinalBurstMotion(to: rig, profile: profile)
        }

        animateExpression(for: event.finalTier, on: rig, profile: profile)
        flashMaterials(for: event.finalTier)
        spawnBurst(on: rig.impactAnchor, for: event.finalTier)
        animateCamera(for: event.finalTier)

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int((profile.totalDuration + 0.1) * 1000)))
            guard let self, self.rig?.root.node === rig.root.node else { return }
            self.startIdleLoop(for: rig)
        }
    }

    private func buildRig(for choice: CharacterChoice) -> CharacterRig {
        switch choice {
        case .trainingDummy:
            return buildTrainingDummyRig()
        case .jellyCube:
            return buildJellyCubeRig()
        case .orbBot:
            return buildOrbBotRig()
        }
    }

    private func buildCustomRig(from url: URL, calibration: CustomModelCalibration) throws -> CharacterRig {
        let scene = try SCNScene(url: url, options: [
            SCNSceneSource.LoadingOption.checkConsistency: true,
            SCNSceneSource.LoadingOption.convertToYUp: true,
        ])

        let root = SCNNode()
        root.position = vec(0, -0.45, 0)

        let bodyPivot = SCNNode()
        bodyPivot.position = vec(0, 0.18, 0)
        root.addChildNode(bodyPivot)

        let headPivot = SCNNode()
        headPivot.position = vec(0, 0.72, 0)
        root.addChildNode(headPivot)

        let leftArmPivot = SCNNode()
        leftArmPivot.position = vec(-0.62, 0.24, 0)
        root.addChildNode(leftArmPivot)

        let rightArmPivot = SCNNode()
        rightArmPivot.position = vec(0.62, 0.24, 0)
        root.addChildNode(rightArmPivot)

        let leftLegPivot = SCNNode()
        leftLegPivot.position = vec(-0.26, -0.58, 0)
        root.addChildNode(leftLegPivot)

        let rightLegPivot = SCNNode()
        rightLegPivot.position = vec(0.26, -0.58, 0)
        root.addChildNode(rightLegPivot)

        let importedRoot = SCNNode()
        let childNodes = scene.rootNode.childNodes.compactMap { $0.clone() }
        guard !childNodes.isEmpty else {
            throw NSError(domain: "SlapRelief.CustomModel", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "文件里没有可渲染的 3D 节点",
            ])
        }

        childNodes.forEach(importedRoot.addChildNode)
        normalizeImportedModel(importedRoot)
        let importedRootRigNode = capture(importedRoot)
        applyCustomModelCalibration(calibration, to: importedRootRigNode)

        let impactAnchor = SCNNode()
        impactAnchor.position = vec(0, 0.86, 0.28)
        importedRoot.addChildNode(impactAnchor)
        bodyPivot.addChildNode(importedRoot)

        let materials = collectMaterials(from: importedRoot)

        return CharacterRig(
            choice: .trainingDummy,
            root: capture(root),
            torso: capture(bodyPivot),
            head: capture(headPivot),
            leftArm: capture(leftArmPivot),
            rightArm: capture(rightArmPivot),
            leftLeg: capture(leftLegPivot),
            rightLeg: capture(rightLegPivot),
            customModelRoot: importedRootRigNode,
            extras: [],
            face: nil,
            impactAnchor: impactAnchor,
            materials: materials
        )
    }

    private func buildTrainingDummyRig() -> CharacterRig {
        let root = SCNNode()
        root.position = vec(0, -0.45, 0)

        let bodyPivot = SCNNode()
        bodyPivot.position = vec(0, 0.38, 0)
        root.addChildNode(bodyPivot)

        let headPivot = SCNNode()
        headPivot.position = vec(0, 1.22, 0)
        root.addChildNode(headPivot)

        let leftArmPivot = SCNNode()
        leftArmPivot.position = vec(-0.46, 0.93, 0)
        root.addChildNode(leftArmPivot)

        let rightArmPivot = SCNNode()
        rightArmPivot.position = vec(0.46, 0.93, 0)
        root.addChildNode(rightArmPivot)

        let leftLegPivot = SCNNode()
        leftLegPivot.position = vec(-0.20, -0.36, 0)
        root.addChildNode(leftLegPivot)

        let rightLegPivot = SCNNode()
        rightLegPivot.position = vec(0.20, -0.36, 0)
        root.addChildNode(rightLegPivot)

        let impactAnchor = SCNNode()
        impactAnchor.position = vec(0, 0.96, 0.18)
        root.addChildNode(impactAnchor)

        let wood = makeMaterial(diffuse: NSColor(calibratedRed: 0.72, green: 0.50, blue: 0.28, alpha: 1))
        let darkWood = makeMaterial(diffuse: NSColor(calibratedRed: 0.48, green: 0.31, blue: 0.18, alpha: 1))

        let body = SCNCapsule(capRadius: 0.42, height: 1.48)
        body.firstMaterial = wood
        bodyPivot.addChildNode(SCNNode(geometry: body))

        let head = SCNSphere(radius: 0.32)
        head.firstMaterial = darkWood
        let headNode = SCNNode(geometry: head)
        headNode.position = vec(0, 0.22, 0)
        headPivot.addChildNode(headNode)

        leftArmPivot.eulerAngles = vec(0, 0, -.pi / 3.6)
        rightArmPivot.eulerAngles = vec(0, 0, .pi / 3.6)
        leftLegPivot.eulerAngles = vec(0, 0, .pi / 28)
        rightLegPivot.eulerAngles = vec(0, 0, -.pi / 28)

        leftArmPivot.addChildNode(limb(radius: 0.08, height: 0.94, material: darkWood, centerY: -0.40))
        rightArmPivot.addChildNode(limb(radius: 0.08, height: 0.94, material: darkWood, centerY: -0.40))
        leftLegPivot.addChildNode(limb(radius: 0.10, height: 1.16, material: darkWood, centerY: -0.56))
        rightLegPivot.addChildNode(limb(radius: 0.10, height: 1.16, material: darkWood, centerY: -0.56))

        return CharacterRig(
            choice: .trainingDummy,
            root: capture(root),
            torso: capture(bodyPivot),
            head: capture(headPivot),
            leftArm: capture(leftArmPivot),
            rightArm: capture(rightArmPivot),
            leftLeg: capture(leftLegPivot),
            rightLeg: capture(rightLegPivot),
            customModelRoot: nil,
            extras: [],
            face: trainingDummyFace(on: headPivot, primary: darkWood),
            impactAnchor: impactAnchor,
            materials: [wood, darkWood]
        )
    }

    private func buildJellyCubeRig() -> CharacterRig {
        let root = SCNNode()
        root.position = vec(0, -0.42, 0)

        let bodyPivot = SCNNode()
        bodyPivot.position = vec(0, 0.18, 0)
        root.addChildNode(bodyPivot)

        let headPivot = SCNNode()
        headPivot.position = vec(0, 0.92, 0.02)
        root.addChildNode(headPivot)

        let leftArmPivot = SCNNode()
        leftArmPivot.position = vec(-0.78, 0.34, 0)
        root.addChildNode(leftArmPivot)

        let rightArmPivot = SCNNode()
        rightArmPivot.position = vec(0.78, 0.34, 0)
        root.addChildNode(rightArmPivot)

        let leftLegPivot = SCNNode()
        leftLegPivot.position = vec(-0.34, -0.58, 0)
        root.addChildNode(leftLegPivot)

        let rightLegPivot = SCNNode()
        rightLegPivot.position = vec(0.34, -0.58, 0)
        root.addChildNode(rightLegPivot)

        let impactAnchor = SCNNode()
        impactAnchor.position = vec(0, 0.70, 0.44)
        root.addChildNode(impactAnchor)

        let jelly = makeMaterial(
            diffuse: NSColor(calibratedRed: 0.24, green: 0.83, blue: 0.72, alpha: 0.95),
            emission: NSColor(calibratedRed: 0.00, green: 0.10, blue: 0.08, alpha: 1)
        )
        jelly.transparency = 0.92
        jelly.fresnelExponent = 2.5

        let accent = makeMaterial(diffuse: NSColor(calibratedRed: 0.94, green: 0.98, blue: 0.98, alpha: 1))
        let softDark = makeMaterial(diffuse: NSColor(calibratedRed: 0.09, green: 0.22, blue: 0.20, alpha: 1))

        let cube = SCNBox(width: 1.38, height: 1.28, length: 1.22, chamferRadius: 0.24)
        cube.firstMaterial = jelly
        bodyPivot.addChildNode(SCNNode(geometry: cube))

        let topBlob = SCNSphere(radius: 0.22)
        topBlob.firstMaterial = jelly
        let topBlobNode = SCNNode(geometry: topBlob)
        topBlobNode.position = vec(0, 0.12, 0)
        headPivot.addChildNode(topBlobNode)

        let eyeLeft = SCNSphere(radius: 0.10)
        eyeLeft.firstMaterial = accent
        let eyeLeftNode = SCNNode(geometry: eyeLeft)
        eyeLeftNode.position = vec(-0.20, 0.02, 0.48)
        headPivot.addChildNode(eyeLeftNode)

        let eyeRight = SCNSphere(radius: 0.10)
        eyeRight.firstMaterial = accent
        let eyeRightNode = SCNNode(geometry: eyeRight)
        eyeRightNode.position = vec(0.20, 0.02, 0.48)
        headPivot.addChildNode(eyeRightNode)

        let mouth = SCNCapsule(capRadius: 0.06, height: 0.26)
        mouth.firstMaterial = softDark
        let mouthNode = SCNNode(geometry: mouth)
        mouthNode.eulerAngles = vec(0, 0, .pi / 2)
        mouthNode.position = vec(0, -0.18, 0.50)
        headPivot.addChildNode(mouthNode)

        leftArmPivot.addChildNode(softTentacle(material: jelly, direction: -1))
        rightArmPivot.addChildNode(softTentacle(material: jelly, direction: 1))
        leftLegPivot.addChildNode(stubLeg(material: jelly))
        rightLegPivot.addChildNode(stubLeg(material: jelly))

        return CharacterRig(
            choice: .jellyCube,
            root: capture(root),
            torso: capture(bodyPivot),
            head: capture(headPivot),
            leftArm: capture(leftArmPivot),
            rightArm: capture(rightArmPivot),
            leftLeg: capture(leftLegPivot),
            rightLeg: capture(rightLegPivot),
            customModelRoot: nil,
            extras: [capture(eyeLeftNode), capture(eyeRightNode), capture(mouthNode)],
            face: jellyFace(leftEye: eyeLeftNode, rightEye: eyeRightNode, mouth: mouthNode, accent: accent, primary: softDark),
            impactAnchor: impactAnchor,
            materials: [jelly, accent, softDark]
        )
    }

    private func buildOrbBotRig() -> CharacterRig {
        let root = SCNNode()
        root.position = vec(0, -0.46, 0)

        let bodyPivot = SCNNode()
        bodyPivot.position = vec(0, 0.18, 0)
        root.addChildNode(bodyPivot)

        let headPivot = SCNNode()
        headPivot.position = vec(0, 0.68, 0.18)
        root.addChildNode(headPivot)

        let leftArmPivot = SCNNode()
        leftArmPivot.position = vec(-0.72, 0.18, 0)
        root.addChildNode(leftArmPivot)

        let rightArmPivot = SCNNode()
        rightArmPivot.position = vec(0.72, 0.18, 0)
        root.addChildNode(rightArmPivot)

        let leftLegPivot = SCNNode()
        leftLegPivot.position = vec(-0.32, -0.52, 0)
        root.addChildNode(leftLegPivot)

        let rightLegPivot = SCNNode()
        rightLegPivot.position = vec(0.32, -0.52, 0)
        root.addChildNode(rightLegPivot)

        let impactAnchor = SCNNode()
        impactAnchor.position = vec(0, 0.74, 0.56)
        root.addChildNode(impactAnchor)

        let shell = makeMaterial(diffuse: NSColor(calibratedRed: 0.82, green: 0.86, blue: 0.94, alpha: 1))
        let accent = makeMaterial(diffuse: NSColor(calibratedRed: 0.98, green: 0.59, blue: 0.16, alpha: 1))
        let dark = makeMaterial(diffuse: NSColor(calibratedRed: 0.17, green: 0.20, blue: 0.26, alpha: 1))

        let core = SCNSphere(radius: 0.74)
        core.firstMaterial = shell
        bodyPivot.addChildNode(SCNNode(geometry: core))

        let visor = SCNCapsule(capRadius: 0.14, height: 0.84)
        visor.firstMaterial = dark
        let visorNode = SCNNode(geometry: visor)
        visorNode.eulerAngles = vec(0, 0, .pi / 2)
        visorNode.position = vec(0, 0.0, 0.22)
        headPivot.addChildNode(visorNode)

        let antenna = SCNCylinder(radius: 0.05, height: 0.46)
        antenna.firstMaterial = accent
        let antennaNode = SCNNode(geometry: antenna)
        antennaNode.position = vec(0, 0.44, 0)
        headPivot.addChildNode(antennaNode)

        let tip = SCNSphere(radius: 0.11)
        tip.firstMaterial = accent
        let tipNode = SCNNode(geometry: tip)
        tipNode.position = vec(0, 0.74, 0)
        headPivot.addChildNode(tipNode)

        leftArmPivot.eulerAngles = vec(0, 0, -.pi / 5.6)
        rightArmPivot.eulerAngles = vec(0, 0, .pi / 5.6)
        leftArmPivot.addChildNode(robotArm(material: dark, accent: accent, direction: -1))
        rightArmPivot.addChildNode(robotArm(material: dark, accent: accent, direction: 1))
        leftLegPivot.addChildNode(robotLeg(material: dark, accent: accent))
        rightLegPivot.addChildNode(robotLeg(material: dark, accent: accent))

        return CharacterRig(
            choice: .orbBot,
            root: capture(root),
            torso: capture(bodyPivot),
            head: capture(headPivot),
            leftArm: capture(leftArmPivot),
            rightArm: capture(rightArmPivot),
            leftLeg: capture(leftLegPivot),
            rightLeg: capture(rightLegPivot),
            customModelRoot: nil,
            extras: [capture(visorNode), capture(antennaNode), capture(tipNode)],
            face: orbBotFace(visor: visorNode, indicator: tipNode, primary: dark, accent: accent),
            impactAnchor: impactAnchor,
            materials: [shell, accent, dark]
        )
    }

    private func setupScene() {
        scene.rootNode.addChildNode(stageRoot)
        scene.background.contents = NSColor(calibratedRed: 0.08, green: 0.09, blue: 0.13, alpha: 1)

        cameraNode.camera = SCNCamera()
        cameraNode.camera?.fieldOfView = 33
        cameraNode.position = vec(0, 0.55, 5.6)
        scene.rootNode.addChildNode(cameraNode)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .omni
        keyLight.light?.intensity = 1_450
        keyLight.position = vec(2.7, 4.4, 6.5)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .omni
        rimLight.light?.intensity = 560
        rimLight.light?.color = NSColor(calibratedRed: 0.45, green: 0.63, blue: 0.96, alpha: 1)
        rimLight.position = vec(-3.0, 2.6, 4.0)
        scene.rootNode.addChildNode(rimLight)

        let fillLight = SCNNode()
        fillLight.light = SCNLight()
        fillLight.light?.type = .ambient
        fillLight.light?.intensity = 210
        fillLight.light?.color = NSColor(calibratedRed: 0.86, green: 0.92, blue: 1, alpha: 1)
        scene.rootNode.addChildNode(fillLight)

        let floor = SCNFloor()
        floor.reflectivity = 0.08
        floor.firstMaterial = makeMaterial(
            diffuse: NSColor(calibratedRed: 0.18, green: 0.19, blue: 0.22, alpha: 1),
            emission: NSColor(calibratedRed: 0.02, green: 0.03, blue: 0.04, alpha: 1)
        )
        let floorNode = SCNNode(geometry: floor)
        floorNode.position = vec(0, -1.25, 0)
        scene.rootNode.addChildNode(floorNode)

        let backdrop = SCNPlane(width: 12, height: 6)
        backdrop.firstMaterial = makeMaterial(
            diffuse: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.20, alpha: 1),
            emission: NSColor(calibratedRed: 0.01, green: 0.02, blue: 0.03, alpha: 1)
        )
        let backdropNode = SCNNode(geometry: backdrop)
        backdropNode.position = vec(0, 1.2, -2.8)
        scene.rootNode.addChildNode(backdropNode)
    }

    private func startIdleLoop(for rig: CharacterRig) {
        stopIdleLoop(for: rig)

        rig.root.node.runAction(idleBodyAction(for: rig.choice), forKey: MotionKey.idle.rawValue)
        rig.torso.node.runAction(idleTorsoAction(for: rig.choice), forKey: MotionKey.idle.rawValue)
        rig.head.node.runAction(idleHeadAction(for: rig.choice), forKey: MotionKey.idle.rawValue)
        rig.leftArm.node.runAction(idleArmAction(for: rig.choice, direction: -1), forKey: MotionKey.idle.rawValue)
        rig.rightArm.node.runAction(idleArmAction(for: rig.choice, direction: 1), forKey: MotionKey.idle.rawValue)
        rig.leftLeg.node.runAction(idleLegAction(for: rig.choice, direction: -1), forKey: MotionKey.idle.rawValue)
        rig.rightLeg.node.runAction(idleLegAction(for: rig.choice, direction: 1), forKey: MotionKey.idle.rawValue)
        startFaceIdle(for: rig)

        for extra in rig.extras {
            extra.node.runAction(idleExtraAction(for: rig.choice), forKey: MotionKey.idle.rawValue)
        }
    }

    private func stopIdleLoop(for rig: CharacterRig) {
        for node in rig.allNodes {
            node.node.removeAction(forKey: MotionKey.idle.rawValue)
        }
    }

    private func stopMotion(for rig: CharacterRig) {
        for node in rig.allNodes {
            node.node.removeAction(forKey: MotionKey.impact.rawValue)
            node.node.removeAction(forKey: MotionKey.combo.rawValue)
        }
    }

    private func startFaceIdle(for rig: CharacterRig) {
        guard let face = rig.face else { return }

        switch rig.choice {
        case .trainingDummy:
            face.leftEye?.node.runAction(blinkAction(scaleY: 0.40, duration: 0.10), forKey: MotionKey.faceIdle.rawValue)
            face.rightEye?.node.runAction(blinkAction(scaleY: 0.40, duration: 0.10), forKey: MotionKey.faceIdle.rawValue)
            face.mouth?.node.runAction(idleExtraAction(for: .trainingDummy), forKey: MotionKey.faceIdle.rawValue)
        case .jellyCube:
            face.leftEye?.node.runAction(blinkAction(scaleY: 0.25, duration: 0.12), forKey: MotionKey.faceIdle.rawValue)
            face.rightEye?.node.runAction(blinkAction(scaleY: 0.25, duration: 0.12), forKey: MotionKey.faceIdle.rawValue)
            face.mouth?.node.runAction(scaleAction(by: vec(0.04, 0.02, 0.02), duration: 0.8).reversedRepeat(), forKey: MotionKey.faceIdle.rawValue)
        case .orbBot:
            face.primaryMaterial?.emission.contents = NSColor(calibratedRed: 0.06, green: 0.10, blue: 0.16, alpha: 1)
            face.indicator?.node.runAction(scaleAction(by: vec(0.08, 0.08, 0.08), duration: 0.55).reversedRepeat(), forKey: MotionKey.faceIdle.rawValue)
        }
    }

    private func animateExpression(for finalTier: Int, on rig: CharacterRig, profile: MotionProfile) {
        guard let face = rig.face else { return }
        let phase = HitClassifier.phase(forFinalTier: finalTier)

        for node in face.allNodes {
            node.node.removeAction(forKey: MotionKey.faceIdle.rawValue)
            node.node.removeAction(forKey: MotionKey.faceImpact.rawValue)
        }

        let expressionColor = expressionColor(for: finalTier, choice: rig.choice)
        if let primaryMaterial = face.primaryMaterial {
            primaryMaterial.emission.contents = expressionColor
            Task { @MainActor [weak primaryMaterial] in
                try? await Task.sleep(for: .milliseconds(220))
                primaryMaterial?.emission.contents = rig.choice == .orbBot ? NSColor(calibratedRed: 0.06, green: 0.10, blue: 0.16, alpha: 1) : NSColor.black
            }
        }

        switch rig.choice {
        case .trainingDummy:
            if let leftEye = face.leftEye, let rightEye = face.rightEye {
                let eyeScaleY: Double
                switch phase {
                case .confirmation:
                    eyeScaleY = finalTier == 2 ? 0.28 : 0.34
                case .impact:
                    eyeScaleY = finalTier == 4 ? 0.18 : 0.24
                case .burst:
                    eyeScaleY = finalTier == 6 ? 0.10 : 0.14
                case .finisher:
                    eyeScaleY = 0.06
                }
                leftEye.node.runAction(faceSquintSequence(on: leftEye, scaleY: eyeScaleY), forKey: MotionKey.faceImpact.rawValue)
                rightEye.node.runAction(faceSquintSequence(on: rightEye, scaleY: eyeScaleY), forKey: MotionKey.faceImpact.rawValue)
            }
            if let mouth = face.mouth {
                let expand: SCNVector3
                let rotation: SCNVector3
                switch phase {
                case .confirmation:
                    expand = finalTier == 2 ? vec(0.14, 0.10, 0.10) : vec(0.10, 0.08, 0.08)
                    rotation = vec(0, 0, finalTier == 2 ? 0.14 : 0.08)
                case .impact:
                    expand = finalTier == 4 ? vec(0.24, 0.16, 0.16) : vec(0.20, 0.14, 0.14)
                    rotation = vec(0, 0, finalTier == 4 ? 0.28 : 0.22)
                case .burst:
                    expand = finalTier == 6 ? vec(0.34, 0.22, 0.22) : vec(0.28, 0.20, 0.20)
                    rotation = vec(0, 0, finalTier == 6 ? 0.42 : 0.36)
                case .finisher:
                    expand = vec(0.42, 0.28, 0.28)
                    rotation = vec(0, 0, 0.56)
                }
                mouth.node.runAction(facePulseSequence(on: mouth, scaleOffset: expand, rotationOffset: rotation), forKey: MotionKey.faceImpact.rawValue)
            }
            for (index, brow) in face.brows.enumerated() {
                let direction = index == 0 ? -1.0 : 1.0
                let browLift: Double
                switch phase {
                case .confirmation:
                    browLift = 0.14 * Double(finalTier)
                case .impact:
                    browLift = 0.22 * Double(finalTier)
                case .burst:
                    browLift = 0.28 * Double(finalTier)
                case .finisher:
                    browLift = 0.36 * Double(finalTier)
                }
                brow.node.runAction(faceTiltSequence(on: brow, rotationOffset: vec(0, 0, browLift * direction)), forKey: MotionKey.faceImpact.rawValue)
            }
        case .jellyCube:
            if let leftEye = face.leftEye, let rightEye = face.rightEye {
                let eyeScaleY: Double
                switch phase {
                case .confirmation:
                    eyeScaleY = finalTier == 2 ? 0.24 : 0.30
                case .impact:
                    eyeScaleY = finalTier == 4 ? 0.16 : 0.20
                case .burst:
                    eyeScaleY = finalTier == 6 ? 0.08 : 0.12
                case .finisher:
                    eyeScaleY = 0.04
                }
                leftEye.node.runAction(faceSquintSequence(on: leftEye, scaleY: eyeScaleY), forKey: MotionKey.faceImpact.rawValue)
                rightEye.node.runAction(faceSquintSequence(on: rightEye, scaleY: eyeScaleY), forKey: MotionKey.faceImpact.rawValue)
            }
            if let mouth = face.mouth {
                let mouthScale: SCNVector3
                let rotation: SCNVector3
                switch phase {
                case .confirmation:
                    mouthScale = finalTier == 2 ? vec(0.16, 0.10, 0.08) : vec(0.12, 0.08, 0.06)
                    rotation = vec(0, 0, finalTier == 2 ? 0.08 : 0.04)
                case .impact:
                    mouthScale = finalTier == 4 ? vec(0.24, 0.14, 0.10) : vec(0.20, 0.12, 0.10)
                    rotation = vec(0, 0, finalTier == 4 ? 0.14 : 0.10)
                case .burst:
                    mouthScale = finalTier == 6 ? vec(0.38, 0.22, 0.14) : vec(0.32, 0.18, 0.12)
                    rotation = vec(0, 0, finalTier == 6 ? 0.26 : 0.20)
                case .finisher:
                    mouthScale = vec(0.44, 0.24, 0.16)
                    rotation = vec(0, 0, 0.34)
                }
                mouth.node.runAction(facePulseSequence(on: mouth, scaleOffset: mouthScale, rotationOffset: rotation), forKey: MotionKey.faceImpact.rawValue)
            }
        case .orbBot:
            if let visor = face.mouth {
                let visorScale: SCNVector3
                let rotation: SCNVector3
                switch phase {
                case .confirmation:
                    visorScale = finalTier == 2 ? vec(0.12, -0.04, 0.04) : vec(0.08, -0.02, 0.02)
                    rotation = vec(0, 0, finalTier == 2 ? 0.08 : 0.04)
                case .impact:
                    visorScale = finalTier == 4 ? vec(0.18, -0.06, 0.06) : vec(0.14, -0.05, 0.05)
                    rotation = vec(0, 0, finalTier == 4 ? 0.14 : 0.10)
                case .burst:
                    visorScale = finalTier == 6 ? vec(0.30, -0.10, 0.10) : vec(0.24, -0.08, 0.08)
                    rotation = vec(0, 0, finalTier == 6 ? 0.24 : 0.18)
                case .finisher:
                    visorScale = vec(0.36, -0.12, 0.12)
                    rotation = vec(0, 0, 0.32)
                }
                visor.node.runAction(facePulseSequence(on: visor, scaleOffset: visorScale, rotationOffset: rotation), forKey: MotionKey.faceImpact.rawValue)
            }
            if let indicator = face.indicator {
                let bounce: SCNVector3
                switch phase {
                case .confirmation:
                    bounce = finalTier == 2 ? vec(0, 0.05, 0) : vec(0, 0.03, 0)
                case .impact:
                    bounce = finalTier == 4 ? vec(0, 0.08, 0) : vec(0, 0.06, 0)
                case .burst:
                    bounce = finalTier == 6 ? vec(0, 0.12, 0) : vec(0, 0.10, 0)
                case .finisher:
                    bounce = vec(0, 0.16, 0)
                }
                indicator.node.runAction(faceLiftSequence(on: indicator, positionOffset: bounce, scaleOffset: vec(0.16, 0.16, 0.16)), forKey: MotionKey.faceImpact.rawValue)
            }
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(Int((profile.totalDuration + 0.08) * 1000)))
            guard let self, self.rig?.root.node === rig.root.node else { return }
            self.startFaceIdle(for: rig)
        }
    }

    private func sequence(
        on rigNode: RigNode,
        anticipationPosition: SCNVector3? = nil,
        anticipationRotation: SCNVector3? = nil,
        anticipationScale: SCNVector3? = nil,
        hitPosition: SCNVector3? = nil,
        hitRotation: SCNVector3? = nil,
        hitScale: SCNVector3? = nil,
        reboundPosition: SCNVector3? = nil,
        reboundRotation: SCNVector3? = nil,
        reboundScale: SCNVector3? = nil,
        profile: MotionProfile
    ) -> SCNAction {
        var actions: [SCNAction] = []

        if anticipationPosition != nil || anticipationRotation != nil || anticipationScale != nil {
            actions.append(poseAction(
                on: rigNode,
                position: anticipationPosition,
                rotation: anticipationRotation,
                scale: anticipationScale,
                duration: profile.anticipationDuration,
                timing: .easeIn
            ))
        }

        actions.append(poseAction(
            on: rigNode,
            position: hitPosition,
            rotation: hitRotation,
            scale: hitScale,
            duration: profile.hitDuration,
            timing: .easeOut
        ))

        actions.append(poseAction(
            on: rigNode,
            position: reboundPosition,
            rotation: reboundRotation,
            scale: reboundScale,
            duration: profile.reboundDuration,
            timing: .easeInEaseOut
        ))

        actions.append(poseAction(
            on: rigNode,
            position: rigNode.baseline.position,
            rotation: rigNode.baseline.rotation,
            scale: rigNode.baseline.scale,
            duration: profile.settleDuration,
            timing: .easeInEaseOut
        ))

        return .sequence(actions)
    }

    private func poseAction(
        on rigNode: RigNode,
        position: SCNVector3? = nil,
        rotation: SCNVector3? = nil,
        scale: SCNVector3? = nil,
        duration: TimeInterval,
        timing: Timing
    ) -> SCNAction {
        let targetPosition = position ?? rigNode.node.position
        let targetRotation = rotation ?? rigNode.node.eulerAngles
        let targetScale = scale ?? rigNode.node.scale
        var startPosition: SCNVector3?
        var startRotation: SCNVector3?
        var startScale: SCNVector3?

        return .customAction(duration: duration) { node, elapsed in
            if startPosition == nil {
                startPosition = rigNode.node.presentation.position
                startRotation = rigNode.node.presentation.eulerAngles
                startScale = rigNode.node.presentation.scale
            }

            let progress = min(max(Double(elapsed) / duration, 0), 1)
            let t = self.ease(progress, timing: timing)

            node.position = startPosition!.interpolated(to: targetPosition, progress: t)
            node.eulerAngles = startRotation!.interpolated(to: targetRotation, progress: t)
            node.scale = startScale!.interpolated(to: targetScale, progress: t)
        }
    }

    private func motionProfile(for finalTier: Int, choice: CharacterChoice) -> MotionProfile {
        let characterScale: Double
        let squashBias: Double
        let headBias: Double
        let phase = HitClassifier.phase(forFinalTier: finalTier)

        switch choice {
        case .trainingDummy:
            characterScale = 1.0
            squashBias = 1.0
            headBias = 1.0
        case .jellyCube:
            characterScale = 1.12
            squashBias = 1.55
            headBias = 0.72
        case .orbBot:
            characterScale = 0.92
            squashBias = 0.84
            headBias = 1.18
        }

        let intensity: Double
        let burstLevel: Int
        let anticipationDuration: Double
        let hitDuration: Double
        let reboundDuration: Double
        let settleDuration: Double
        let rootPower: Double
        let squashPower: Double
        let headPower: Double
        let burstDuration: Double

        switch phase {
        case .confirmation:
            intensity = 0.70 + Double(finalTier) * 0.16
            burstLevel = 0
            anticipationDuration = 0.03
            hitDuration = 0.05
            reboundDuration = 0.07
            settleDuration = 0.14
            rootPower = 0.58
            squashPower = 0.60
            headPower = 0.62
            burstDuration = 0
        case .impact:
            intensity = 1.18 + Double(finalTier - 3) * 0.22
            burstLevel = 0
            anticipationDuration = 0.05
            hitDuration = 0.07
            reboundDuration = 0.10
            settleDuration = 0.18
            rootPower = 0.96
            squashPower = 1.00
            headPower = 1.02
            burstDuration = 0
        case .burst:
            intensity = 2.06 + Double(finalTier - 5) * 0.34
            burstLevel = 1
            anticipationDuration = 0.06
            hitDuration = 0.085
            reboundDuration = 0.12
            settleDuration = 0.24
            rootPower = 1.24
            squashPower = 1.34
            headPower = 1.26
            burstDuration = 0.14
        case .finisher:
            intensity = 3.30
            burstLevel = 2
            anticipationDuration = 0.08
            hitDuration = 0.10
            reboundDuration = 0.15
            settleDuration = 0.30
            rootPower = 1.52
            squashPower = 1.62
            headPower = 1.50
            burstDuration = 0.20
        }

        return MotionProfile(
            anticipationDuration: anticipationDuration,
            hitDuration: hitDuration,
            reboundDuration: reboundDuration,
            settleDuration: settleDuration,
            anticipationOffset: vec(-0.04 * intensity * characterScale * rootPower, -0.02 * intensity * rootPower, 0),
            anticipationRotation: vec(0, 0, -0.04 * intensity * characterScale * rootPower),
            anticipationScale: vec(0.02 * intensity * squashBias * squashPower, -0.04 * intensity * squashBias * squashPower, 0.02 * intensity * squashBias * squashPower),
            rootOffset: vec(0.09 * intensity * characterScale * rootPower, 0.02 * intensity * rootPower, 0),
            rootRotation: vec(-0.03 * intensity * rootPower, 0, 0.10 * intensity * characterScale * rootPower),
            rootScaleOffset: vec(-0.03 * intensity * squashBias * squashPower, 0.05 * intensity * squashBias * squashPower, -0.02 * intensity * squashBias * squashPower),
            torsoRotation: vec(-0.08 * intensity * rootPower, 0, 0.06 * intensity * rootPower),
            torsoScaleOffset: vec(0.04 * intensity * squashBias * squashPower, -0.05 * intensity * squashBias * squashPower, 0.02 * intensity * rootPower),
            headOffset: vec(0.02 * intensity * headBias * headPower, 0.03 * intensity * headBias * headPower, 0),
            headRotation: vec(-0.11 * intensity * headBias * headPower, 0, 0.16 * intensity * headBias * headPower),
            leftArmRotation: vec(0, 0, -0.22 * intensity * characterScale * rootPower),
            rightArmRotation: vec(0, 0, 0.22 * intensity * characterScale * rootPower),
            leftLegRotation: vec(0, 0, -0.06 * intensity * characterScale * rootPower),
            rightLegRotation: vec(0, 0, 0.06 * intensity * characterScale * rootPower),
            extraOffset: vec(0, 0.02 * intensity * headBias * headPower, 0),
            extraRotation: vec(0, 0, 0.10 * intensity * headBias * headPower),
            burstLevel: burstLevel,
            totalDuration: anticipationDuration + hitDuration + reboundDuration + settleDuration + burstDuration
        )
    }

    private func addFinalBurstMotion(to rig: CharacterRig, profile: MotionProfile) {
        let multiplier = Double(profile.burstLevel)
        let rootSwing = 0.16 + multiplier * 0.06
        let headWhip = 0.18 + multiplier * 0.08

        let spiral = SCNAction.sequence([
            poseAction(
                on: rig.root,
                rotation: rig.root.baseline.rotation + vec(-0.03 * multiplier, 0, rootSwing),
                duration: 0.08,
                timing: .easeOut
            ),
            poseAction(
                on: rig.root,
                rotation: rig.root.baseline.rotation - vec(0.02 * multiplier, 0, 0.10 + multiplier * 0.05),
                duration: 0.08,
                timing: .easeInEaseOut
            ),
            poseAction(
                on: rig.root,
                rotation: rig.root.baseline.rotation,
                duration: 0.10,
                timing: .easeInEaseOut
            ),
        ])
        rig.root.node.runAction(spiral, forKey: MotionKey.combo.rawValue)

        let headSnap = SCNAction.sequence([
            poseAction(
                on: rig.head,
                rotation: rig.head.baseline.rotation + vec(-headWhip, 0, 0.20 + multiplier * 0.08),
                duration: 0.06,
                timing: .easeOut
            ),
            poseAction(
                on: rig.head,
                rotation: rig.head.baseline.rotation - vec(-0.10 - multiplier * 0.04, 0, 0.14 + multiplier * 0.06),
                duration: 0.06,
                timing: .easeInEaseOut
            ),
            poseAction(
                on: rig.head,
                rotation: rig.head.baseline.rotation,
                duration: 0.10,
                timing: .easeInEaseOut
            ),
        ])
        rig.head.node.runAction(headSnap, forKey: MotionKey.combo.rawValue)

        for arm in [rig.leftArm, rig.rightArm] {
            let whip = SCNAction.sequence([
                poseAction(
                    on: arm,
                    rotation: arm.baseline.rotation + profile.extraRotation * (1.8 + multiplier * 0.45),
                    duration: 0.06,
                    timing: .easeOut
                ),
                poseAction(
                    on: arm,
                    rotation: arm.baseline.rotation - profile.extraRotation * (0.8 + multiplier * 0.25),
                    duration: 0.08,
                    timing: .easeInEaseOut
                ),
                poseAction(
                    on: arm,
                    rotation: arm.baseline.rotation,
                    duration: 0.10,
                    timing: .easeInEaseOut
                ),
            ])
            arm.node.runAction(whip, forKey: MotionKey.combo.rawValue)
        }
    }

    private func idleBodyAction(for choice: CharacterChoice) -> SCNAction {
        let height: Double
        let sway: Double

        switch choice {
        case .trainingDummy:
            height = 0.03
            sway = 0.025
        case .jellyCube:
            height = 0.05
            sway = 0.04
        case .orbBot:
            height = 0.025
            sway = 0.018
        }

        let bob = SCNAction.group([
            .moveBy(x: 0, y: height, z: 0, duration: 1.0),
            .rotateBy(x: 0, y: 0, z: sway, duration: 1.0),
        ])
        bob.timingMode = .easeInEaseOut

        let drop = SCNAction.group([
            .moveBy(x: 0, y: -height, z: 0, duration: 1.0),
            .rotateBy(x: 0, y: 0, z: -sway, duration: 1.0),
        ])
        drop.timingMode = .easeInEaseOut
        return .repeatForever(.sequence([bob, drop]))
    }

    private func idleTorsoAction(for choice: CharacterChoice) -> SCNAction {
        let twist: Double = choice == .jellyCube ? 0.05 : 0.03
        let inhale = SCNAction.group([
            .rotateBy(x: -0.03, y: 0, z: -twist, duration: 1.2),
            scaleAction(by: vec(0.02, 0.03, 0.02), duration: 1.2),
        ])
        inhale.timingMode = .easeInEaseOut

        let exhale = SCNAction.group([
            .rotateBy(x: 0.03, y: 0, z: twist, duration: 1.2),
            scaleAction(by: vec(-0.02, -0.03, -0.02), duration: 1.2),
        ])
        exhale.timingMode = .easeInEaseOut
        return .repeatForever(.sequence([inhale, exhale]))
    }

    private func idleHeadAction(for choice: CharacterChoice) -> SCNAction {
        let amplitude: Double = choice == .orbBot ? 0.05 : 0.08
        let forward = SCNAction.rotateBy(x: -0.02, y: 0, z: amplitude, duration: 0.8)
        forward.timingMode = .easeInEaseOut
        let back = SCNAction.rotateBy(x: 0.02, y: 0, z: -amplitude, duration: 0.8)
        back.timingMode = .easeInEaseOut
        return .repeatForever(.sequence([forward, back]))
    }

    private func idleArmAction(for choice: CharacterChoice, direction: Double) -> SCNAction {
        let swing: Double
        switch choice {
        case .trainingDummy:
            swing = 0.08
        case .jellyCube:
            swing = 0.14
        case .orbBot:
            swing = 0.05
        }

        let out = SCNAction.rotateBy(x: 0, y: 0, z: swing * direction, duration: 0.9)
        out.timingMode = .easeInEaseOut
        let back = SCNAction.rotateBy(x: 0, y: 0, z: -swing * direction, duration: 0.9)
        back.timingMode = .easeInEaseOut
        return .repeatForever(.sequence([out, back]))
    }

    private func idleLegAction(for choice: CharacterChoice, direction: Double) -> SCNAction {
        let kick = choice == .jellyCube ? 0.05 : 0.03
        let sway = SCNAction.rotateBy(x: 0, y: 0, z: kick * direction, duration: 1.1)
        sway.timingMode = .easeInEaseOut
        let settle = SCNAction.rotateBy(x: 0, y: 0, z: -kick * direction, duration: 1.1)
        settle.timingMode = .easeInEaseOut
        return .repeatForever(.sequence([sway, settle]))
    }

    private func idleExtraAction(for choice: CharacterChoice) -> SCNAction {
        let pulse = choice == .orbBot ? 0.03 : 0.05
        let out = scaleAction(by: vec(pulse, pulse, pulse), duration: 0.75)
        let back = scaleAction(by: vec(-pulse, -pulse, -pulse), duration: 0.75)
        return .repeatForever(.sequence([out, back]))
    }

    private func flashMaterials(for finalTier: Int) {
        let phase = HitClassifier.phase(forFinalTier: finalTier)
        let emission: NSColor
        switch phase {
        case .finisher:
            emission = NSColor(calibratedRed: 1.0, green: 0.32, blue: 0.16, alpha: 0.96)
        case .burst:
            emission = finalTier == 6
                ? NSColor(calibratedRed: 1.0, green: 0.45, blue: 0.16, alpha: 0.90)
                : NSColor(calibratedRed: 1.0, green: 0.62, blue: 0.22, alpha: 0.84)
        case .impact:
            emission = finalTier == 4
                ? NSColor(calibratedRed: 1.0, green: 0.76, blue: 0.28, alpha: 0.74)
                : NSColor(calibratedRed: 0.98, green: 0.86, blue: 0.40, alpha: 0.60)
        case .confirmation:
            emission = NSColor(calibratedRed: 0.52, green: 0.90, blue: 1.0, alpha: 0.38)
        }
        for material in highlightMaterials {
            material.emission.contents = emission
        }

        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(phase == .finisher ? 190 : phase == .burst ? 165 : phase == .impact ? 145 : 110))
            self?.highlightMaterials.forEach { $0.emission.contents = NSColor.black }
        }
    }

    private func spawnBurst(on anchor: SCNNode, for finalTier: Int) {
        let phase = HitClassifier.phase(forFinalTier: finalTier)
        let primary = SCNParticleSystem()
        primary.birthRate = CGFloat(
            phase == .finisher ? 900 :
            phase == .burst ? 660 + finalTier * 40 :
            phase == .impact ? 420 + finalTier * 35 :
            180 + finalTier * 30
        )
        primary.emissionDuration = phase == .finisher ? 0.12 : phase == .burst ? 0.09 : phase == .impact ? 0.07 : 0.04
        primary.loops = false
        primary.particleLifeSpan = phase == .finisher ? 0.70 : phase == .burst ? 0.52 : phase == .impact ? 0.42 : 0.28
        primary.particleLifeSpanVariation = 0.10
        primary.spreadingAngle = phase == .finisher ? 110 : phase == .burst ? 82 : phase == .impact ? 62 : 40
        primary.emitterShape = SCNSphere(radius: 0.08)
        primary.particleColor = phase == .finisher
            ? NSColor(calibratedRed: 1, green: 0.32, blue: 0.16, alpha: 1)
            : phase == .burst
            ? NSColor(calibratedRed: 1, green: 0.58, blue: 0.20, alpha: 1)
            : phase == .impact
            ? NSColor(calibratedRed: 1, green: 0.84, blue: 0.30, alpha: 1)
            : NSColor(calibratedRed: 0.74, green: 0.92, blue: 1.0, alpha: 1)
        primary.particleSize = CGFloat(phase == .finisher ? 0.048 : phase == .burst ? 0.034 : phase == .impact ? 0.026 : 0.018)
        primary.particleVelocity = CGFloat(phase == .finisher ? 5.4 : phase == .burst ? 4.1 : phase == .impact ? 2.8 : 1.8)
        primary.blendMode = .additive
        anchor.addParticleSystem(primary)

        let cleanupDelay = phase == .finisher ? 1_100 : phase == .burst ? 920 : phase == .impact ? 760 : 520

        if phase == .impact || phase == .burst || phase == .finisher {
            let secondary = SCNParticleSystem()
            secondary.birthRate = CGFloat(phase == .finisher ? 520 : phase == .burst ? 380 : 220)
            secondary.emissionDuration = phase == .finisher ? 0.14 : phase == .burst ? 0.11 : 0.08
            secondary.loops = false
            secondary.particleLifeSpan = phase == .finisher ? 0.86 : phase == .burst ? 0.68 : 0.42
            secondary.particleLifeSpanVariation = 0.14
            secondary.spreadingAngle = phase == .impact ? 18 : 24
            secondary.particleColor = phase == .impact
                ? NSColor(calibratedRed: 1.0, green: 0.96, blue: 0.78, alpha: 1)
                : NSColor(calibratedRed: 1.0, green: 0.92, blue: 0.66, alpha: 1)
            secondary.particleSize = CGFloat(phase == .finisher ? 0.026 : phase == .burst ? 0.018 : 0.012)
            secondary.particleVelocity = CGFloat(phase == .finisher ? 3.8 : phase == .burst ? 2.8 : 1.8)
            secondary.blendMode = .screen
            anchor.addParticleSystem(secondary)

            Task { @MainActor [weak anchor] in
                try? await Task.sleep(for: .milliseconds(cleanupDelay))
                anchor?.removeParticleSystem(secondary)
            }
        }

        if phase == .finisher {
            let tertiary = SCNParticleSystem()
            tertiary.birthRate = 180
            tertiary.emissionDuration = 0.18
            tertiary.loops = false
            tertiary.particleLifeSpan = 0.92
            tertiary.particleLifeSpanVariation = 0.18
            tertiary.spreadingAngle = 12
            tertiary.particleColor = NSColor(calibratedRed: 1.0, green: 1.0, blue: 0.92, alpha: 1)
            tertiary.particleSize = 0.010
            tertiary.particleVelocity = 2.4
            tertiary.blendMode = .additive
            anchor.addParticleSystem(tertiary)

            Task { @MainActor [weak anchor] in
                try? await Task.sleep(for: .milliseconds(cleanupDelay + 120))
                anchor?.removeParticleSystem(tertiary)
            }
        }

        Task { @MainActor [weak anchor] in
            try? await Task.sleep(for: .milliseconds(cleanupDelay))
            anchor?.removeParticleSystem(primary)
        }
    }

    private func animateCamera(for finalTier: Int) {
        let phase = HitClassifier.phase(forFinalTier: finalTier)
        let pushBack: Double
        let kickDuration: Double
        let reboundDuration: Double

        switch phase {
        case .confirmation:
            pushBack = 0.012 * Double(finalTier)
            kickDuration = 0.05
            reboundDuration = 0.07
        case .impact:
            pushBack = 0.022 * Double(finalTier)
            kickDuration = 0.05
            reboundDuration = 0.08
        case .burst:
            pushBack = 0.032 * Double(finalTier)
            kickDuration = 0.045
            reboundDuration = 0.10
        case .finisher:
            pushBack = 0.048 * Double(finalTier)
            kickDuration = 0.040
            reboundDuration = 0.11
        }

        cameraNode.removeAction(forKey: MotionKey.camera.rawValue)

        let kick = SCNAction.group([
            .moveBy(x: 0, y: 0.010 * Double(finalTier), z: pushBack, duration: kickDuration),
            .rotateBy(x: -0.012 * Double(finalTier), y: 0, z: 0.016 * Double(finalTier), duration: kickDuration),
        ])
        kick.timingMode = .easeOut

        let rebound = SCNAction.group([
            .moveBy(x: 0, y: -0.006 * Double(finalTier), z: -pushBack * 0.45, duration: reboundDuration),
            .rotateBy(x: 0.006 * Double(finalTier), y: 0, z: -0.010 * Double(finalTier), duration: reboundDuration),
        ])
        rebound.timingMode = .easeInEaseOut

        let finisherSkew = phase == .finisher
            ? SCNAction.group([
                .moveBy(x: 0.10, y: -0.01, z: 0, duration: 0.05),
                .rotateBy(x: 0, y: 0.012, z: -0.020, duration: 0.05),
            ])
            : .wait(duration: 0)

        let settle = SCNAction.group([
            .move(to: vec(0, 0.55, 5.6), duration: 0.16),
            .rotateTo(x: 0, y: 0, z: 0, duration: 0.16, usesShortestUnitArc: true),
        ])
        settle.timingMode = .easeInEaseOut

        cameraNode.runAction(.sequence([kick, rebound, finisherSkew, settle]), forKey: MotionKey.camera.rawValue)
    }

    private func capture(_ node: SCNNode) -> RigNode {
        RigNode(node: node, baseline: NodePose(position: node.position, rotation: node.eulerAngles, scale: node.scale))
    }

    private func limb(radius: CGFloat, height: CGFloat, material: SCNMaterial, centerY: Double) -> SCNNode {
        let geometry = SCNCylinder(radius: radius, height: height)
        geometry.firstMaterial = material
        let node = SCNNode(geometry: geometry)
        node.position = vec(0, centerY, 0)
        return node
    }

    private func softTentacle(material: SCNMaterial, direction: Double) -> SCNNode {
        let pivot = SCNNode()
        pivot.eulerAngles = vec(0, 0, direction < 0 ? -.pi / 8 : .pi / 8)

        let tentacle = SCNCapsule(capRadius: 0.09, height: 0.72)
        tentacle.firstMaterial = material
        let node = SCNNode(geometry: tentacle)
        node.position = vec(direction * 0.10, -0.24, 0)
        pivot.addChildNode(node)
        return pivot
    }

    private func stubLeg(material: SCNMaterial) -> SCNNode {
        let leg = SCNCapsule(capRadius: 0.11, height: 0.46)
        leg.firstMaterial = material
        let node = SCNNode(geometry: leg)
        node.position = vec(0, -0.18, 0)
        return node
    }

    private func robotArm(material: SCNMaterial, accent: SCNMaterial, direction: Double) -> SCNNode {
        let root = SCNNode()

        let upper = SCNCapsule(capRadius: 0.08, height: 0.48)
        upper.firstMaterial = material
        let upperNode = SCNNode(geometry: upper)
        upperNode.position = vec(direction * 0.08, -0.20, 0)
        root.addChildNode(upperNode)

        let hand = SCNSphere(radius: 0.11)
        hand.firstMaterial = accent
        let handNode = SCNNode(geometry: hand)
        handNode.position = vec(direction * 0.12, -0.44, 0)
        root.addChildNode(handNode)
        return root
    }

    private func robotLeg(material: SCNMaterial, accent: SCNMaterial) -> SCNNode {
        let root = SCNNode()

        let strut = SCNCylinder(radius: 0.08, height: 0.56)
        strut.firstMaterial = material
        let strutNode = SCNNode(geometry: strut)
        strutNode.position = vec(0, -0.22, 0)
        root.addChildNode(strutNode)

        let wheel = SCNTorus(ringRadius: 0.16, pipeRadius: 0.05)
        wheel.firstMaterial = accent
        let wheelNode = SCNNode(geometry: wheel)
        wheelNode.position = vec(0, -0.52, 0)
        root.addChildNode(wheelNode)
        return root
    }

    private func trainingDummyFace(on headPivot: SCNNode, primary: SCNMaterial) -> FaceRig {
        let leftEyeNode = faceDot(material: primary, radius: 0.045, position: vec(-0.12, 0.03, 0.31))
        let rightEyeNode = faceDot(material: primary, radius: 0.045, position: vec(0.12, 0.03, 0.31))
        let mouthNode = faceBar(material: primary, width: 0.16, height: 0.05, position: vec(0, -0.14, 0.31))
        let leftBrowNode = faceBar(material: primary, width: 0.12, height: 0.03, position: vec(-0.12, 0.15, 0.30))
        leftBrowNode.eulerAngles = vec(0, 0, -0.18)
        let rightBrowNode = faceBar(material: primary, width: 0.12, height: 0.03, position: vec(0.12, 0.15, 0.30))
        rightBrowNode.eulerAngles = vec(0, 0, 0.18)

        [leftEyeNode, rightEyeNode, mouthNode, leftBrowNode, rightBrowNode].forEach(headPivot.addChildNode)

        return FaceRig(
            leftEye: capture(leftEyeNode),
            rightEye: capture(rightEyeNode),
            mouth: capture(mouthNode),
            brows: [capture(leftBrowNode), capture(rightBrowNode)],
            indicator: nil,
            primaryMaterial: primary,
            accentMaterial: nil
        )
    }

    private func jellyFace(leftEye: SCNNode, rightEye: SCNNode, mouth: SCNNode, accent: SCNMaterial, primary: SCNMaterial) -> FaceRig {
        FaceRig(
            leftEye: capture(leftEye),
            rightEye: capture(rightEye),
            mouth: capture(mouth),
            brows: [],
            indicator: nil,
            primaryMaterial: primary,
            accentMaterial: accent
        )
    }

    private func orbBotFace(visor: SCNNode, indicator: SCNNode, primary: SCNMaterial, accent: SCNMaterial) -> FaceRig {
        FaceRig(
            leftEye: nil,
            rightEye: nil,
            mouth: capture(visor),
            brows: [],
            indicator: capture(indicator),
            primaryMaterial: primary,
            accentMaterial: accent
        )
    }

    private func faceDot(material: SCNMaterial, radius: CGFloat, position: SCNVector3) -> SCNNode {
        let geometry = SCNSphere(radius: radius)
        geometry.firstMaterial = material
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }

    private func faceBar(material: SCNMaterial, width: CGFloat, height: CGFloat, position: SCNVector3) -> SCNNode {
        let geometry = SCNBox(width: width, height: height, length: 0.02, chamferRadius: min(width, height) * 0.25)
        geometry.firstMaterial = material
        let node = SCNNode(geometry: geometry)
        node.position = position
        return node
    }

    private func normalizeImportedModel(_ node: SCNNode) {
        let (minBounds, maxBounds) = node.boundingBox
        let size = maxBounds - minBounds
        let center = (minBounds + maxBounds) * 0.5
        let longestSide = max(size.x, max(size.y, size.z))
        let scale = longestSide > 0 ? 1.8 / Double(longestSide) : 1.0

        node.position = vec(-Double(center.x), -Double(minBounds.y), -Double(center.z))
        node.scale = vec(scale, scale, scale)
    }

    private func applyCustomModelCalibration(_ calibration: CustomModelCalibration, to rigNode: RigNode) {
        let base = rigNode.baseline
        let scale = max(calibration.scale, 0.05)
        let radians = Double.pi / 180.0

        rigNode.node.position = base.position + vec(
            calibration.offsetX,
            calibration.offsetY,
            calibration.offsetZ
        )
        rigNode.node.eulerAngles = base.rotation + vec(
            calibration.rotationXDegrees * radians,
            calibration.rotationYDegrees * radians,
            calibration.rotationZDegrees * radians
        )
        rigNode.node.scale = vec(
            Double(base.scale.x) * scale,
            Double(base.scale.y) * scale,
            Double(base.scale.z) * scale
        )
    }

    private func collectMaterials(from root: SCNNode) -> [SCNMaterial] {
        var collected: [SCNMaterial] = []
        root.enumerateHierarchy { node, _ in
            guard let materials = node.geometry?.materials else { return }
            collected.append(contentsOf: materials)
        }
        return collected.isEmpty ? [makeMaterial(diffuse: .white)] : collected
    }

    private func scaleAction(by offset: SCNVector3, duration: TimeInterval) -> SCNAction {
        var startScale: SCNVector3?
        return .customAction(duration: duration) { node, elapsed in
            if startScale == nil {
                startScale = node.presentation.scale
            }
            let start = startScale!
            let target = start + offset
            let progress = min(max(Double(elapsed) / duration, 0), 1)
            node.scale = start.interpolated(to: target, progress: CGFloat(progress))
        }
    }

    private func blinkAction(scaleY: Double, duration: TimeInterval) -> SCNAction {
        var baseline: SCNVector3?
        let close = SCNAction.customAction(duration: duration) { node, elapsed in
            if baseline == nil {
                baseline = node.presentation.scale
            }
            let start = baseline!
            let target = vec(Double(start.x), Double(start.y) * scaleY, Double(start.z))
            let progress = CGFloat(min(max(Double(elapsed) / duration, 0), 1))
            node.scale = start.interpolated(to: target, progress: progress)
        }
        close.timingMode = SCNActionTimingMode.easeInEaseOut

        let open = SCNAction.customAction(duration: duration) { node, elapsed in
            let start = node.presentation.scale
            let target = baseline ?? vec(Double(start.x), Double(start.y), Double(start.z))
            let progress = CGFloat(min(max(Double(elapsed) / duration, 0), 1))
            node.scale = start.interpolated(to: target, progress: progress)
        }
        open.timingMode = SCNActionTimingMode.easeInEaseOut
        let wait = SCNAction.wait(duration: 2.6)
        return .repeatForever(.sequence([wait, close, open]))
    }

    private func faceSquintSequence(on node: RigNode, scaleY: Double) -> SCNAction {
        .sequence([
            poseAction(on: node, scale: vec(1.10, scaleY, 1.0), duration: 0.06, timing: .easeOut),
            poseAction(on: node, scale: node.baseline.scale, duration: 0.16, timing: .easeInEaseOut),
        ])
    }

    private func facePulseSequence(on node: RigNode, scaleOffset: SCNVector3, rotationOffset: SCNVector3) -> SCNAction {
        .sequence([
            poseAction(
                on: node,
                rotation: node.baseline.rotation + rotationOffset,
                scale: node.baseline.scale + scaleOffset,
                duration: 0.08,
                timing: .easeOut
            ),
            poseAction(
                on: node,
                rotation: node.baseline.rotation,
                scale: node.baseline.scale,
                duration: 0.18,
                timing: .easeInEaseOut
            ),
        ])
    }

    private func faceTiltSequence(on node: RigNode, rotationOffset: SCNVector3) -> SCNAction {
        .sequence([
            poseAction(on: node, rotation: node.baseline.rotation + rotationOffset, duration: 0.08, timing: .easeOut),
            poseAction(on: node, rotation: node.baseline.rotation, duration: 0.18, timing: .easeInEaseOut),
        ])
    }

    private func faceLiftSequence(on node: RigNode, positionOffset: SCNVector3, scaleOffset: SCNVector3) -> SCNAction {
        .sequence([
            poseAction(
                on: node,
                position: node.baseline.position + positionOffset,
                scale: node.baseline.scale + scaleOffset,
                duration: 0.08,
                timing: .easeOut
            ),
            poseAction(
                on: node,
                position: node.baseline.position,
                scale: node.baseline.scale,
                duration: 0.18,
                timing: .easeInEaseOut
            ),
        ])
    }

    private func expressionColor(for finalTier: Int, choice: CharacterChoice) -> NSColor {
        switch choice {
        case .trainingDummy:
            switch finalTier {
            case 6...:
                return NSColor(calibratedRed: 0.62, green: 0.08, blue: 0.06, alpha: 1)
            case 4...5:
                return NSColor(calibratedRed: 0.44, green: 0.10, blue: 0.08, alpha: 1)
            default:
                return NSColor(calibratedRed: 0.20, green: 0.06, blue: 0.04, alpha: 1)
            }
        case .jellyCube:
            switch finalTier {
            case 6...:
                return NSColor(calibratedRed: 1.0, green: 0.34, blue: 0.44, alpha: 1)
            case 4...5:
                return NSColor(calibratedRed: 0.98, green: 0.45, blue: 0.54, alpha: 1)
            default:
                return NSColor(calibratedRed: 0.42, green: 0.16, blue: 0.18, alpha: 1)
            }
        case .orbBot:
            switch finalTier {
            case 6...:
                return NSColor(calibratedRed: 1.0, green: 0.30, blue: 0.14, alpha: 1)
            case 4...5:
                return NSColor(calibratedRed: 1.0, green: 0.42, blue: 0.18, alpha: 1)
            default:
                return NSColor(calibratedRed: 0.28, green: 0.48, blue: 0.92, alpha: 1)
            }
        }
    }

    private func makeMaterial(diffuse: NSColor, emission: NSColor = .black) -> SCNMaterial {
        let material = SCNMaterial()
        material.diffuse.contents = diffuse
        material.emission.contents = emission
        material.lightingModel = .physicallyBased
        material.metalness.contents = 0.08
        material.roughness.contents = 0.55
        return material
    }

    private func ease(_ progress: Double, timing: Timing) -> CGFloat {
        switch timing {
        case .linear:
            return CGFloat(progress)
        case .easeIn:
            return CGFloat(progress * progress)
        case .easeOut:
            let inverted = 1 - progress
            return CGFloat(1 - inverted * inverted)
        case .easeInEaseOut:
            if progress < 0.5 {
                return CGFloat(2 * progress * progress)
            }
            let adjusted = -2 * progress + 2
            return CGFloat(1 - adjusted * adjusted / 2)
        }
    }
}

private enum MotionKey: String {
    case idle
    case impact
    case combo
    case camera
    case faceIdle
    case faceImpact
}

private enum Timing {
    case linear
    case easeIn
    case easeOut
    case easeInEaseOut
}

private struct MotionProfile {
    let anticipationDuration: TimeInterval
    let hitDuration: TimeInterval
    let reboundDuration: TimeInterval
    let settleDuration: TimeInterval
    let anticipationOffset: SCNVector3
    let anticipationRotation: SCNVector3
    let anticipationScale: SCNVector3
    let rootOffset: SCNVector3
    let rootRotation: SCNVector3
    let rootScaleOffset: SCNVector3
    let torsoRotation: SCNVector3
    let torsoScaleOffset: SCNVector3
    let headOffset: SCNVector3
    let headRotation: SCNVector3
    let leftArmRotation: SCNVector3
    let rightArmRotation: SCNVector3
    let leftLegRotation: SCNVector3
    let rightLegRotation: SCNVector3
    let extraOffset: SCNVector3
    let extraRotation: SCNVector3
    let burstLevel: Int
    let totalDuration: TimeInterval
}

private struct CharacterRig {
    let choice: CharacterChoice
    let root: RigNode
    let torso: RigNode
    let head: RigNode
    let leftArm: RigNode
    let rightArm: RigNode
    let leftLeg: RigNode
    let rightLeg: RigNode
    let customModelRoot: RigNode?
    let extras: [RigNode]
    let face: FaceRig?
    let impactAnchor: SCNNode
    let materials: [SCNMaterial]

    var allNodes: [RigNode] {
        [root, torso, head, leftArm, rightArm, leftLeg, rightLeg] + extras + (face?.allNodes ?? [])
    }
}

private struct FaceRig {
    let leftEye: RigNode?
    let rightEye: RigNode?
    let mouth: RigNode?
    let brows: [RigNode]
    let indicator: RigNode?
    let primaryMaterial: SCNMaterial?
    let accentMaterial: SCNMaterial?

    var allNodes: [RigNode] {
        [leftEye, rightEye, mouth, indicator].compactMap { $0 } + brows
    }
}

private struct RigNode {
    let node: SCNNode
    let baseline: NodePose
}

private struct NodePose {
    let position: SCNVector3
    let rotation: SCNVector3
    let scale: SCNVector3
}

private func vec(_ x: Double, _ y: Double, _ z: Double) -> SCNVector3 {
    SCNVector3(x: CGFloat(x), y: CGFloat(y), z: CGFloat(z))
}

private extension SCNVector3 {
    static func + (lhs: SCNVector3, rhs: SCNVector3) -> SCNVector3 {
        SCNVector3(x: lhs.x + rhs.x, y: lhs.y + rhs.y, z: lhs.z + rhs.z)
    }

    static func - (lhs: SCNVector3, rhs: SCNVector3) -> SCNVector3 {
        SCNVector3(x: lhs.x - rhs.x, y: lhs.y - rhs.y, z: lhs.z - rhs.z)
    }

    static func * (lhs: SCNVector3, rhs: Double) -> SCNVector3 {
        SCNVector3(x: lhs.x * CGFloat(rhs), y: lhs.y * CGFloat(rhs), z: lhs.z * CGFloat(rhs))
    }

    func interpolated(to target: SCNVector3, progress: CGFloat) -> SCNVector3 {
        SCNVector3(
            x: x + (target.x - x) * progress,
            y: y + (target.y - y) * progress,
            z: z + (target.z - z) * progress
        )
    }
}

private extension SCNAction {
    func reversedRepeat() -> SCNAction {
        .repeatForever(.sequence([self, self.reversed()]))
    }
}
