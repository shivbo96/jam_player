/*
Modification of
https://github.com/timcreatedit/smooth_video_progress/blob/efe86cdd873869cd1a5714b2849b2bc7c3379ed3/lib/smooth_video_progress.dart
by Tim Lehmann.

MIT License

Copyright (c) 2022 Tim Lehmann

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
 */

import 'package:bccm_player/bccm_player.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// A widget that provides a method of building widgets using an interpolated
/// position value for [BccmPlayerController], but only animates when playing.
/// If not playing, the seeker does not move.
class SmoothVideoProgress extends HookWidget {
  const SmoothVideoProgress({
    super.key,
    required this.controller,
    required this.builder,
    this.child,
  });

  /// The [VideoPlayerController] to build a progress widget for.
  final BccmPlayerController controller;

  /// [progress] = interpolated current progress (or exact position when not playing)
  /// [duration] = total duration
  final Widget Function(BuildContext context, Duration progress, Duration duration, Widget? child) builder;

  /// An optional child that will be passed to the [builder] function and helps
  /// you optimize rebuilds.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final value = useValueListenable(controller);

    // Raw values from the player
    final position = Duration(milliseconds: value.playbackPositionMs ?? 0);
    final rawDurationMs = (value.currentMediaItem?.metadata?.durationMs ?? 0).round();
    final duration = Duration(milliseconds: rawDurationMs);

    // Safety: avoid division by zero
    final durationMs = duration.inMilliseconds;
    final hasDuration = durationMs > 0;

    // Check if player is currently playing
    final isPlaying = value.playbackState == PlaybackState.playing;

    // Track if we've ever started playing to prevent initial animation
    final hasEverPlayed = useRef<bool>(false);
    
    // Store the position when playback stops
    final frozenPosition = useRef<Duration>(Duration.zero);
    
    // Update hasEverPlayed when we start playing
    if (isPlaying) {
      hasEverPlayed.value = true;
    }
    
    // Update frozen position when not playing
    if (!isPlaying) {
      frozenPosition.value = position;
    }

    // Animation controller for smooth progress when playing
    final animationController = useAnimationController(
      duration: hasDuration ? duration : const Duration(milliseconds: 1),
      keys: [durationMs], // reset when duration changes
    );

    // Initialize animation controller to 0 and stop it
    useEffect(() {
      animationController.stop();
      animationController.value = 0.0;
      return null;
    }, []);

    // Compute target relative position safely
    final targetRelativePosition = hasDuration ? (position.inMilliseconds / durationMs).clamp(0.0, 1.0) : 0.0;

    // When the position changes
    useValueChanged(position, (_, __) {
      if (!hasDuration) {
        animationController.stop();
        animationController.value = 0.0;
        return true;
      }

      // Only animate if we're playing AND we've ever played before (prevents initial animation)
      if (isPlaying && hasEverPlayed.value) {
        // Only animate when playing
        final currentAnimatedPositionMs = (animationController.value * durationMs).round();
        final currentAnimatedPosition = Duration(milliseconds: currentAnimatedPositionMs);
        final offset = position - currentAnimatedPosition;

        // Gentle correction while playing
        final withinCorrectionWindow = offset.inMilliseconds > -500 && offset.inMilliseconds < -50;
        final correction = const Duration(milliseconds: 500) - offset;
        final correctedDuration = withinCorrectionWindow ? duration + correction : duration;
        final from = withinCorrectionWindow ? animationController.value : targetRelativePosition;

        animationController.duration = correctedDuration;
        animationController.forward(from: from);
      } else {
        // Not playing or never played: stop animation and pin to exact position
        animationController.stop();
        animationController.value = targetRelativePosition;
      }
      return true;
    });

    // When play/pause state changes
    useValueChanged(isPlaying, (_, __) {
      if (!hasDuration) {
        animationController.stop();
        animationController.value = 0.0;
        return true;
      }

      if (isPlaying && hasEverPlayed.value) {
        // Start animating from current position only if we've played before
        animationController.duration = duration;
        animationController.forward(from: targetRelativePosition);
      } else {
        // Stop animating and freeze at current position
        animationController.stop();
        animationController.value = targetRelativePosition;
      }
      return true;
    });

    return AnimatedBuilder(
      animation: animationController,
      child: child,
      builder: (context, child) {
        // Use animated position when playing and has played before, otherwise use frozen position
        final effectiveMs = (isPlaying && hasEverPlayed.value)
            ? (animationController.value * durationMs).round() 
            : frozenPosition.value.inMilliseconds;
            
        return builder(
          context,
          Duration(milliseconds: effectiveMs),
          duration,
          child,
        );
      },
    );
  }
}
