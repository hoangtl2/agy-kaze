import React from 'react';
import {
  AbsoluteFill,
  Easing,
  Img,
  Sequence,
  interpolate,
  staticFile,
  useCurrentFrame,
  useVideoConfig,
} from 'remotion';
import {ComposerStage, StageMode} from './ComposerStage';

export type ShowcaseProps = {
  readonly title: string;
};

type SceneSpec = {
  readonly id: string;
  readonly tag: string;
  readonly heading: string;
  readonly shortLabel: string;
  readonly startSec: number;
  readonly durSec: number;
  readonly mode: StageMode;
};

const SCENES: readonly SceneSpec[] = [
  {
    id: 'focus-amaterasu',
    tag: '01 · FOCUS',
    heading: 'Sharingan & Amaterasu',
    shortLabel: 'Focus',
    startSec: 0,
    durSec: 2.5,
    mode: {crabState: 'idle', crowState: 'idle', focusMode: 'animate', flameMode: 'ignite'},
  },
  {
    id: 'thinking',
    tag: '02 · THINKING',
    heading: 'Tsukuyomi Focus',
    shortLabel: 'Thinking',
    startSec: 2.5,
    durSec: 2.7,
    mode: {crabState: 'thinking', crowState: 'thinking', focusMode: 'held', flameMode: 'smolder'},
  },
  {
    id: 'typing',
    tag: '03 · TYPING',
    heading: '60fps Wingbeat',
    shortLabel: 'Typing',
    startSec: 5.2,
    durSec: 3.0,
    mode: {crabState: 'typing', crowState: 'typing', focusMode: 'held', flameMode: 'off'},
  },
  {
    id: 'happy',
    tag: '04 · HAPPY',
    heading: 'Mission Complete',
    shortLabel: 'Happy',
    startSec: 8.2,
    durSec: 2.4,
    mode: {crabState: 'happy', crowState: 'happy', focusMode: 'held', flameMode: 'off'},
  },
  {
    id: 'sleep-error',
    tag: '05 · SLEEP → ERROR',
    heading: 'Slumber & Alert',
    shortLabel: 'Sleep / Error',
    startSec: 10.6,
    durSec: 2.4,
    mode: {crabState: 'sleeping', crowState: 'sleeping', focusMode: 'off', flameMode: 'off'},
  },
  {
    id: 'tsukuyomi-burst',
    tag: '06 · CLICK CROW',
    heading: 'Mangekyo Genjutsu',
    shortLabel: 'Tsukuyomi',
    startSec: 13.0,
    durSec: 3.0,
    mode: {
      crabState: 'tickle',
      crowState: 'tickle',
      focusMode: 'held',
      flameMode: 'off',
      mangekyoBurst: true,
    },
  },
];

const SceneHeader: React.FC<{
  readonly tag: string;
  readonly heading: string;
  readonly mainTitle: string;
}> = ({tag, heading, mainTitle}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();

  const enterOpacity = interpolate(frame, [0, Math.round(0.22 * fps)], [0, 1], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
    easing: Easing.bezier(0.23, 1, 0.32, 1),
  });
  const enterY = interpolate(frame, [0, Math.round(0.24 * fps)], [12, 0], {
    extrapolateLeft: 'clamp',
    extrapolateRight: 'clamp',
    easing: Easing.bezier(0.23, 1, 0.32, 1),
  });

  return (
    <div
      style={{
        position: 'absolute',
        top: 56,
        left: 80,
        right: 80,
        display: 'flex',
        flexDirection: 'column',
        gap: 10,
        opacity: enterOpacity,
        transform: `translateY(${enterY}px)`,
      }}
    >
      <div style={{display: 'flex', alignItems: 'center', justifyContent: 'space-between'}}>
        <span
          style={{
            fontSize: 17,
            fontWeight: 700,
            letterSpacing: '0.14em',
            color: '#ffa6ae',
            fontFamily: 'system-ui, sans-serif',
          }}
        >
          {tag}
        </span>
        <span
          style={{
            fontSize: 16,
            fontWeight: 600,
            color: '#cdbec2',
            fontFamily: 'system-ui, sans-serif',
          }}
        >
          {mainTitle}
        </span>
      </div>
      <div
        style={{
          fontSize: 52,
          fontWeight: 800,
          lineHeight: 1.1,
          color: '#f7efeb',
          fontFamily: 'system-ui, sans-serif',
        }}
      >
        {heading}
      </div>
    </div>
  );
};

