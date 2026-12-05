import {Composition} from 'remotion';
import {ItachiShowcase} from './ItachiShowcase';

export const RemotionRoot: React.FC = () => {
  return (
    <>
      <Composition
        id="ItachiCrowCrab"
        component={ItachiShowcase}
        durationInFrames={960}
        fps={60}
        width={1280}
        height={720}
        defaultProps={{
          title: 'agy-kaze · Itachi & Clawd',
        }}
      />
    </>
  );
};
