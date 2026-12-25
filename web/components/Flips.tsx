import styles from "./Flips.module.css";

type Props = {
  flips: boolean[];
  /** Left out when the flips can't be changed. */
  onChange?: (flips: boolean[]) => void;
};

/** The coin flips in a row, H or T. */
export function Flips({ flips, onChange }: Props) {
  const heads = flips.filter(Boolean).length;
  if (!onChange) {
    return (
      <div
        className={styles.flips}
        role="img"
        aria-label={`${heads} heads in ${flips.length} flips`}
      >
        {flips.map((isHeads, i) => (
          // biome-ignore lint/suspicious/noArrayIndexKey: a flip is its place in the row
          <span key={i} className={isHeads ? styles.heads : styles.tails}>
            {isHeads ? "H" : "T"}
          </span>
        ))}
      </div>
    );
  }
  return (
    <div>
      <div className={styles.flips}>
        {flips.map((isHeads, i) => (
          <button
            // biome-ignore lint/suspicious/noArrayIndexKey: a flip is its place in the row
            key={i}
            type="button"
            className={isHeads ? styles.heads : styles.tails}
            aria-label={`Flip ${i + 1} is ${isHeads ? "heads" : "tails"}. Turn it over.`}
            onClick={() => onChange(flips.map((flip, j) => (j === i ? !flip : flip)))}
          >
            {isHeads ? "H" : "T"}
          </button>
        ))}
      </div>
      <p className={styles.edit}>
        Click a flip to turn it over, or{" "}
        <button type="button" onClick={() => onChange([...flips, true])}>
          add heads
        </button>
        ,{" "}
        <button type="button" onClick={() => onChange([...flips, false])}>
          add tails
        </button>{" "}
        or{" "}
        <button type="button" onClick={() => onChange(flips.slice(0, -1))}>
          take one away
        </button>
        .
      </p>
    </div>
  );
}
