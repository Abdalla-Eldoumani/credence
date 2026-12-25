"use client";

import { useState } from "react";
import { Again, Answer, Demo, Guess, Key, Methods, Numbers } from "@/components/Demo";
import { Pile, perDot } from "@/components/Pile";
import { position } from "@/lib/exact";
import { type Method, useRun } from "@/lib/run";
import samples from "@/lib/samples.json";
import { demos } from "@/lib/site";

const { mixturePoints } = samples.mixture.dataset;

// The groups are so far apart that each middle can be worked out from its own five numbers.
const exact = [0, 5, 10].map((i) => position(mixturePoints.slice(i, i + 5), 10, 0.7));

export function Groups({ children }: { children?: React.ReactNode }) {
  const [method, setMethod] = useState<Method>("Importance");
  const run = useRun({
    method,
    dataset: { tag: "Mixture", mixturePoints },
    samples: samples.mixture.samples,
  });
  const last = run.frames.at(-1);
  const count = (n: number) => Math.round(n).toLocaleString("en-CA");

  return (
    <Demo
      question={demos.mixture.question}
      words={
        <>
          <p>
            The marks under the picture are the numbers. Nobody says which group each one came from,
            so all three middles have to be guessed at once.
          </p>
          <Methods method={method} onChange={setMethod} />
          {run.done && last?.effectiveSampleSize != null && (
            <p>
              Three unknowns are already a lot for this method. Out of {count(last.samples)} guesses
              only about {count(last.effectiveSampleSize)} ended up counting.
            </p>
          )}
          {run.done && last?.acceptanceRate != null && (
            <p>
              It changes one middle at a time and leaves the other two alone, so it took{" "}
              {count(last.acceptanceRate * last.samples)} of the {count(last.samples)} offers.
              Importance sampling has to get all three right in one go.
            </p>
          )}
          <Again run={run} />
        </>
      }
      picture={
        <>
          <Key>
            <Guess>Each dot</Guess> is {perDot(3)} of the guesses it kept.{" "}
            <Answer>The red line</Answer> is the exact answer.
          </Key>
          <Pile
            frames={run.frames}
            exact={exact}
            from={-8}
            to={7}
            stacks={100}
            ticks={[
              [-8, "-8"],
              [-6, "-6"],
              [-4, "-4"],
              [-2, "-2"],
              [0, "0"],
              [2, "2"],
              [4, "4"],
              [6, "6"],
              [7, ""],
            ]}
            axis="middle of a group"
            readings={mixturePoints}
            label={`Three piles of guesses, one for each middle. The exact answers are ${exact.map((e) => e.mean.toFixed(2)).join(", ")}.`}
          />
          <Numbers run={run} exact={exact} digits={2} />
        </>
      }
    >
      {children}
    </Demo>
  );
}
