import AppKit

/// The effects Deckset added later — `cube`, `doorway`, `dots`, `crossZoom`.
///
/// `cube` and `doorway` do not fit the two-layer scheme of the others: they
/// need the slide cut in pieces, or put in perspective. They build temporary
/// layers on top of the view and hide the slide layer underneath; `dots` and
/// `crossZoom` dress the incoming layer with a mask or a filter. Everything is
/// undone by `restingState()` at the end, which shows the new slide on its own
/// layer.
extension ProjectorView {
    /// `cube`: the two slides are adjacent faces of a cube, and the cube turns
    /// a quarter left, bringing the new slide to the front.
    func cube(to image: CGImage, transition: SlideTransition) {
        guard let outgoing = slideLayer.contents else { return slideIn(image, transition: transition) }
        let rect = slideRect
        let width = rect.width

        let stage = perspectiveStage(rect, distance: 2.5 * width)
        // The cube turns around its centre, half a side behind the screen; its
        // front face stays on the screen plane, at the size of the slide.
        let box = CATransformLayer()
        box.frame = stage.bounds
        box.anchorPointZ = -width / 2
        box.zPosition = -width / 2

        let front = imageLayer(outgoing, frame: box.bounds)
        let side = imageLayer(image, frame: box.bounds)
        side.transform = CATransform3DRotate(CATransform3DMakeTranslation(width / 2, 0, -width / 2),
                                             .pi / 2, 0, 1, 0)
        for face in [front, side] {
            face.isDoubleSided = false
            box.addSublayer(face)
        }
        stage.addSublayer(box)

        withoutImplicitAnimations {
            addEffectLayer(stage)
            slideLayer.isHidden = true
        }
        animate(generation: generation, duration: transition.duration) {
            self.animate(box, "transform", from: CATransform3DIdentity,
                         to: CATransform3DMakeRotation(-.pi / 2, 0, 1, 0),
                         duration: transition.duration)
        }
    }

    /// `doorway`: the old slide opens in the middle as two doors swinging
    /// towards the viewer, while the new one approaches from behind, with its
    /// reflection on the floor below.
    func doorway(to image: CGImage, transition: SlideTransition) {
        guard let outgoing = slideLayer.contents else { return slideIn(image, transition: transition) }
        let rect = slideRect
        let (width, height) = (rect.width, rect.height)
        let duration = transition.duration

        let stage = perspectiveStage(rect, distance: 2 * width)

        // What approaches: the new slide and, right below it, its mirror image
        // fading towards the floor. They scale together around the centre.
        let approach = CALayer()
        approach.frame = stage.bounds
        approach.addSublayer(imageLayer(image, frame: approach.bounds))
        let reflection = imageLayer(image, frame: approach.bounds.offsetBy(dx: 0, dy: -height))
        reflection.transform = CATransform3DMakeScale(1, -1, 1)
        let fadeOut = CAGradientLayer()
        fadeOut.frame = reflection.bounds
        // Flipped, the bottom of the layer is the edge touching the slide.
        fadeOut.colors = [CGColor(gray: 1, alpha: 0.35), CGColor(gray: 1, alpha: 0)]
        fadeOut.startPoint = CGPoint(x: 0.5, y: 0)
        fadeOut.endPoint = CGPoint(x: 0.5, y: 0.6)
        reflection.mask = fadeOut
        approach.addSublayer(reflection)
        stage.addSublayer(approach)

        // The doors: the two halves of the old slide, hinged on the outer edges.
        let left = imageLayer(outgoing, frame: .zero)
        left.contentsRect = CGRect(x: 0, y: 0, width: 0.5, height: 1)
        left.anchorPoint = CGPoint(x: 0, y: 0.5)
        left.frame = CGRect(x: 0, y: 0, width: width / 2, height: height)
        let right = imageLayer(outgoing, frame: .zero)
        right.contentsRect = CGRect(x: 0.5, y: 0, width: 0.5, height: 1)
        right.anchorPoint = CGPoint(x: 1, y: 0.5)
        right.frame = CGRect(x: width / 2, y: 0, width: width / 2, height: height)
        stage.addSublayer(left)
        stage.addSublayer(right)

        withoutImplicitAnimations {
            addEffectLayer(stage)
            slideLayer.isHidden = true
        }
        let opening = 0.47 * Double.pi
        animate(generation: generation, duration: duration) {
            // Negative on the left, positive on the right: both free edges come
            // towards the viewer.
            self.animate(left, "transform", from: CATransform3DIdentity,
                         to: CATransform3DMakeRotation(-opening, 0, 1, 0), duration: duration)
            self.animate(right, "transform", from: CATransform3DIdentity,
                         to: CATransform3DMakeRotation(opening, 0, 1, 0), duration: duration)
            for door in [left, right] {
                self.animate(door, "opacity", values: [1, 1, 0], keyTimes: [0, 0.66, 1],
                             duration: duration)
            }
            self.animate(approach, "transform", from: CATransform3DMakeScale(0.6, 0.6, 1),
                         to: CATransform3DIdentity, duration: duration)
            self.animate(reflection, "opacity", from: 1, to: 0, duration: duration)
        }
    }

