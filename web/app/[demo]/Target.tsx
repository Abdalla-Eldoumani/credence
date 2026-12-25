"use client";

import { Again, Answer, Demo, Guess, Key, Numbers } from "@/components/Demo";
import { Track } from "@/components/Track";
import { target } from "@/lib/exact";
import { useRun } from "@/lib/run";
import samples from "@/lib/samples.json";
import { demos } from "@/lib/site";

const { observations } = samples.tracking.dataset;
const exact = target(observations);

export function Target({ children }: { children?: React.ReactNode }) {
  const run = useRun({
    method: "Importance",
    dataset: { tag: "Tracking", observations },
    samples: samples.tracking.samples,
  });
  const step = Math.max(1, run.frames.length);

  return (
    <Demo
      question={demos.tracking.question}
      words={
        <>
          <p>
            The computer carries {samples.tracking.samples.toLocaleString("en-CA")} guesses along
            with it. At every step they all move a bit, the way the target might have, and the ones
            that fit the new reading push out the ones that don't. That's a particle filter.
          </p>
          <p>
            It trusts its own guesses and the new reading about equally, so it lags a little when
            the target turns around. So does the exact answer.
          </p>
          <Again run={run} />
        </>
      }
      picture={
        <>
          <Key>
            Black dots are the readings, one per step from left to right.{" "}
            <Guess>The blue cloud</Guess> is where the guesses are and <Answer>the red line</Answer>{" "}
            is the exact answer.
          </Key>
          <Track
            frames={run.frames}
            exact={exact}
            readings={observations}
            label={`Guesses following a moving target over ${observations.length} steps, close to the exact path.`}
          />
          <Numbers run={run} exact={[exact[step - 1]]} digits={2} />
        </>
      }
    >
      {children}
    </Demo>
  );
}
