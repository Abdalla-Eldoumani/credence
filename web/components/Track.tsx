import { useId } from "react";
import type { Exact } from "@/lib/exact";
import type { Frame } from "@/lib/run";
import styles from "./Track.module.css";

const WIDTH = 800;
const HEIGHT = 320;
// One square is one step across and one unit up.
const SQUARE = 20;

const down = (y: number) => HEIGHT / 2 - y * SQUARE;

type Props = {
  frames: Frame[];
  exact: Exact[];
  readings: number[];
  label: string;
};

/** A moving target over time, with the readings, the guesses at every step and the exact path. */
export function Track({ frames, exact, readings, label }: Props) {
  const grid = useId();
  const across = (step: number) => ((step + 0.5) / readings.length) * WIDTH;
  const path = exact
    .slice(0, frames.length)
    .map((e, step) => `${across(step)},${down(e.mean).toFixed(1)}`)
    .join("L");

  return (
    <svg className={styles.track} viewBox={`0 0 ${WIDTH} ${HEIGHT}`} role="img" aria-label={label}>
      <defs>
        <pattern id={grid} width={5 * SQUARE} height={5 * SQUARE} patternUnits="userSpaceOnUse">
          {[1, 2, 3, 4].map((i) => (
            <path key={i} className={styles.fine} d={`M${i * SQUARE},0V100M0,${i * SQUARE}H100`} />
          ))}
          <path className={styles.coarse} d="M0,0V100M0,0H100" />
        </pattern>
      </defs>
      <rect width={WIDTH} height={HEIGHT} fill={`url(#${grid})`} />
      {frames.map((frame, step) => (
        <path
          // biome-ignore lint/suspicious/noArrayIndexKey: a frame is its place in the run
          key={step}
          className={styles.guesses}
          // A line of no length with round ends is a dot, so one path can hold a whole crowd.
          d={frame.draws
            .map(
              (y, i) =>
                `M${(across(step) + ((i * 7) % 13) - 6).toFixed(1)},${down(y).toFixed(1)}h0`,
            )
            .join("")}
        />
      ))}
      {frames.length > 0 && <path className={styles.exact} d={`M${path}`} />}
      {readings.slice(0, frames.length).map((reading, step) => (
        <circle
          // biome-ignore lint/suspicious/noArrayIndexKey: a reading is its place in time
          key={step}
          className={styles.reading}
          cx={across(step)}
          cy={down(reading)}
          r={5}
        />
      ))}
    </svg>
  );
}
