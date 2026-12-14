import AVFoundation

/// Keep the camera's negotiated geometry and frame rate. With iOS gesture reactions on,
/// prefer a compatible front format only when there is an equivalent alternative.
public func devGramRoundVideoFormat(
    _ selected: AVCaptureDevice.Format,
    on device: AVCaptureDevice,
    candidates: [AVCaptureDevice.Format],
    framesPerSecond: Double
) -> AVCaptureDevice.Format {
    guard #available(iOS 17.0, *), device.position == .front,
          AVCaptureDevice.reactionEffectsEnabled, AVCaptureDevice.reactionEffectGesturesEnabled,
          !selected.reactionEffectsSupported else {
        return selected
    }
    let dimensions = CMVideoFormatDescriptionGetDimensions(selected.formatDescription)
    let pixelFormat = CMFormatDescriptionGetMediaSubType(selected.formatDescription)
    let stabilized = selected.isVideoStabilizationModeSupported(.standard)
    return candidates.first { format in
        let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
        return format.reactionEffectsSupported
            && size.width == dimensions.width && size.height == dimensions.height
            && CMFormatDescriptionGetMediaSubType(format.formatDescription) == pixelFormat
            && (!stabilized || format.isVideoStabilizationModeSupported(.standard))
            && format.videoSupportedFrameRateRanges.contains {
                $0.minFrameRate <= framesPerSecond && framesPerSecond <= $0.maxFrameRate
            }
    } ?? selected
}
