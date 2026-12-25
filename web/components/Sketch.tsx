import type { ReactNode } from "react";
import { type Exact, position, slope, target } from "@/lib/exact";
import samples from "@/lib/samples.json";
import type { DemoName } from "@/lib/site";
import styles from "./Sketch.module.css";

const WIDTH = 200;
const HEIGHT = 64;

const readings = samples.localization.dataset.readings;
const points = samples.regression.dataset.points as [number, number][];
const steps = samples.tracking.dataset.observations;
const numbers = samples.mixture.dataset.mixturePoints;

/** A curve standing on its data, between two ends of an axis. */
function Hill({
  exact,
  data,
  from,
  to,
}: {
  exact: Exact[];
  data: number[];
  from: number;
  to: number;
}) {
  const across = (x: number) => ((x - from) / (to - from)) * WIDTH;
  const xs = Array.from({ length: 101 }, (_, i) => from + ((to - from) * i) / 100);
  const ys = xs.map((x) => exact.reduce((sum, e) => sum + e.density(x), 0));
  const top = Math.max(...ys);
  const curve = xs.map((x, i) => `${across(x)},${(52 - (ys[i] / top) * 46).toFixed(1)}`).join("L");
  return (
    <>
      <path className={styles.answer} d={`M${curve}`} />
      <path
        className={styles.marks}
        d={data.map((x) => `M${across(x).toFixed(1)},56V${HEIGHT}`).join("")}
      />
    </>
  );
}

const dots = (at: [number, number][]) => (
  <path
    className={styles.dots}
    d={at.map(([x, y]) => `M${x.toFixed(1)},${y.toFixed(1)}h0`).join("")}
  />
);

const hidden = [position(readings, 5, 1)];

// 16 across and 3.2 up for each unit, so the line rises this much over 90.
const rise = (slope(points, 3, 1).mean * 3.2 * 90) / 16;

const sketches: Record<Exclude<DemoName, "coin">, ReactNode> = {
  regression: (
    <>
      <path className={styles.answer} d={`M10,${32 + rise}L190,${32 - rise}`} />
      {dots(points.map(([x, y]) => [100 + x * 16, 32 - y * 3.2]))}
    </>
  ),
  localization: <Hill exact={hidden} data={readings} from={2} to={4} />,
  race: (
    <>
      <Hill exact={hidden} data={readings} from={2} to={6} />
      <Hill exact={hidden} data={readings} from={0} to={4} />
    </>
  ),
  tracking: (
    <>
      <path
        className={styles.answer}
        d={`M${target(steps)
          .map((e, i) => `${i * 5 + 2.5},${(32 - e.mean * 5).toFixed(1)}`)
          .join("L")}`}
      />
      {dots(steps.map((y, i) => [i * 5 + 2.5, 32 - y * 5]))}
    </>
  ),
  mixture: (
    <Hill
      exact={[0, 5, 10].map((i) => position(numbers.slice(i, i + 5), 10, 0.7))}
      data={numbers}
      from={-8}
      to={7}
    />
  ),
};

/** A question in miniature, with its data in black and the exact answer in red. */
export function Sketch({ demo }: { demo: keyof typeof sketches }) {
  return (
    <svg className={styles.sketch} viewBox={`0 0 ${WIDTH} ${HEIGHT}`} aria-hidden="true">
      {sketches[demo]}
    </svg>
  );
}