const Scene5SplitStage: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();
  const splitFrame = Math.round(1.2 * fps);

  if (frame < splitFrame) {
    return (
      <ComposerStage
        crabState="sleeping"
        crowState="sleeping"
        focusMode="off"
        flameMode="off"
      />
    );
  }
  return (
    <Sequence from={splitFrame} layout="none">
      <ComposerStage
        crabState="error"
        crowState="error"
        focusMode="held"
        flameMode="flare"
      />
    </Sequence>
  );
};

const BottomProgress: React.FC = () => {
  const frame = useCurrentFrame();
  const {fps, durationInFrames} = useVideoConfig();

  return (
    <div
      style={{
        position: 'absolute',
        bottom: 36,
        left: 80,
        right: 80,
        display: 'grid',
        gridTemplateColumns: 'repeat(6, 1fr)',
        gap: 10,
      }}
    >
      {SCENES.map((scene) => {
        const startF = Math.round(scene.startSec * fps);
        const endF = Math.min(durationInFrames, Math.round((scene.startSec + scene.durSec) * fps));
        const active = frame >= startF && frame < endF;
        const fill = interpolate(frame, [startF, endF], [0, 100], {
          extrapolateLeft: 'clamp',
          extrapolateRight: 'clamp',
        });
        return (
          <div key={scene.id} style={{display: 'flex', flexDirection: 'column', gap: 6}}>
            <div
              style={{
                height: 4,
                borderRadius: 99,
                backgroundColor: 'rgba(255,255,255,0.14)',
                overflow: 'hidden',
              }}
            >
              <div
                style={{
                  width: `${fill}%`,
                  height: '100%',
                  backgroundColor: active ? '#ef5264' : '#9c5260',
                }}
              />
            </div>
            <span
              style={{
                fontSize: 13,
                fontWeight: active ? 700 : 500,
                color: active ? '#f7efeb' : '#9e8f94',
                fontFamily: 'system-ui, sans-serif',
              }}
            >
              {scene.shortLabel}
            </span>
          </div>
        );
      })}
    </div>
  );
};

export const ItachiShowcase: React.FC<ShowcaseProps> = ({title}) => {
  const {fps} = useVideoConfig();

  return (
    <AbsoluteFill style={{backgroundColor: '#120d11', overflow: 'hidden'}}>
      <Img
        src={staticFile('itachi.webp')}
        style={{
          position: 'absolute',
          inset: 0,
          width: '100%',
          height: '100%',
          objectFit: 'cover',
          opacity: 0.34,
        }}
      />
      <AbsoluteFill
        style={{
          background:
            'radial-gradient(ellipse 75% 65% at 50% 62%, rgba(28, 16, 22, 0.55) 0%, rgba(14, 10, 14, 0.92) 100%)',
        }}
      />

      {SCENES.map((scene) => {
        const from = Math.round(scene.startSec * fps);
        const dur = Math.round(scene.durSec * fps);
        return (
          <Sequence key={scene.id} from={from} durationInFrames={dur}>
            <SceneHeader
              tag={scene.tag}
              heading={scene.heading}
              mainTitle={title}
            />
            <AbsoluteFill
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                paddingTop: 110,
              }}
            >
              {scene.id === 'sleep-error' ? (
                <Scene5SplitStage />
              ) : (
                <ComposerStage {...scene.mode} />
              )}
            </AbsoluteFill>
          </Sequence>
        );
      })}

      <BottomProgress />
    </AbsoluteFill>
  );
};
