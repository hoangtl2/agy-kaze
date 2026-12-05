import React from 'react';
import {Easing, interpolate, staticFile, useCurrentFrame, useVideoConfig} from 'remotion';
import {CrabState} from './crabData';
import {CrabSprite} from './CrabSprite';
import {CrowPoseState, CrowRig} from './CrowRig';

export type StageMode = {
  readonly crabState: CrabState;
  readonly crowState: CrowPoseState;
  readonly focusMode: 'animate' | 'held' | 'off';
  readonly flameMode: 'ignite' | 'smolder' | 'flare' | 'off';
  readonly mangekyoBurst?: boolean;
};

const IGNITION_EASE = Easing.bezier(0.22, 0.61, 0.36, 1);
const GENJUTSU_EASE = Easing.bezier(0.16, 1, 0.3, 1);

const AmaterasuFlames: React.FC<{readonly mode: StageMode['flameMode']}> = ({mode}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();

  if (mode === 'off') return null;

  const tSec = frame / fps;
  let containerOpacity = 0;
  let containerScaleY = 0.55;
  let leftSkew = 0;
  let leftScaleY = 1;
  let rightSkew = 0;
  let rightScaleY = 1;
  let emberY = 0;
  let emberOpacity = 0;

  if (mode === 'ignite') {
    const startF = Math.round(0.15 * fps);
    const endF = Math.round(1.65 * fps);
    const p = interpolate(frame, [startF, endF], [0, 1], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
      easing: IGNITION_EASE,
    });
    containerOpacity = p * 0.84;
    containerScaleY = 0.55 + 0.45 * p;
    emberY = interpolate(p, [0, 1], [3, -1]);
    emberOpacity = p * 0.72;
  } else if (mode === 'smolder') {
    containerOpacity = 0.92;
    containerScaleY = 1;
    const swayL = Math.sin((tSec / 2.1) * Math.PI * 2);
    const swayR = Math.sin((tSec / 1.85) * Math.PI * 2 + 1.2);
    leftSkew = swayL * 2.2;
    leftScaleY = 0.99 + swayL * 0.03;
    rightSkew = -swayR * 2.2;
    rightScaleY = 0.99 + swayR * 0.03;
    const emberPhase = (tSec % 2.2) / 2.2;
    emberY = interpolate(emberPhase, [0, 1], [3, -2]);
    emberOpacity = interpolate(emberPhase, [0, 0.4, 1], [0, 0.85, 0]);
  } else if (mode === 'flare') {
    const endF = Math.round(0.95 * fps);
    const p = interpolate(frame, [0, endF], [0, 1], {
      extrapolateLeft: 'clamp',
      extrapolateRight: 'clamp',
      easing: IGNITION_EASE,
    });
    containerScaleY = interpolate(p, [0, 0.65, 1], [0.55, 1.07, 1]);
    containerOpacity = interpolate(p, [0, 0.65, 1], [0.4, 1, 0.96]);
    emberY = interpolate(p, [0, 1], [2, -2]);
    emberOpacity = 0.9;
  }

  const flameUrl = staticFile('itachi-amaterasu.svg');
  const layerStyle: React.CSSProperties = {
    position: 'absolute',
    inset: 0,
    backgroundImage: `url("${flameUrl}")`,
    backgroundRepeat: 'no-repeat',
    backgroundPosition: 'center',
    backgroundSize: 'contain',
    transformOrigin: 'center bottom',
  };

  return (
    <div
      style={{
        position: 'absolute',
        top: -18,
        left: '50%',
        width: 128,
        height: 28,
        transform: `translateX(-50%) scaleY(${containerScaleY})`,
        transformOrigin: 'center bottom',
        opacity: containerOpacity,
        zIndex: 30,
        pointerEvents: 'none',
      }}
    >
      <div
        style={{
          ...layerStyle,
          clipPath: 'inset(5px 50% 0 0)',
          transform: `scaleY(${leftScaleY}) skewX(${leftSkew}deg)`,
        }}
      />
      <div
        style={{
          ...layerStyle,
          clipPath: 'inset(5px 0 0 50%)',
          transform: `scaleY(${rightScaleY}) skewX(${rightSkew}deg)`,
        }}
      />
      <div
        style={{
          ...layerStyle,
          clipPath: 'inset(0 0 23px)',
          transform: `translateY(${emberY}px)`,
          opacity: emberOpacity,
        }}
      />
    </div>
  );
};

