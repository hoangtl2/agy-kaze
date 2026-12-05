import React from 'react';
import {Easing, interpolate, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';

export type CrowPoseState = 'idle' | 'thinking' | 'typing' | 'happy' | 'sleeping' | 'error' | 'tickle';

type Props = {
  readonly state: CrowPoseState;
  readonly castProgress?: number; // 0..1 when Mangekyo eye burst is active
  readonly size?: number;
};

const EASE_CURVE = Easing.bezier(0.23, 1, 0.32, 1);
const EASE_SWEEP = Easing.bezier(0.77, 0, 0.175, 1);

function samplePose(state: CrowPoseState, f: number, fps: number) {
  const tSec = f / fps;

  if (state === 'typing') {
    // 600ms cycle: 210ms sharp downstroke, 390ms upstroke recovery (matching itachi-crow-rig.js)
    const cycleSec = 0.6;
    const phase = (tSec % cycleSec) / cycleSec;
    const downFrac = 0.21 / 0.6; // 0.35

    const evalWing = (p: number) => {
      if (p < downFrac) {
        return interpolate(p, [0, downFrac], [-6, -82], {easing: EASE_SWEEP});
      }
      return interpolate(p, [downFrac, 1], [-82, -6], {easing: EASE_SWEEP});
    };

    const wingAngle = evalWing(phase);
    const farWingAngle = evalWing((phase - 0.05 + 1) % 1) * 0.86;
    const tipsAngle = evalWing((phase - 0.015 + 1) % 1);
    const wingX = interpolate(wingAngle, [-82, -6], [0.78, 0.98], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
    });
    const wingY = interpolate(wingAngle, [-82, -6], [0.58, 0.95], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
    });
    const head = interpolate(phase, [0, downFrac, 1], [4, 0, 4]);
    const tail = interpolate(phase, [0, downFrac, 1], [-3, 4, -3]);
    const chest = interpolate(phase, [0, downFrac, 1], [1.0, 1.02, 1.0]);

    return {
      wingAngle,
      farWingAngle,
      tipsAngle,
      wingX,
      wingY,
      head,
      nod: 0,
      lean: 1,
      tail,
      chest,
      eyeOpacity: 0.45,
      lidOpacity: 0,
      featherOpacity: 0,
      featherX: 0,
      featherY: 0,
      featherRot: 0,
    };
  }

  if (state === 'thinking') {
    const enter = interpolate(f, [0, Math.round(0.2 * fps)], [0, 1], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
      easing: EASE_CURVE,
    });
    return {
      wingAngle: -88,
      farWingAngle: -88 * 0.86,
      tipsAngle: -88,
      wingX: 0.64,
      wingY: 0.38,
      head: 15 * enter,
      nod: 2 * enter,
      lean: 3 * enter,
      tail: -4 * enter,
      chest: 1,
      eyeOpacity: 0.95 * enter,
      lidOpacity: 0,
      featherOpacity: 0,
      featherX: 0,
      featherY: 0,
      featherRot: 0,
    };
  }

  if (state === 'happy') {
    // 225ms wing sweep up, settle down + 650ms drifting feather
    const sweepUpEnd = Math.round(0.225 * fps);
    const settleEnd = Math.round(0.55 * fps);
    const featherEnd = Math.round(0.75 * fps);
    const wingAngle =
      f <= sweepUpEnd
        ? interpolate(f, [0, sweepUpEnd], [-84, -10], {extrapolateRight: 'clamp', easing: EASE_CURVE})
        : interpolate(f, [sweepUpEnd, settleEnd], [-10, -74], {
            extrapolateLeft: 'clamp',
            extrapolateRight: 'clamp',
            easing: EASE_CURVE,
          });
    const wingY =
      f <= sweepUpEnd
        ? interpolate(f, [0, sweepUpEnd], [0.42, 0.93], {extrapolateRight: 'clamp', easing: EASE_CURVE})
        : interpolate(f, [sweepUpEnd, settleEnd], [0.93, 0.44], {
            extrapolateLeft: 'clamp',
            extrapolateRight: 'clamp',
            easing: EASE_CURVE,
          });
    const wingX =
      f <= sweepUpEnd
        ? interpolate(f, [0, sweepUpEnd], [0.68, 0.92], {extrapolateRight: 'clamp'})
        : interpolate(f, [sweepUpEnd, settleEnd], [0.92, 0.68], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
    const head = interpolate(f, [0, sweepUpEnd, settleEnd], [0, -10, -7], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
      easing: EASE_CURVE,
    });
    const featherOpacity =
      f < featherEnd
        ? interpolate(f, [0, Math.round(0.18 * fps), featherEnd], [0, 0.88, 0], {
            extrapolateLeft: 'clamp',
            extrapolateRight: 'clamp',
          })
        : 0;
    const featherX = interpolate(f, [0, featherEnd], [6, -18], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
      easing: EASE_SWEEP,
    });
    const featherY = interpolate(f, [0, featherEnd], [-4, 10], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
      easing: EASE_SWEEP,
    });
    const featherRot = interpolate(f, [0, featherEnd], [-10, 22], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
    });

    return {
      wingAngle,
      farWingAngle: wingAngle * 0.86,
      tipsAngle: wingAngle,
      wingX,
      wingY,
      head,
      nod: 0,
      lean: 0,
      tail: 0,
      chest: 1.02,
      eyeOpacity: 0.25,
      lidOpacity: 0,
      featherOpacity,
      featherX,
      featherY,
      featherRot,
    };
  }

  if (state === 'sleeping') {
    const enter = interpolate(f, [0, Math.round(0.24 * fps)], [0, 1], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
      easing: EASE_CURVE,
    });
    const breath = Math.sin((tSec / 2.4) * Math.PI) * 0.012;
    return {
      wingAngle: -88,
      farWingAngle: -88 * 0.86,
      tipsAngle: -88,
      wingX: 0.64,
      wingY: 0.38,
      head: 21 * enter,
      nod: 2 * enter,
      lean: 0,
      tail: 0,
      chest: 0.98 + breath,
      eyeOpacity: 0,
      lidOpacity: enter,
      featherOpacity: 0,
      featherX: 0,
      featherY: 0,
      featherRot: 0,
    };
  }

  if (state === 'error') {
    const burst = Math.round(0.155 * fps);
    const settle = Math.round(0.35 * fps);
    const wingAngle =
      f <= burst
        ? interpolate(f, [0, burst], [-88, -38], {extrapolateRight: 'clamp', easing: EASE_CURVE})
        : interpolate(f, [burst, settle], [-38, -65], {
            extrapolateLeft: 'clamp',
            extrapolateRight: 'clamp',
            easing: EASE_CURVE,
          });
    const wingY =
      f <= burst
        ? interpolate(f, [0, burst], [0.38, 0.75], {extrapolateRight: 'clamp'})
        : interpolate(f, [burst, settle], [0.75, 0.48], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
    const wingX =
      f <= burst
        ? interpolate(f, [0, burst], [0.64, 0.85], {extrapolateRight: 'clamp'})
        : interpolate(f, [burst, settle], [0.85, 0.72], {extrapolateLeft: 'clamp', extrapolateRight: 'clamp'});
    const head = interpolate(f, [0, burst], [0, -13], {extrapolateRight: 'clamp', easing: EASE_CURVE});
    const lean = interpolate(f, [0, burst], [0, -3], {extrapolateRight: 'clamp', easing: EASE_CURVE});
    return {
      wingAngle,
      farWingAngle: wingAngle * 0.86,
      tipsAngle: wingAngle,
      wingX,
      wingY,
      head,
      nod: 0,
      lean,
      tail: 3,
      chest: 1,
      eyeOpacity: 0.6,
      lidOpacity: 0,
      featherOpacity: 0,
      featherX: 0,
      featherY: 0,
      featherRot: 0,
    };
  }

  if (state === 'tickle') {
    const enter = interpolate(f, [0, Math.round(0.15 * fps)], [0, 1], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
      easing: EASE_CURVE,
    });
    return {
      wingAngle: interpolate(enter, [0, 1], [-88, -69]),
      farWingAngle: interpolate(enter, [0, 1], [-88, -69]) * 0.86,
      tipsAngle: interpolate(enter, [0, 1], [-88, -69]),
      wingX: 0.64,
      wingY: interpolate(enter, [0, 1], [0.38, 0.58]),
      head: -4 * enter,
      nod: 0,
      lean: 0,
      tail: 0,
      chest: 1,
      eyeOpacity: 0.95,
      lidOpacity: 0,
      featherOpacity: 0,
      featherX: 0,
      featherY: 0,
      featherRot: 0,
    };
  }

  // Idle: calm perch with subtle chest breath
  const breath = Math.sin(Math.min(1, tSec / 2.4) * Math.PI) * 0.014;
  return {
    wingAngle: -88,
    farWingAngle: -88 * 0.86,
    tipsAngle: -88,
    wingX: 0.64,
    wingY: 0.38,
    head: 0,
    nod: 0,
    lean: 0,
    tail: 0,
    chest: 1 + breath,
    eyeOpacity: 0.25,
    lidOpacity: 0,
    featherOpacity: 0,
    featherX: 0,
    featherY: 0,
    featherRot: 0,
  };
}