    /// `dots`: the new slide, on top, shows through a grid of dots that grow
    /// until they touch and cover it all.
    func dots(to image: CGImage, transition: SlideTransition) {
        let rect = slideRect
        let duration = transition.duration
        let cell = rect.width / 16

        // One dot, repeated along a row, the row repeated up the slide.
        let dot = CALayer()
        dot.frame = CGRect(x: 0, y: 0, width: cell, height: cell)
        dot.cornerRadius = cell / 2
        dot.backgroundColor = CGColor(gray: 1, alpha: 1)
        let row = CAReplicatorLayer()
        row.frame = CGRect(origin: .zero, size: rect.size)
        row.instanceCount = 16
        row.instanceTransform = CATransform3DMakeTranslation(cell, 0, 0)
        row.addSublayer(dot)
        let grid = CAReplicatorLayer()
        grid.frame = row.frame
        grid.instanceCount = Int((rect.height / cell).rounded(.up))
        grid.instanceTransform = CATransform3DMakeTranslation(0, cell, 0)
        grid.addSublayer(row)

        withoutImplicitAnimations {
            incomingLayer.frame = rect
            incomingLayer.contents = image
            incomingLayer.opacity = 1
            incomingLayer.transform = CATransform3DIdentity
            incomingLayer.zPosition = 1
            incomingLayer.mask = grid
            incomingLayer.isHidden = false
        }
        // A circle covers its square cell once its diameter is the diagonal:
        // √2 times the side, a little more so that no hairline is left.
        let covering: CGFloat = 1.45
        animate(generation: generation, duration: duration) {
            self.animate(dot, "transform", from: CATransform3DMakeScale(0.001, 0.001, 1),
                         to: CATransform3DMakeScale(covering, covering, 1), duration: duration)
        }
    }

    /// `crossZoom`: a dissolve while both slides are blurred outward from the
    /// centre, the blur peaking halfway. Where Core Image has no zoom blur it
    /// is a plain `fade`, as Deckset does when the effect is unavailable.
    func crossZoom(to image: CGImage, transition: SlideTransition) {
        guard let blur = CIFilter(name: "CIZoomBlur") else {
            var fade = transition
            fade.kind = .fade
            return slideIn(image, transition: fade)
        }
        let rect = slideRect
        let duration = transition.duration
        blur.name = "zoom"
        blur.setValue(CIVector(x: rect.width / 2, y: rect.height / 2), forKey: kCIInputCenterKey)
        blur.setValue(0, forKey: "inputAmount")

        withoutImplicitAnimations {
            incomingLayer.frame = rect
            incomingLayer.contents = image
            incomingLayer.opacity = 0
            incomingLayer.transform = CATransform3DIdentity
            incomingLayer.zPosition = 1
            incomingLayer.isHidden = false
            slideLayer.filters = [blur]
            incomingLayer.filters = [blur.copy()]
        }
        animate(generation: generation, duration: duration) {
            self.animate(self.incomingLayer, "opacity", from: 0, to: 1, duration: duration)
            for layer in [self.slideLayer, self.incomingLayer] {
                self.animate(layer, "filters.zoom.inputAmount", values: [0, 20, 0],
                             keyTimes: [0, 0.5, 1], duration: duration)
            }
        }
    }

    // MARK: - Shared pieces

    /// A temporary layer above the slide, removed by `restingState()`.
    func addEffectLayer(_ effect: CALayer) {
        effect.zPosition = 1
        layer?.addSublayer(effect)
        effectLayers.append(effect)
    }

    /// A layer covering `rect` whose sublayers are seen in perspective, with
    /// the eye `distance` points in front of the screen, on the slide's centre.
    private func perspectiveStage(_ rect: CGRect, distance: CGFloat) -> CALayer {
        let stage = CALayer()
        stage.frame = rect
        var perspective = CATransform3DIdentity
        perspective.m34 = -1 / distance
        stage.sublayerTransform = perspective
        return stage
    }

    private func imageLayer(_ contents: Any, frame: CGRect) -> CALayer {
        let layer = CALayer()
        layer.contentsGravity = .resize
        layer.contents = contents
        layer.frame = frame
        return layer
    }

    /// A keyframe animation, final value written into the model as in
    /// `animate(_:_:from:to:duration:)`.
    func animate(_ layer: CALayer, _ keyPath: String, values: [Any], keyTimes: [NSNumber],
                 duration: Double) {
        layer.setValue(values.last, forKeyPath: keyPath)
        let animation = CAKeyframeAnimation(keyPath: keyPath)
        animation.values = values
        animation.keyTimes = keyTimes
        animation.duration = duration
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        animation.fillMode = .both
        layer.add(animation, forKey: keyPath)
    }
}
