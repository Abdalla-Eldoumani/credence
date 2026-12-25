import { useId } from "react";
import type { Exact } from "@/lib/exact";
import { DRAWS, FRAMES, type Frame } from "@/lib/run";
import styles from "./Pile.module.css";

// A finished pile has 400 dots, however many unknowns share them.
const DOTS = 400;
const WIDTH = 800;

/** How many guesses a dot stands for. */
export const perDot = (unknowns: number) => (FRAMES * DRAWS * unknowns) / DOTS;

type Props = {
  frames: Frame[];
  exact: Exact[];
  /** What the axis covers, and how many stacks of dots stand on it. */
  from: number;
  to: number;
  stacks: number;
  ticks: [at: number, name: string][];
  axis: string;
  /** Measurements to mark under the axis. */
  readings?: number[];
  label: string;
};

/** Guesses stacked up where they fell, under the curve they should end up filling. */
export function Pile({ frames, exact, from, to, stacks, ticks, axis, readings, label }: Props) {
  const grid = useId();
  const dot = WIDTH / stacks;
  const across = (x: number) => ((x - from) / (to - from)) * WIDTH;
  // The height of the exact curve in dots, if DOTS of them were shared out by it.
  const share = (DOTS * (to - from)) / stacks / exact.length;
  const curve = (x: number) => share * exact.reduce((sum, e) => sum + e.density(x), 0);

  const xs = Array.from({ length: 321 }, (_, i) => from + ((to - from) * i) / 320);
  const rows = Math.ceil((Math.max(...xs.map(curve)) * 1.2) / 5) * 5;
  const height = rows * dot;
  const path = xs
    .map((x) => `${across(x).toFixed(1)},${(height - curve(x) * dot).toFixed(1)}`)
    .join("L");

  const counts = new Array<number>(stacks).fill(0);
  for (const frame of frames) {
    for (const x of frame.draws) {
      const stack = Math.floor(((x - from) / (to - from)) * stacks);
      if (stack >= 0 && stack < stacks) counts[stack]++;
    }
  }

  return (
    <div className={styles.pile}>
      <svg viewBox={`0 0 ${WIDTH} ${height}`} role="img" aria-label={label}>
        <defs>
          <pattern id={grid} width={5 * dot} height={5 * dot} patternUnits="userSpaceOnUse">
            {[1, 2, 3, 4].map((i) => (
              <path
                key={i}
                className={styles.fine}
                d={`M${i * dot},0V${5 * dot}M0,${i * dot}H${5 * dot}`}
              />
            ))}
            <path className={styles.coarse} d={`M0,0V${5 * dot}M0,0H${5 * dot}`} />
          </pattern>
        </defs>
        <rect width={WIDTH} height={height} fill={`url(#${grid})`} />
        {counts.map((count, stack) =>
          Array.from({ length: Math.round(count / perDot(exact.length)) }, (_, i) => (
            <circle
              // biome-ignore lint/suspicious/noArrayIndexKey: a dot is its place in the pile
              key={`${stack} ${i}`}
              className={styles.dot}
              cx={(stack + 0.5) * dot}
              cy={height - (i + 0.5) * dot}
              r={dot * 0.42}
            />
          )),
        )}
        <path className={styles.halo} d={`M${path}`} />
        <path className={styles.exact} d={`M${path}`} />
      </svg>
      <div className={styles.axis} aria-hidden="true">
        {readings?.map((reading, i) => (
          <i
            // biome-ignore lint/suspicious/noArrayIndexKey: two readings can be equal
            key={i}
            style={{ left: `${across(reading) / 8}%` }}
          />
        ))}
        {ticks.map(([at, name]) => (
          <span key={name} style={{ left: `${across(at) / 8}%` }}>
            {name}
          </span>
        ))}
      </div>
      <p className={styles.caption}>{axis}</p>
    </div>
  );
}
