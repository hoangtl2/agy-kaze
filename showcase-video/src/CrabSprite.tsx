import React from 'react';
import {useCurrentFrame, useVideoConfig} from 'remotion';
import {CRAB_FRAME_MS, CRAB_GUTTER, CRAB_SHEETS, CRAB_SHEET_URLS, CrabState} from './crabData';

type Props = {
  readonly state: CrabState;
};

export const CrabSprite: React.FC<Props> = ({state}) => {
  const frame = useCurrentFrame();
  const {fps} = useVideoConfig();

  const sheet = CRAB_SHEETS[state];
  const urls = CRAB_SHEET_URLS[state];
  const cols = 8;
  const cw = sheet.box[2] + CRAB_GUTTER * 2;
  const ch = sheet.box[3] + CRAB_GUTTER * 2;
  const stripH = ch * Math.ceil(sheet.frames / cols);

  const elapsedMs = (frame / fps) * 1000;
  const spriteFrame = Math.floor(elapsedMs / CRAB_FRAME_MS) % sheet.frames;
  const offsetX = -((spriteFrame % cols) * cw + CRAB_GUTTER) * 2;
  const offsetY = -(Math.floor(spriteFrame / cols) * ch + CRAB_GUTTER) * 2;

  return (
    <div
      style={{
        position: 'absolute',
        left: sheet.box[0] * 2,
        top: sheet.box[1] * 2,
        width: sheet.box[2] * 2,
        height: sheet.box[3] * 2,
        overflow: 'hidden',
        filter: 'drop-shadow(0 2px 6px rgba(176, 34, 54, 0.28))',
      }}
    >
      <div
        style={{
          position: 'relative',
          width: cw * cols * 2,
          height: stripH * 2,
          backgroundImage: `url("${urls.body}")`,
          backgroundRepeat: 'no-repeat',
          backgroundSize: `${cw * cols * 2}px auto`,
          imageRendering: 'pixelated',
          transform: `translate(${offsetX}px, ${offsetY}px)`,
        }}
      >
        <div
          style={{
            position: 'absolute',
            inset: 0,
            backgroundColor: '#e2b8be',
            WebkitMaskImage: `url("${urls.ink}")`,
            maskImage: `url("${urls.ink}")`,
            WebkitMaskRepeat: 'no-repeat',
            maskRepeat: 'no-repeat',
            WebkitMaskPosition: '0 0',
            maskPosition: '0 0',
            WebkitMaskSize: '100% 100%',
            maskSize: '100% 100%',
            imageRendering: 'pixelated',
          }}
        />
      </div>
    </div>
  );
};
