//
//  CameraView.swift
//  DustBot
//

import RealityKit
import SwiftUI
import UIKit

/// The Camera view: the home in 3D from the robot, low on the floor, drawn
/// from the same `HomeWorld` the Map view reads. The camera moves with the
/// robot every frame and swings after its heading rather than cutting, and
/// crumbs the robot catches slide down into it and shrink away. A sticky spill
/// lies on the floor as a glossy puddle, and prints appear behind the robot as
/// its wheels lay them. A robot with a mop leaves a glossy wet stripe that
/// dries away behind it. Once the last
/// mess is caught the reward parcel pops in beside the dock, glowing teal,
/// and while the way home is shown a teal glow under the dock swells and
/// fades in time with the home button's rings, with a trail of faint teal
/// dots on the floor leading to it.
///
/// While auto clean drives, the view glides out to follow the robot from
/// behind and above, with the robot's own body in the picture, then cuts
/// between that, a high corner of the room and the robot's eye as
/// `AutoCleanFilm` says. The robot's body and the view ease round each corner
/// of the route, as `EasedMotion` says. The view is back in the robot's eye
/// once auto clean ends.
/// With Reduce Motion on the glides are cuts too.
///
/// Everything here is made on the device, with no camera feed and no camera
/// permission. What to draw comes from `CameraScene`; this view only turns
/// that description into entities.
struct CameraView: View {
    let world: HomeWorld
    let model: RobotModel
    let colour: RobotColour

    @State private var stage = CameraStage()

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Read here, in the body, so the view updates whenever the robot
        // moves, a crumb is cleaned or a print is laid.
        let robot = world.robotPosition
        let heading = world.heading
        let messes = world.messes
        let flights = world.pickUpFlights
        let wetPatches = world.wetPatches
        let parcel = ParcelShown(spot: world.parcelSpot, scale: world.parcelScale)
        let wayHome = world.isShowingWayHome
        let trail = world.trailHome
        let autoCleanTime = world.timeAutoCleaning
        let isOnTripHome = world.isOnTripHome
        let route = world.plannedRoute
        let still = reduceMotion

        // Every frame, so a swing carries on even while the heading holds still.
        TimelineView(.animation) { timeline in
            let time = timeline.date
            let dockGlow: Double? = wayHome
                ? (still ? CameraScene.dockGlowStillStrength
                         : CameraScene.dockGlowStrength(at: MessPulse.progress(at: time)))
                : nil
            GeometryReader { geometry in
                let aspect = geometry.size.height > 0 ? geometry.size.width / geometry.size.height : 1
                RealityView { content in
                    content.camera = .virtual
                    content.add(stage.build(plan: world.plan, model: model, colour: colour))
                    stage.update(robot: robot, heading: heading, at: time, aspect: aspect, messes: messes, flights: flights,
                                 wetPatches: wetPatches, parcel: parcel, dockGlow: dockGlow, trail: trail,
                                 autoCleanTime: autoCleanTime, isOnTripHome: isOnTripHome, route: route,
                                 reduceMotion: still)
                } update: { _ in
                    stage.update(robot: robot, heading: heading, at: time, aspect: aspect, messes: messes, flights: flights,
                                 wetPatches: wetPatches, parcel: parcel, dockGlow: dockGlow, trail: trail,
                                 autoCleanTime: autoCleanTime, isOnTripHome: isOnTripHome, route: route,
                                 reduceMotion: still)
                }
            }
        }
        .background(Color(hex: 0xE6E3DE))
        .ignoresSafeArea()
        .accessibilityElement()
        .accessibilityLabel(autoCleanTime != nil ? "The robot cleaning by itself" : "The home seen from the robot")
        .accessibilityAddTraits(.isImage)
    }
}

/// Where the waiting parcel is and how far it has popped in, or no spot while
/// mess remains.
private struct ParcelShown {
    let spot: HomePoint?
    let scale: Double
}