const MangekyoBurst: React.FC<{readonly active: boolean; readonly crowSize: number}> = ({
  active,
  crowSize,
}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();

  if (!active) return null;

  // Click cursor arrives at frame 4..10, triggers burst at frame 12 for 1.2s (36 frames)
  const clickStart = Math.round(0.35 * fps);
  const castFrame = frame - clickStart;
  const castDuration = Math.round(1.2 * fps);

  const cursorOpacity = interpolate(frame, [0, 3, clickStart + 1, clickStart + 5], [0, 1, 1, 0], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });
  const cursorScale = interpolate(frame, [clickStart - 2, clickStart + 1, clickStart + 5], [1, 0.84, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
  });

  const eyeLeft = 42 - crowSize * 0.248;
  const eyeBottom = -2 + crowSize * 0.777;
  const eyeSize = crowSize * 0.42;

  let mainScale = 0.15;
  let mainRot = -110;
  let mainOp = 0;

  let echoScale = 0.9;
  let echoRot = 0;
  let echoOp = 0;

  let rippleScale = 0.55;
  let rippleOp = 0;

  if (castFrame >= 0 && castFrame <= castDuration) {
    const p = castFrame / castDuration;
    if (p < 0.15) {
      const k = interpolate(p, [0, 0.15], [0, 1], {easing: GENJUTSU_EASE});
      mainScale = interpolate(k, [0, 1], [0.15, 1.06]);
      mainRot = interpolate(k, [0, 1], [-110, 0]);
      mainOp = k;
    } else if (p < 0.34) {
      const k = (p - 0.15) / 0.19;
      mainScale = interpolate(k, [0, 1], [1.06, 0.97]);
      mainRot = interpolate(k, [0, 1], [0, 36]);
      mainOp = interpolate(k, [0, 1], [1, 0.96]);
    } else if (p < 0.72) {
      const k = (p - 0.34) / 0.38;
      mainScale = interpolate(k, [0, 1], [0.97, 1.02]);
      mainRot = interpolate(k, [0, 1], [36, 120]);
      mainOp = interpolate(k, [0, 1], [0.96, 1]);
    } else {
      const k = (p - 0.72) / 0.28;
      mainScale = interpolate(k, [0, 1], [1.02, 1.16]);
      mainRot = interpolate(k, [0, 1], [120, 165]);
      mainOp = interpolate(k, [0, 1], [1, 0]);
    }

    const echoDuration = 1.05 * fps;
    if (castFrame <= echoDuration) {
      const ep = Math.min(1, castFrame / echoDuration);
      const ek = GENJUTSU_EASE(ep);
      echoScale = interpolate(ek, [0, 1], [0.9, 1.62]);
      echoRot = interpolate(ek, [0, 1], [0, -95]);
      echoOp = ep < 0.28 ? interpolate(ep, [0, 0.28], [0, 0.48]) : interpolate(ep, [0.28, 1], [0.48, 0]);
    }

    const rippleDelay = Math.round(0.09 * fps);
    const rippleDuration = Math.round(0.92 * fps);
    if (castFrame >= rippleDelay && castFrame <= rippleDelay + rippleDuration) {
      const rp = (castFrame - rippleDelay) / rippleDuration;
      const rk = GENJUTSU_EASE(rp);
      rippleScale = interpolate(rk, [0, 1], [0.55, 2.15]);
      rippleOp = rp < 0.2 ? interpolate(rp, [0, 0.2], [0, 0.85]) : interpolate(rp, [0.2, 1], [0.85, 0]);
    }
  }

  const eyeUrl = staticFile('itachi-mangekyo.svg');

  return (
    <>
      {/* Click cursor cue */}
      {cursorOpacity > 0 && (
        <svg
          width="16"
          height="16"
          viewBox="0 0 24 24"
          style={{
            position: 'absolute',
            left: 42 - crowSize * 0.42,
            bottom: -2 + crowSize * 0.45,
            zIndex: 25,
            opacity: cursorOpacity,
            transform: `scale(${cursorScale})`,
            filter: 'drop-shadow(0 2px 4px rgba(0,0,0,0.7))',
            pointerEvents: 'none',
          }}
        >
          <path
            d="M4 2l14 10-6 1.5 3.5 6.5-2.5 1.3-3.5-6.5-4.5 4.2z"
            fill="#fff5f2"
            stroke="#160c11"
            strokeWidth="1.6"
          />
        </svg>
      )}

      {/* Mangekyo 3-layer Genjutsu burst */}
      {castFrame >= 0 && castFrame <= castDuration && (
        <div
          style={{
            position: 'absolute',
            left: eyeLeft,
            bottom: eyeBottom,
            width: eyeSize,
            height: eyeSize,
            transform: 'translate(-50%, 50%)',
            zIndex: 14,
            pointerEvents: 'none',
          }}
        >
          {/* Tsukuyomi ripple ring */}
          <div
            style={{
              position: 'absolute',
              inset: 0,
              borderRadius: '50%',
              border: '1px solid rgba(236, 38, 60, 0.85)',
              boxShadow: 'inset 0 0 8px rgba(215, 16, 42, 0.45), 0 0 12px rgba(215, 16, 42, 0.35)',
              transform: `scale(${rippleScale})`,
              opacity: rippleOp,
            }}
          />
          {/* Counter-rotating afterimage */}
          <div
            style={{
              position: 'absolute',
              inset: 0,
              borderRadius: '50%',
              backgroundImage: `url("${eyeUrl}")`,
              backgroundSize: 'contain',
              backgroundRepeat: 'no-repeat',
              mixBlendMode: 'screen',
              transform: `scale(${echoScale}) rotate(${echoRot}deg)`,
              opacity: echoOp,
            }}
          />
          {/* Primary Mangekyo eye */}
          <div
            style={{
              position: 'absolute',
              inset: 0,
              borderRadius: '50%',
              backgroundImage: `url("${eyeUrl}")`,
              backgroundSize: 'contain',
              backgroundRepeat: 'no-repeat',
              boxShadow: '0 0 12px 2px rgba(225, 24, 48, 0.62), 0 0 22px rgba(170, 12, 32, 0.36)',
              transform: `scale(${mainScale}) rotate(${mainRot}deg)`,
              opacity: mainOp,
            }}
          />
        </div>
      )}
    </>
  );
};

