import Link from "next/link";
import { Code } from "@/components/Code";
import { Sketch } from "@/components/Sketch";
import { definition } from "@/lib/definition";
import { type DemoName, demos, runItYourself } from "@/lib/site";
import { Coin } from "./[demo]/Coin";
import styles from "./page.module.css";

const others = (Object.keys(demos) as DemoName[]).filter((name) => name !== "coin");

export default function Home() {
  return (
    <Coin brief>
      <section className={styles.what}>
        <div>
          <h2>You can ask it other questions</h2>
          <p>
            credence is a small language inside Haskell. You write down how your data could have
            come about, hand it the data, and it works backwards to the part you couldn't see.
          </p>
          <p>
            This is the whole model for the coin. <code>sample</code> makes up a coin,{" "}
            <code>observe</code> scores it against every flip, and the last line says what you want
            to know. Nothing in it says how to find the answer.
          </p>
          <p>
            <Link href="/coin/">Change how it guesses</Link>, or{" "}
            <a href={runItYourself}>run it yourself</a> and change the flips.
          </p>
        </div>
        <Code>{definition("Model.hs", "coinModel")}</Code>
      </section>
      <section className={styles.others}>
        <h2>Five more questions</h2>
        <ul>
          {others.map((demo) => (
            <li key={demo}>
              <Sketch demo={demo} />
              <Link href={`/${demo}/`}>{demos[demo].question}</Link>
            </li>
          ))}
        </ul>
      </section>
    </Coin>
  );
}
