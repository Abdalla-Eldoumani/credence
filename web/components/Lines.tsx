import { type KeyboardEvent, type PointerEvent, useId, useRef, useState } from "react";
import type { Exact } from "@/lib/exact";
import type { Frame } from "@/lib/run";
import styles from "./Lines.module.css";

const WIDTH = 800;
const HEIGHT = 500;
const X = 6;
const Y = 12;

type Point = [number, number];

const across = (x: number) => ((x + X) / (2 * X)) * WIDTH;
const down = (y: number) => ((Y - y) / (2 * Y)) * HEIGHT;
const within = (value: number, limit: number) => Math.max(-limit, Math.min(limit, value));

type Props = {
  frames: Frame[];
  exact: Exact;
  points: Point[];
  /** Left out when the points can't be moved. */
  onMove?: (index: number, to: Point) => void;
  label: string;
};

/** The points, the lines guessed for them lately, and the exact one. */
export function Lines({ frames, exact, points, onMove, label }: Props) {
  const grid = useId();
  const svg = useRef<SVGSVGElement>(null);
  // Moving a point starts a new run, so a drag only counts once it's let go.
  const [held, setHeld] = useState<{ index: number; at: Point } | null>(null);
  const guesses = frames.slice(-4).flatMap((frame) => frame.draws);

  const under = (event: PointerEvent): Point => {
    const box = (svg.current as SVGSVGElement).getBoundingClientRect();
    const x = ((event.clientX - box.left) / box.width) * 2 * X - X;
    const y = Y - ((event.clientY - box.top) / box.height) * 2 * Y;
    return [within(x, X), within(y, Y)];
  };

  const nudge = (event: KeyboardEvent, index: number, [x, y]: Point) => {
    const steps: Record<string, Point> = {
      ArrowLeft: [-0.5, 0],
      ArrowRight: [0.5, 0],
      ArrowUp: [0, 0.5],
      ArrowDown: [0, -0.5],
    };
    const step = steps[event.key];
    if (!step) return;
    event.preventDefault();
    onMove?.(index, [within(x + step[0], X), within(y + step[1], Y)]);
  };

  return (
    <svg
      ref={svg}
      className={styles.lines}
      viewBox={`0 0 ${WIDTH} ${HEIGHT}`}
      role={onMove ? "group" : "img"}
      aria-label={label}
    >
      <defs>
        <pattern id={grid} width={WIDTH / 12} height={HEIGHT / 8} patternUnits="userSpaceOnUse">
          <path className={styles.grid} d={`M0,0V${HEIGHT / 8}M0,0H${WIDTH / 12}`} />
        </pattern>
      </defs>
      <rect width={WIDTH} height={HEIGHT} fill={`url(#${grid})`} />
      <path className={styles.axes} d={`M${across(0)},0V${HEIGHT}M0,${down(0)}H${WIDTH}`} />
      {guesses.map((w, i) => (
        <line
          // biome-ignore lint/suspicious/noArrayIndexKey: two guesses can be equal
          key={i}
          className={styles.guess}
          x1={0}
          y1={down(-X * w)}
          x2={WIDTH}
          y2={down(X * w)}
        />
      ))}
      <line
        className={styles.exact}
        x1={0}
        y1={down(-X * exact.mean)}
        x2={WIDTH}
        y2={down(X * exact.mean)}
      />
      {points.map((point, index) => {
        const [x, y] = held?.index === index ? held.at : point;
        const dot = <circle className={styles.point} cx={across(x)} cy={down(y)} r={8} />;
        // biome-ignore lint/suspicious/noArrayIndexKey: a point is its place in the list
        if (!onMove) return <g key={index}>{dot}</g>;
        return (
          // biome-ignore lint/a11y/useSemanticElements: SVG has no button of its own
          <g
            // biome-ignore lint/suspicious/noArrayIndexKey: a point is its place in the list
            key={index}
            className={styles.handle}
            role="button"
            tabIndex={0}
            aria-label={`Point ${index + 1} at ${x.toFixed(1)}, ${y.toFixed(1)}. The arrow keys move it.`}
            onKeyDown={(event) => nudge(event, index, [x, y])}
            onPointerDown={(event) => {
              event.currentTarget.setPointerCapture(event.pointerId);
              setHeld({ index, at: [x, y] });
            }}
            onPointerMove={(event) => held && setHeld({ index, at: under(event) })}
            onPointerUp={() => {
              if (held) onMove(held.index, held.at);
              setHeld(null);
            }}
            onPointerCancel={() => setHeld(null)}
          >
            <circle className={styles.reach} cx={across(x)} cy={down(y)} r={24} />
            {dot}
          </g>
        );
      })}
    </svg>
  );
}
