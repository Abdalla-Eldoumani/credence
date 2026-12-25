"use client";

import { useState } from "react";
import { Again, Answer, Demo, Guess, Key, Methods, Numbers } from "@/components/Demo";
import { Flips } from "@/components/Flips";
import { Pile, perDot } from "@/components/Pile";
import { coin } from "@/lib/exact";
import { live, type Method, useRun } from "@/lib/run";
import samples from "@/lib/samples.json";
import { demos } from "@/lib/site";

const count = (n: number, thing: string) => `${n} ${thing}${n === 1 ? "" : "s"}`;

/** Also the front page, which leaves out the parts you can change. */
export function Coin({ brief = false, children }: { brief?: boolean; children?: React.ReactNode }) {
  const [method, setMethod] = useState<Method>("Importance");
  const [flips, setFlips] = useState(samples.coin.dataset.flips);
  const run = useRun({
    method,
    dataset: { tag: "Coin", flips },
    samples: samples.coin.samples,
  });
  const exact = coin(flips);
  const heads = flips.filter(Boolean).length;
  const editable = live && !brief;

  return (
    <Demo
      question={
        heads === 7 && flips.length === 11
          ? demos.coin.question
          : `A coin landed heads ${count(heads, "time")} in ${count(flips.length, "flip")}. How often does it really land heads?`
      }
      words={
        <>
          <p>
            The computer can't see the coin, so it guesses. It makes up{" "}
            {samples.coin.samples.toLocaleString("en-CA")} coins, from ones that never land heads to
            ones that always do, and keeps the ones that fit these flips.
          </p>
          <Flips flips={flips} onChange={editable ? setFlips : undefined} />
          {brief ? (
            <p>
              A fair coin would sit in the middle. About a fifth of the pile is there or to the left
              of it, so 11 flips can't rule one out.
            </p>
          ) : (
            <Methods method={method} onChange={setMethod} />
          )}
          <Again run={run} editable />
        </>
      }
      picture={
        <>
          <Key>
            <Guess>Each dot</Guess> is {perDot(1)} of the guesses it kept.{" "}
            <Answer>The red line</Answer> is the exact answer, which the dots don't know about.
          </Key>
          <Pile
            frames={run.frames}
            exact={[exact]}
            from={0}
            to={1}
            stacks={50}
            ticks={[
              [0, "never"],
              [0.25, "a quarter"],
              [0.5, "half the time"],
              [0.75, "three quarters"],
              [1, "always"],
            ]}
            axis="how often the coin lands heads"
            label={`A pile of guesses for how often the coin lands heads. The exact answer is ${exact.mean.toFixed(2)}, give or take ${exact.sd.toFixed(2)}.`}
          />
          <Numbers run={run} exact={[exact]} digits={3} />
        </>
      }
    >
      {children}
    </Demo>
  );
}
