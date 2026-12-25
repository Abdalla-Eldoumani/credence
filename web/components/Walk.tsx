import type { Exact } from "@/lib/exact";
import { DRAWS, type Frame } from "@/lib/run";
import styles from "./Walk.module.css";

const WIDTH = 800;
const HEIGHT = 140;
const SHOWN = 4 * DRAWS;

type Props = { frames: Frame[]; exact: Exact; label: string };

/** The latest guesses in the order they came, against the exact answer. */
export function Walk({ frames, exact, label }: Props) {
  const down = (y: number) => HEIGHT / 2 - ((y - exact.mean) / (4 * exact.sd)) * (HEIGHT / 2);
  const guesses = frames.flatMap((frame) => frame.draws).slice(-SHOWN);
  const path = guesses
    .map((y, i) => `${((i / SHOWN) * WIDTH).toFixed(1)},${down(y).toFixed(1)}`)
    .join("L");

  return (
    <svg className={styles.walk} viewBox={`0 0 ${WIDTH} ${HEIGHT}`} role="img" aria-label={label}>
      <path className={styles.exact} d={`M0,${HEIGHT / 2}H${WIDTH}`} />
      {path && <path className={styles.guesses} d={`M${path}`} />}
    </svg>
  );
}

type PathProps = { of: string; frames: Frame[]; exact: Exact };

/** A walk with its explanation, for the pages that show one chain. */
export function Path({ of, frames, exact }: PathProps) {
  return (
    <section>
      <h2>The path it took</h2>
      <p>
        This is the {of} it was holding, step by step. Flat stretches are where it turned down every
        offer and stayed put.
      </p>
      <Walk frames={frames} exact={exact} label={`The latest ${of}s it held, in order`} />
    </section>
  );
}
