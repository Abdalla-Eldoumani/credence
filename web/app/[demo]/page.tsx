import type { Metadata } from "next";
import Link from "next/link";
import type { ComponentType, ReactNode } from "react";
import { Code } from "@/components/Code";
import { definition } from "@/lib/definition";
import { type DemoName, demos } from "@/lib/site";
import { Coin } from "./Coin";
import { Groups } from "./Groups";
import { Line } from "./Line";
import { Position } from "./Position";
import { Race } from "./Race";
import { Target } from "./Target";

type Props = { params: Promise<{ demo: DemoName }> };

const pages: Record<DemoName, { Demo: ComponentType<{ children: ReactNode }>; code: string }> = {
  coin: { Demo: Coin, code: definition("Model.hs", "coinModel") },
  regression: { Demo: Line, code: definition("Model/Regression.hs", "linearRegression") },
  localization: { Demo: Position, code: definition("Model/Localization.hs", "localize") },
  race: { Demo: Race, code: definition("Model/Localization.hs", "localize") },
  tracking: { Demo: Target, code: definition("Model/Tracking.hs", "trackingModel") },
  mixture: { Demo: Groups, code: definition("Model/Mixture.hs", "gaussianMixtureCollapsed") },
};

export const dynamicParams = false;

export function generateStaticParams() {
  return Object.keys(demos).map((demo) => ({ demo }));
}

export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { demo } = await params;
  return { title: demos[demo].name, description: demos[demo].question };
}

export default async function DemoPage({ params }: Props) {
  const { demo } = await params;
  const { Demo, code } = pages[demo];
  const names = Object.keys(demos) as DemoName[];
  const next = names[(names.indexOf(demo) + 1) % names.length];
  return (
    <Demo>
      <section>
        <h2>The model</h2>
        <p>This is all of it, straight from the source.</p>
        <Code>{code}</Code>
      </section>
      <section>
        <h2>Next question</h2>
        <p>
          <Link href={`/${next}/`}>{demos[next].question}</Link>
        </p>
      </section>
    </Demo>
  );
}