/// The entities behind the Camera view, kept between frames so each frame
/// only moves the camera and the robot's body, slides caught crumbs, drops
/// cleaned ones, adds new wheel prints, fades the wet floor and pops the
/// waiting parcel in.
@MainActor
private final class CameraStage {
    private let root = Entity()
    private let camera = Entity()
    /// What is drawn for each mess, by its id.
    private var crumbs: [Int: Entity] = [:]
    /// The shine drawn for each wet patch and the level it is drawn at, by the
    /// patch's id.
    private var wetShines: [Int: (shine: ModelEntity, level: Int)] = [:]
    /// The material every shine at a level shares, by that level, each made
    /// the first time it is needed.
    private var wetMaterials: [Int: PhysicallyBasedMaterial] = [:]
    /// Has the shines' depth drawn before their colour, so where two overlap
    /// only the upper one shows and the stripe has no brighter bands.
    private let wetShineOrder = ModelSortGroupComponent(group: ModelSortGroup(depthPass: .prePass), order: 0)
    /// The waiting parcel, made the first frame it is shown.
    private var parcel: Entity?
    /// The glow under the dock, made with the home and hidden until the way
    /// home is shown.
    private var dockGlow: ModelEntity?
    private var dockGlowColour: SceneColour?
    /// The dots of the trail home now shown, and the points they were made
    /// for, so they are only made again when the trail changes.
    private var trailDots: [Entity] = []
    private var trailShown: [HomePoint] = []
    private var materials: [Surface: SimpleMaterial] = [:]
    private var isBuilt = false
    /// The way the robot's body and the view are turned now, easing after the
    /// robot's heading. Unset until the first frame, which starts at the
    /// heading with no turn.
    private var motion: EasedMotion?
    /// Which shot shows while auto clean drives, and the glide out of the
    /// robot's eye and back.
    private var film = AutoCleanFilm()
    /// The robot's own body, hidden while the view is from its eye.
    private let robotBody = Entity()
    /// How high above the floor the highest point of the robot's body is.
    private var robotTop = 0.0
    private var lastFrame: Date?

    /// A solid's colour and whether it shines.
    private struct Surface: Hashable {
        let colour: SceneColour
        let isGlossy: Bool
    }

    /// Shared unit shapes, stretched to each solid's size.
    private let box = MeshResource.generateBox(size: 1)
    private let sphere = MeshResource.generateSphere(radius: 0.5)
    private let cylinder = MeshResource.generateCylinder(height: 1, radius: 0.5)

    /// Scene points are centimetres; the scene itself is in metres.
    private static let metres = 0.01

    /// The home the scene was built for.
    private var plan = FloorPlan.standard

    /// Builds the home, the robot's body, the lights and the camera once, and
    /// returns the root that holds them. The mess is laid by `update`.
    func build(plan: FloorPlan, model: RobotModel, colour: RobotColour) -> Entity {
        guard !isBuilt else { return root }
        isBuilt = true
        self.plan = plan
        for solid in CameraScene.solids(for: plan) {
            root.addChild(entity(for: solid))
        }
        let glowSolid = CameraScene.dockGlow(for: plan)
        let glow = entity(for: glowSolid)
        glow.isEnabled = false
        dockGlowColour = glowSolid.colour
        root.addChild(glow)
        dockGlow = glow
        // Built facing along the map's x on the origin; `update` moves and
        // turns the whole of it.
        let body = CameraScene.robot(model.bodyShape, colour: colour, at: .zero, heading: 0)
        for solid in body {
            robotBody.addChild(entity(for: solid))
        }
        robotTop = body.map(\.top).max() ?? 0
        robotBody.isEnabled = false
        root.addChild(robotBody)
        addLights(centre: ScenePoint(plan.size * 0.5, height: 0))
        camera.components.set(PerspectiveCameraComponent(
            near: Float(CameraScene.nearDistance * Self.metres),
            far: Float(CameraScene.farDistance * Self.metres),
            fieldOfViewInDegrees: Float(CameraScene.verticalFieldOfView(aspect: 2))
        ))
        root.addChild(camera)
        return root
    }

