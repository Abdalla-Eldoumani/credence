import type { ReactNode } from "react";
import type { Exact } from "@/lib/exact";
import { live, type Method, type Run } from "@/lib/run";
import { runItYourself } from "@/lib/site";
import styles from "./Demo.module.css";

type Props = {
  question: string;
  /** What the run is doing, in words anyone can follow. */
  words: ReactNode;
  picture: ReactNode;
  children?: ReactNode;
};

/** One question, the run that's answering it, and whatever there is to say below. */
export function Demo({ question, words, picture, children }: Props) {
  return (
    <main className={styles.demo}>
      <h1>{question}</h1>
      <div className={styles.picture}>{picture}</div>
      <div className={styles.words}>{words}</div>
      {children && <div className={styles.below}>{children}</div>}
    </main>
  );
}

/** What the marks in a picture mean. */
export function Key({ children }: { children: ReactNode }) {
  return <p className={styles.key}>{children}</p>;
}

export function Guess({ children }: { children: ReactNode }) {
  return <span className={styles.guess}>{children}</span>;
}

export function Answer({ children }: { children: ReactNode }) {
  return <span className={styles.answer}>{children}</span>;
}

const about: Record<Method, string> = {
  Importance:
    "It makes up every guess from nothing, then weighs each one by how well it explains the data. The bad ones end up weighing next to nothing.",
  MH: "It holds on to one guess and keeps getting offered another. It always takes a better one and sometimes takes a worse one, so it spends its time where the good guesses are. The first few only show where it started, so the answer leaves them out.",
};

type MethodsProps = { method: Method; onChange: (method: Method) => void };

export function Methods({ method, onChange }: MethodsProps) {
  return (
    <fieldset className={styles.methods}>
      <legend>How it guesses</legend>
      {(["Importance", "MH"] as const).map((each) => (
        <label key={each}>
          <input
            type="radio"
            name="method"
            checked={method === each}
            onChange={() => onChange(each)}
          />
          {each === "MH" ? "Metropolis" : "Importance sampling"}
        </label>
      ))}
      <p>{about[method]}</p>
    </fieldset>
  );
}

type NumbersProps = { run: Run; exact: Exact[]; digits: number };

/** The run in figures, with the exact answer next to its own. Dashes until it has one. */
export function Numbers({ run, exact, digits }: NumbersProps) {
  const last = run.frames.at(-1);
  const count = (n: number) => Math.round(n).toLocaleString("en-CA");
  const answer = (means: number[], sds: number[]) => (
    <dd>
      {means.map((mean) => mean.toFixed(digits)).join(", ")}
      <small>give or take {sds[0].toFixed(digits)}</small>
    </dd>
  );
  return (
    <dl className={styles.numbers}>
      <div className={styles.guess}>
        <dt>Its answer</dt>
        {last ? answer(last.means, last.sds) : <dd>--</dd>}
      </div>
      <div className={styles.answer}>
        <dt>Exact answer</dt>
        {answer(
          exact.map((e) => e.mean),
          exact.map((e) => e.sd),
        )}
      </div>
      <div>
        <dt>Guesses so far</dt>
        <dd>{last ? count(last.samples) : "--"}</dd>
      </div>
      <div>
        {last?.acceptanceRate != null ? (
          <>
            <dt>Offers it took</dt>
            <dd>{count(last.acceptanceRate * last.samples)}</dd>
          </>
        ) : (
          <>
            <dt>Guesses that count</dt>
            <dd>{last?.effectiveSampleSize ? count(last.effectiveSampleSize) : "--"}</dd>
          </>
        )}
      </div>
    </dl>
  );
}

/** Start over, or what went wrong, and where the run came from. */
export function Again({ run, editable = false }: { run: Run; editable?: boolean }) {
  return (
    <div className={styles.again}>
      {run.error && <p role="alert">{run.error}</p>}
      <button type="button" onClick={run.again}>
        {run.error ? "Try again" : live ? "Run it again" : "Play it again"}
      </button>
      {!live && (
        <p>
          This is a recorded run{editable && " of the sample data"}.{" "}
          <a href={runItYourself}>Run the engine</a> yourself{" "}
          {editable ? "to change it" : "for a new one"}.
        </p>
      )}
    </div>
  );
}
