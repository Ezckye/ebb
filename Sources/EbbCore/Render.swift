// Copyright (C) 2026 Ezcky
// SPDX-License-Identifier: GPL-3.0-only

#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

/// Sample math called from the audio thread: no allocation, locks or logging.
public enum Render {
    /// Per-frame smoothing step for a one-pole ramp with the given time constant.
    public static func step(seconds: Double, rate: Double) -> Float {
        Float(1 - exp(-1 / max(1, seconds * rate)))
    }

    /// Slider position to gain. Squared, so the travel sounds even.
    public static func gain(position: Float) -> Float {
        let p = min(max(position, 0), 1)
        return p * p
    }

    public static func peak(_ samples: UnsafePointer<Float>, count: Int) -> Float {
        var top: Float = 0
        for i in 0..<count { top = max(top, abs(samples[i])) }
        return top
    }

    /// Copies interleaved input to one interleaved output buffer with a gain ramp.
    /// `offset` is this buffer's first channel among `total` device channels.
    /// A mono device gets the average; channels the source lacks stay silent.
    /// Returns the gain reached, to carry into the next buffer.
    public static func mix(input: UnsafePointer<Float>, inChannels: Int,
                           output: UnsafeMutablePointer<Float>, outChannels: Int,
                           offset: Int, total: Int, frames: Int,
                           from gain: Float, to target: Float, step: Float) -> Float {
        var g = gain
        for frame in 0..<frames {
            g += (target - g) * step
            let source = input + frame * inChannels
            let sink = output + frame * outChannels
            if total == 1 {
                var sum: Float = 0
                for c in 0..<inChannels { sum += source[c] }
                sink[0] = sum / Float(inChannels) * g
            } else {
                for c in 0..<outChannels {
                    let channel = offset + c
                    if channel < inChannels {
                        sink[c] = source[channel] * g
                    } else {
                        // A mono source feeds both front channels.
                        sink[c] = inChannels == 1 && channel == 1 ? source[0] * g : 0
                    }
                }
            }
        }
        return abs(g - target) < 1e-5 ? target : g
    }
}
