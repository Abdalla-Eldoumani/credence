"use client";

import { useState } from "react";
import { Again, Answer, Demo, Guess, Key, Methods, Numbers } from "@/components/Demo";
import { Pile, perDot } from "@/components/Pile";
import { Path } from "@/components/Walk";
import { type Exact, position } from "@/lib/exact";
import { type Frame, type Method, useRun } from "@/lib/run";
import samples from "@/lib/samples.json";
import { demos } from "@/lib/site";

const { readings } = samples.localization.dataset;
export const exactPosition = position(readings, 5, 1);

export function positionRequest(method: Method) {
  return {
    method,
    dataset: { tag: "Localization" as const, readings },
    samples: samples.localization.samples,
  };
}

/** The pile for a hidden position, which the race shows twice. */
export function PositionPile({ frames, exact }: { frames: Frame[]; exact: Exact }) {
  return (
    <Pile
      frames={frames}
      exact={[exact]}
      from={2}
      to={4}
      stacks={50}
      ticks={[
        [2, "2"],
        [2.5, "2.5"],
        [3, "3"],
        [3.5, "3.5"],
        [4, "4"],
      ]}
      axis="position"
      readings={readings}
      label={`A pile of guesses for the position. The exact answer is ${exact.mean.toFixed(2)}, give or take ${exact.sd.toFixed(2)}.`}
    />
  );
}

export function Position({ children }: { children?: React.ReactNode }) {
  const [method, setMethod] = useState<Method>("Importance");
  const run = useRun(positionRequest(method));

  return (
    <Demo
      question={demos.localization.question}
      words={
        <>
          <p>
            The marks under the picture are the twelve readings. Any one of them could be out by 1
            or so, but together they pin the thing down to about {exactPosition.sd.toFixed(1)}.
          </p>
          <Methods method={method} onChange={setMethod} />
          <Again run={run} />
        </>
      }
      picture={
        <>
          <Key>
            <Guess>Each dot</Guess> is {perDot(1)} of the guesses it kept.{" "}
            <Answer>The red line</Answer> is the exact answer.
          </Key>
          <PositionPile frames={run.frames} exact={exactPosition} />
          <Numbers run={run} exact={[exactPosition]} digits={3} />
        </>
      }
    >
      {method === "MH" && <Path of="position" frames={run.frames} exact={exactPosition} />}
      {children}
    </Demo>
  );
}