    /// Puts the camera where the robot is now, or where the film of auto clean
    /// has it once that has been running for `autoCleanTime`, nil while it is
    /// off. `route` is the points the robot is still to pass, which the film
    /// looks along. Turns the view and the robot's body toward the robot's heading and
    /// glides the view for the time since the last frame, puts the robot's body in the picture unless
    /// the view is from its eye or still inside a tall body, sets the width of
    /// view for the screen's shape, lays any of `messes` not on the floor yet, moves
    /// the crumbs in flight into the robot and shrinks a cleaned spill,
    /// removes those that are gone, shines the floor at each of `wetPatches`,
    /// shows the waiting parcel and lights
    /// the dock's glow at `dockGlow` strength, or hides it when nil, and lays
    /// a dot on the floor at each point of `trail`.
    func update(robot: HomePoint, heading: Double, at time: Date, aspect: Double, messes: [Mess],
                flights: [PickUpFlight], wetPatches: [WetPatch], parcel: ParcelShown, dockGlow strength: Double?,
                trail: [HomePoint], autoCleanTime: TimeInterval?, isOnTripHome: Bool, route: [HomePoint],
                reduceMotion: Bool) {
        let elapsed = lastFrame.map { time.timeIntervalSince($0) } ?? 0
        film.advance(to: autoCleanTime, robot: robot, route: route, isOnTripHome: isOnTripHome, elapsed: elapsed,
                     reduceMotion: reduceMotion, in: plan)
        var motion = self.motion ?? EasedMotion(heading: heading)
        motion.advance(robot: robot, heading: heading, isAutoCleaning: autoCleanTime != nil,
                       isBehindRobot: film.isBehindRobot, elapsed: elapsed, in: plan)
        self.motion = motion
        lastFrame = time
        let pose = film.pose(robot: robot, heading: motion.viewHeading, back: motion.followBack, in: plan)

        robotBody.isEnabled = film.isRobotShowing
            && CameraScene.isBodyShown(reachingTo: robotTop, cameraHeight: pose.position.y)
        robotBody.position = Self.vector(ScenePoint(robot, height: 0))
        robotBody.orientation = Self.turn(motion.bodyHeading)

        camera.position = Self.vector(pose.position)
        // The camera looks along its own -z with +x to its right.
        let right = Self.direction(pose.right)
        let up = Self.direction(pose.up)
        let back = -Self.direction(pose.forward)
        camera.orientation = simd_quatf(simd_float3x3(columns: (right, up, back)))
        camera.components[PerspectiveCameraComponent.self]?.fieldOfViewInDegrees =
            Float(CameraScene.verticalFieldOfView(aspect: aspect))

        let flying = Dictionary(flights.map { ($0.mess.id, $0) }, uniquingKeysWith: { first, _ in first })
        for cluster in CameraScene.crumbClusters(for: messes.filter { crumbs[$0.id] == nil }) {
            let group = Entity()
            for crumb in cluster.crumbs {
                group.addChild(entity(for: crumb))
            }
            crumbs[cluster.messID] = group
            root.addChild(group)
        }
        let remaining = Set(messes.map(\.id))
        for (id, group) in crumbs where flying[id] != nil || !remaining.contains(id) {
            if let flight = flying[id] {
                let placement = CameraScene.clusterPlacement(for: flight)
                group.position = Self.vector(placement.offset)
                group.scale = SIMD3(repeating: Float(placement.scale))
            } else {
                group.removeFromParent()
                crumbs[id] = nil
            }
        }

        let wet = Set(wetPatches.map(\.id))
        for (id, laid) in wetShines where !wet.contains(id) {
            laid.shine.removeFromParent()
            wetShines[id] = nil
        }
        for (patch, solid) in zip(wetPatches, CameraScene.wetShines(for: wetPatches, in: plan)) {
            let level = CameraScene.wetShineLevel(for: solid.opacity)
            if let laid = wetShines[patch.id] {
                guard laid.level != level else { continue }
                laid.shine.model?.materials = [wetMaterial(for: solid.colour, level: level)]
                wetShines[patch.id] = (laid.shine, level)
            } else {
                let shine = entity(for: solid)
                shine.components.set(wetShineOrder)
                wetShines[patch.id] = (shine, level)
                root.addChild(shine)
            }
        }

        if let spot = parcel.spot {
            let group = self.parcel ?? makeParcel(at: spot)
            // Never quite zero, which would leave the entity with no size.
            group.scale = SIMD3(repeating: Float(max(parcel.scale, 0.001)))
        } else if let group = self.parcel {
            group.removeFromParent()
            self.parcel = nil
        }

        if let glow = dockGlow, let colour = dockGlowColour {
            if let strength {
                glow.model?.materials = [glowMaterial(for: colour, opacity: strength)]
                glow.isEnabled = true
            } else {
                glow.isEnabled = false
            }
        }

        if trail != trailShown {
            for dot in trailDots { dot.removeFromParent() }
            trailDots = trail.map { point in
                let solid = CameraScene.trailDot(at: point)
                let dot = entity(for: solid)
                dot.model?.materials = [glowMaterial(for: solid.colour, opacity: CameraScene.trailDotStrength)]
                root.addChild(dot)
                return dot
            }
            trailShown = trail
        }
    }

    /// Builds the parcel at `spot` as one group standing on that floor point,
    /// so scaling the group pops the parcel up from the floor.
    private func makeParcel(at spot: HomePoint) -> Entity {
        let group = Entity()
        group.position = Self.vector(ScenePoint(spot, height: 0))
        for solid in CameraScene.parcel(at: spot) {
            let part = entity(for: solid)
            part.position = Self.vector(ScenePoint(x: solid.centre.x - spot.x, y: solid.centre.y,
                                                   z: solid.centre.z - spot.y))
            group.addChild(part)
        }
        root.addChild(group)
        parcel = group
        return group
    }

    // MARK: - Building

