"use client";

import { Again, Answer, Demo, Guess, Key, Numbers } from "@/components/Demo";
import { perDot } from "@/components/Pile";
import { Walk } from "@/components/Walk";
import { type Method, type Run, useRun } from "@/lib/run";
import { demos } from "@/lib/site";
import { exactPosition, PositionPile, positionRequest } from "./Position";
import styles from "./Race.module.css";

const lanes: { method: Method; name: string; words: string }[] = [
  {
    method: "Importance",
    name: "Importance sampling",
    words:
      "It makes up 20,000 positions from nothing, all over the place, and weighs each one by how well it explains the readings. Only about one in fifteen lands close enough to matter.",
  },
  {
    method: "MH",
    name: "Metropolis",
    words:
      "It holds on to one position and gets offered another, 20,000 times. It turns most of them down, which is what the flat stretches at the bottom are.",
  },
];

function Lane({ name, words, run }: { name: string; words: string; run: Run }) {
  return (
    <section className={styles.lane}>
      <h2>{name}</h2>
      <p>{words}</p>
      <PositionPile frames={run.frames} exact={exactPosition} />
      <Numbers run={run} exact={[exactPosition]} digits={3} />
      <Walk
        frames={run.frames}
        exact={exactPosition}
        label={`The latest guesses in order, from ${name}`}
      />
    </section>
  );
}

export function Race({ children }: { children?: React.ReactNode }) {
  const runs = {
    Importance: useRun(positionRequest("Importance")),
    MH: useRun(positionRequest("MH")),
  };
  const both: Run = {
    ...runs.Importance,
    error: runs.Importance.error ?? runs.MH.error,
    again: () => {
      runs.Importance.again();
      runs.MH.again();
    },
  };

  return (
    <Demo
      question={demos.race.question}
      words={
        <>
          <p>
            Here's the hidden position again, with the same twelve readings, worked out both ways at
            once. With only one thing to find they come out about even. Give them three and it's a
            different story, which is what the <a href="../mixture/">groups</a> are about.
          </p>
          <Again run={both} />
        </>
      }
      picture={
        <>
          <Key>
            <Guess>Each dot</Guess> is {perDot(1)} of the guesses it kept.{" "}
            <Answer>The red line</Answer> is the exact answer.
          </Key>
          <div className={styles.race}>
            {lanes.map(({ method, ...lane }) => (
              <Lane key={method} {...lane} run={runs[method]} />
            ))}
          </div>
        </>
      }
    >
      {children}
    </Demo>
  );
}
