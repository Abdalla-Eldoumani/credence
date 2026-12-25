"use client";

import { useState } from "react";
import { Again, Answer, Demo, Guess, Key, Methods, Numbers } from "@/components/Demo";
import { Lines } from "@/components/Lines";
import { Path } from "@/components/Walk";
import { slope } from "@/lib/exact";
import { live, type Method, useRun } from "@/lib/run";
import samples from "@/lib/samples.json";
import { demos } from "@/lib/site";

const start = samples.regression.dataset.points as [number, number][];

export function Line({ children }: { children?: React.ReactNode }) {
  const [method, setMethod] = useState<Method>("Importance");
  const [points, setPoints] = useState(start);
  const run = useRun({
    method,
    dataset: { tag: "Regression", points },
    samples: samples.regression.samples,
  });
  const exact = slope(points, 3, 1);

  return (
    <Demo
      question={demos.regression.question}
      words={
        <>
          <p>
            Every line here goes through the middle, so there's only a slope to find. The computer
            tries {samples.regression.samples.toLocaleString("en-CA")} of them and keeps the ones
            that pass close to the points.
          </p>
          {live && <p>Drag a point, or move it with the arrow keys, and it starts over.</p>}
          <Methods method={method} onChange={setMethod} />
          <Again run={run} editable />
        </>
      }
      picture={
        <>
          <Key>
            <Guess>The fan</Guess> is 240 of the guesses it kept. <Answer>The red line</Answer> is
            the exact answer.
          </Key>
          <Lines
            frames={run.frames}
            exact={exact}
            points={points}
            onMove={
              live
                ? (index, to) => setPoints(points.map((p, i) => (i === index ? to : p)))
                : undefined
            }
            label={`${points.length} points with a fan of guessed lines through them. The exact slope is ${exact.mean.toFixed(2)}, give or take ${exact.sd.toFixed(2)}.`}
          />
          <Numbers run={run} exact={[exact]} digits={3} />
        </>
      }
    >
      {method === "MH" && <Path of="slope" frames={run.frames} exact={exact} />}
      {children}
    </Demo>
  );
}