    private func entity(for solid: SceneSolid) -> ModelEntity {
        let mesh: MeshResource
        switch solid.shape {
        case .box: mesh = box
        case .sphere: mesh = sphere
        case .cylinder, .wheel: mesh = cylinder
        }
        let isGlow = solid.kind == .parcelGlow || solid.kind == .dockGlow || solid.kind == .trailDot
        let isGlossy = solid.kind == .spill || solid.kind == .wheelPrint
        let surface: any RealityKit.Material
        if solid.kind == .robotLight || solid.kind == .dockLight {
            // Lit from within, but solid.
            surface = UnlitMaterial(color: uiColour(solid.colour))
        } else if isGlow {
            surface = glowMaterial(for: solid.colour)
        } else if solid.kind == .wetShine {
            surface = wetMaterial(for: solid.colour, level: CameraScene.wetShineLevel(for: solid.opacity))
        } else {
            surface = material(for: solid.colour, isGlossy: isGlossy)
        }
        let model = ModelEntity(mesh: mesh, materials: [surface])
        model.position = Self.vector(solid.centre)
        if solid.shape == .wheel {
            // The mesh stands upright, so its height is the wheel's width, and
            // a quarter turn about its own x lays that along the solid's z.
            model.scale = Self.vector(ScenePoint(x: solid.size.x, y: solid.size.z, z: solid.size.y))
            model.orientation = Self.turn(solid.yaw) * simd_quatf(angle: .pi / 2, axis: SIMD3<Float>(1, 0, 0))
        } else {
            model.scale = Self.vector(solid.size)
            model.orientation = Self.turn(solid.yaw)
        }
        return model
    }

    private func uiColour(_ colour: SceneColour) -> UIColor {
        UIColor(red: colour.red, green: colour.green, blue: colour.blue, alpha: 1)
    }

    /// How rough anything wet or sticky is: smooth enough to catch the light.
    private static let glossyRoughness: Float = 0.15

    private func material(for colour: SceneColour, isGlossy: Bool) -> SimpleMaterial {
        let surface = Surface(colour: colour, isGlossy: isGlossy)
        if let made = materials[surface] { return made }
        let made = SimpleMaterial(
            color: uiColour(colour),
            roughness: .float(isGlossy ? Self.glossyRoughness : 0.85),
            isMetallic: false
        )
        materials[surface] = made
        return made
    }

    /// A see-through colour as glossy as a spill, for the wet floor at `level`.
    /// Every shine is the one colour, so the level alone tells them apart.
    private func wetMaterial(for colour: SceneColour, level: Int) -> PhysicallyBasedMaterial {
        if let made = wetMaterials[level] { return made }
        var made = PhysicallyBasedMaterial()
        made.baseColor = .init(tint: uiColour(colour))
        made.roughness = .init(scale: Self.glossyRoughness)
        made.metallic = .init(scale: 0)
        made.blending = .transparent(opacity: .init(scale: Float(CameraScene.wetShineOpacity(atLevel: level))))
        wetMaterials[level] = made
        return made
    }

    /// A see-through colour that lights itself, for the glows under the
    /// parcel and the dock and the dots of the trail home.
    private func glowMaterial(for colour: SceneColour, opacity: Double = 0.45) -> UnlitMaterial {
        var made = UnlitMaterial(color: uiColour(colour))
        made.blending = .transparent(opacity: .init(scale: Float(opacity)))
        return made
    }

    /// One soft key light from high up that casts shadows, and gentler fill
    /// from the other sides and from below so no face is left black.
    private func addLights(centre: ScenePoint) {
        let target = Self.vector(centre)

        let key = DirectionalLight()
        key.light = DirectionalLightComponent(color: .white, intensity: 2600)
        key.shadow = DirectionalLightComponent.Shadow(maximumDistance: 6, depthBias: 2)
        key.look(at: target, from: target + SIMD3<Float>(-1.6, 4, -1.2), relativeTo: nil)
        root.addChild(key)

        let fills: [(from: SIMD3<Float>, intensity: Float)] = [
            (SIMD3(2.0, 2.4, 1.6), 1400),
            (SIMD3(-1.8, 1.2, 2.2), 1000),
            (SIMD3(1.8, 1.0, -2.4), 900),
            (SIMD3(0.4, -3.0, 0.3), 700),
        ]
        for fill in fills {
            let light = DirectionalLight()
            light.light = DirectionalLightComponent(color: .white, intensity: fill.intensity)
            light.look(at: target, from: target + fill.from, relativeTo: nil)
            root.addChild(light)
        }
    }

    // MARK: - Units

    private static func vector(_ point: ScenePoint) -> SIMD3<Float> {
        SIMD3(Float(point.x * metres), Float(point.y * metres), Float(point.z * metres))
    }

    /// The turn that points an entity's own x along the map angle `yaw`.
    private static func turn(_ yaw: Double) -> simd_quatf {
        // A turn about the up axis by θ takes +x to (cos θ, 0, -sin θ), but a
        // map angle takes it to (cos, 0, +sin), so the turn is the negative.
        simd_quatf(angle: Float(-yaw), axis: SIMD3<Float>(0, 1, 0))
    }

    private static func direction(_ point: ScenePoint) -> SIMD3<Float> {
        simd_normalize(SIMD3(Float(point.x), Float(point.y), Float(point.z)))
    }
}