export const ComposerStage: React.FC<StageMode> = ({
  crabState,
  crowState,
  focusMode,
  flameMode,
  mangekyoBurst = false,
}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();

  const sharinganRot =
    focusMode === 'animate'
      ? interpolate(frame, [0, Math.round(1.7 * fps)], [0, 360], {
          extrapolateLeft: 'clamp',
          extrapolateRight: 'clamp',
          easing: IGNITION_EASE,
        })
      : focusMode === 'held'
        ? 360
        : 0;
  const sharinganOpacity = focusMode === 'off' ? 0.8 : 1;
  const focusedBorder = focusMode !== 'off';

  const clickStart = Math.round(0.35 * fps);
  const castDuration = Math.round(1.2 * fps);
  const castProgress = mangekyoBurst
    ? interpolate(frame, [clickStart, clickStart + castDuration], [0, 1], {
        extrapolateLeft: 'clamp',
        extrapolateRight: 'clamp',
      })
    : 0;

  const crowSize = 76;

  return (
    <div
      style={{
        width: 470,
        transform: 'scale(2.2)',
        transformOrigin: 'center center',
        position: 'relative',
      }}
    >
      <div
        style={{
          position: 'relative',
          padding: '15px 1px 1px',
          borderRadius: 18,
          background: 'linear-gradient(115deg, #38212a, #251920 52%, #1c191e)',
          boxShadow: focusedBorder
            ? 'inset 0 0 0 1px #ec6773, 0 14px 34px rgba(0,0,0,0.65)'
            : 'inset 0 0 0 1px #974959, 0 14px 34px rgba(0,0,0,0.65)',
        }}
      >
        {/* Top rim crows & feathers */}
        <div
          style={{
            position: 'absolute',
            top: -15,
            left: '3%',
            width: '94%',
            height: 30,
            backgroundImage: `url("${staticFile('itachi-rim.svg')}")`,
            backgroundRepeat: 'no-repeat',
            backgroundPosition: 'center',
            backgroundSize: 'contain',
            opacity: focusedBorder ? 1 : 0.94,
            pointerEvents: 'none',
          }}
        />

        {/* Amaterasu flames behind eye */}
        <AmaterasuFlames mode={flameMode} />

        {/* Central Mangekyo Sharingan eye */}
        <div
          style={{
            position: 'absolute',
            top: -13,
            left: 'calc(50% - 13px)',
            width: 26,
            height: 26,
            zIndex: 31,
            borderRadius: '50%',
            backgroundColor: '#20191e',
            backgroundImage: `url("${staticFile('itachi-corner.svg')}")`,
            backgroundRepeat: 'no-repeat',
            backgroundPosition: 'center',
            backgroundSize: 'contain',
            boxShadow: focusedBorder ? '0 0 0 2px #20191e, 0 2px 6px #8b354950' : '0 0 0 2px #20191e',
            transform: `rotate(${sharinganRot}deg)`,
            opacity: sharinganOpacity,
          }}
        />

        {/* Toolbar row */}
        <div
          style={{
            display: 'flex',
            alignItems: 'center',
            gap: 6,
            padding: '5px 12px 7px',
            maxWidth: 'calc(100% - 148px)',
          }}
        >
          {['agy-kaze', 'main', 'Linux'].map((label) => (
            <span
              key={label}
              style={{
                fontSize: 11,
                lineHeight: 1.2,
                padding: '3px 9px',
                borderRadius: 999,
                backgroundColor: '#30262d',
                border: '1px solid #514048',
                color: '#f7efeb',
                fontFamily: 'system-ui, sans-serif',
              }}
            >
              {label} ▾
            </span>
          ))}
        </div>

        {/* Composer Card with perched Crow + Clawd */}
        <div
          style={{
            position: 'relative',
            background: 'linear-gradient(115deg, #1b181d, #151519)',
            borderRadius: '12px 12px 17px 17px',
            boxShadow: 'inset 0 1px rgba(255,255,255,0.05)',
            padding: '12px 14px',
            minHeight: 54,
          }}
        >
          {/* Mascot anchor (.ag-cs-crab) */}
          <div
            style={{
              position: 'absolute',
              right: 6,
              bottom: '100%',
              width: 104,
              height: 72,
              pointerEvents: 'none',
            }}
          >
            <CrowRig state={crowState} castProgress={castProgress} size={crowSize} />
            <MangekyoBurst active={mangekyoBurst} crowSize={crowSize} />
            <CrabSprite state={crabState} />
          </div>

          <div
            style={{
              color: '#c7bfcc',
              fontSize: 12,
              fontFamily: 'system-ui, sans-serif',
            }}
          >
            Ask Itachi &amp; Clawd…
          </div>
        </div>
      </div>
    </div>
  );
};
