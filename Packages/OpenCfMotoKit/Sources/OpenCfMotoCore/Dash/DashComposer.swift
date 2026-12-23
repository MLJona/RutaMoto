// SPDX-License-Identifier: AGPL-3.0-or-later
// RutaMoto (2026): not part of OpenCfMoto. Lets the app draw its own dash picture instead of the
// built-in one. Without a composer (the default) `DashUIController` behaves exactly as upstream.

import Foundation

/// What a composer needs to draw one frame.
public struct DashComposerInput: Sendable {
    public var model: DashModel
    /// The map as drawn now (follow ease included); nil until the map has a position.
    public var projection: MapProjection?
    public var puck: GeoPoint?
    public var puckBearingDeg: Double
    public var measurer: any DashTextMeasurer
}

/// Called with the controller's lock held: it must not call back into the controller.
public protocol DashComposer: Sendable {
    /// Credit of the map data, for the built-in picture.
    var attribution: String { get }
    /// True: `commands` replaces the built-in picture while no sheet is open.
    func replaces(_ model: DashModel) -> Bool
    /// Where the rider sits on the canvas.
    func anchor(_ model: DashModel) -> DashPoint
    /// Free map area for route overviews.
    func overviewRect(_ model: DashModel) -> DashRect
    func commands(_ input: DashComposerInput) -> [DashDrawCommand]
    /// Street names for the built-in picture, drawn over its map and under its controls.
    func labels(_ input: DashComposerInput) -> [DashDrawCommand]
}

public extension DashSceneTools {
    /// Map-local polyline culled to the visible canvas, for `proj.mapToScreen`.
    static func routePath(_ points: ArraySlice<TrackPoint>, projection proj: MapProjection) -> DashPath {
        let v = proj.viewport
        let c = [DashPoint(0, 0), DashPoint(v.width, 0), DashPoint(v.width, v.height), DashPoint(0, v.height)]
            .map(proj.screenToMap.apply)
        let xs = c.map(\.x), ys = c.map(\.y), pad = 64.0
        let cull = DashRect(x: xs.min()! - pad, y: ys.min()! - pad,
                            width: xs.max()! - xs.min()! + 2 * pad, height: ys.max()! - ys.min()! + 2 * pad)
        return DashSceneBuilder.polyline(points, proj: proj, cull: cull)
    }
}

public enum DashSceneTools {}