export const CrowRig: React.FC<Props> = ({state, castProgress = 0, size = 76}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();

  const pose = samplePose(state, frame, fps);
  const castDim = castProgress > 0 && castProgress < 1 ? 0.72 : 1;
  const atlasUrl = staticFile('itachi-crow-rig.webp');

  const layerBase: React.CSSProperties = {
    position: 'absolute',
    inset: 0,
    backgroundImage: `url("${atlasUrl}")`,
    backgroundRepeat: 'no-repeat',
    backgroundSize: '500% 200%',
    pointerEvents: 'none',
  };

  return (
    <span
      style={{
        display: 'block',
        position: 'absolute',
        left: 42 - size,
        bottom: -2,
        width: size,
        height: size,
        overflow: 'hidden',
        pointerEvents: 'none',
      }}
    >
      {/* Tail */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '0% 0%',
          transformOrigin: '54% 69%',
          transform: `rotate(${pose.tail}deg)`,
          opacity: castDim,
        }}
      />
      {/* Far wing */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '25% 0%',
          transformOrigin: '60.42% 45.83%',
          transform: `rotate(${pose.farWingAngle}deg) scale(${pose.wingX}, ${pose.wingY})`,
          opacity: castDim,
        }}
      />
      {/* Feet */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '50% 0%',
          opacity: castDim,
        }}
      />
      {/* Body */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '75% 0%',
          transformOrigin: '58% 75%',
          transform: `rotate(${pose.lean}deg) scaleY(${pose.chest})`,
          opacity: castDim,
        }}
      />
      {/* Head */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '100% 0%',
          transformOrigin: '69% 40%',
          transform: `translateY(${pose.nod}%) rotate(${pose.head}deg)`,
          opacity: castDim,
        }}
      />
      {/* Crimson eye glint */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '100% 0%',
          transformOrigin: '69% 40%',
          transform: `translateY(${pose.nod}%) rotate(${pose.head}deg)`,
          clipPath: 'ellipse(2.3% 1.6% at 75.2% 22.3%)',
          mixBlendMode: 'screen',
          opacity: pose.eyeOpacity,
        }}
      />
      {/* Closed lid */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '0% 100%',
          transformOrigin: '69% 40%',
          transform: `translateY(${pose.nod}%) rotate(${pose.head}deg)`,
          opacity: pose.lidOpacity * castDim,
        }}
      />
      {/* Outer feather tips */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '25% 100%',
          transformOrigin: '60.42% 45.83%',
          transform: `rotate(${pose.tipsAngle}deg) scale(${pose.wingX}, ${pose.wingY})`,
          opacity: castDim,
        }}
      />
      {/* Near wing */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '50% 100%',
          transformOrigin: '60.42% 45.83%',
          transform: `rotate(${pose.wingAngle}deg) scale(${pose.wingX}, ${pose.wingY})`,
          opacity: castDim,
        }}
      />
      {/* Shoulder cover */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '75% 100%',
          transformOrigin: '58% 75%',
          transform: `rotate(${pose.lean}deg) scaleY(${pose.chest})`,
          opacity: castDim,
        }}
      />
      {/* Happy detached feather */}
      <span
        style={{
          ...layerBase,
          backgroundPosition: '100% 100%',
          transform: `translate(${pose.featherX}%, ${pose.featherY}%) rotate(${pose.featherRot}deg)`,
          opacity: pose.featherOpacity,
        }}
      />
    </span>
  );
};
