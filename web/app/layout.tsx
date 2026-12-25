import type { Metadata, Viewport } from "next";
import { Besley, IBM_Plex_Mono, Schibsted_Grotesk } from "next/font/google";
import Link from "next/link";
import type { ReactNode } from "react";
import { source } from "@/lib/site";
import "./globals.css";
import styles from "./layout.module.css";

const besley = Besley({ subsets: ["latin"], variable: "--font-besley" });
const schibsted = Schibsted_Grotesk({ subsets: ["latin"], variable: "--font-schibsted" });
const plexMono = IBM_Plex_Mono({
  subsets: ["latin"],
  weight: "400",
  variable: "--font-plex-mono",
});

const description =
  "A small probabilistic programming language in Haskell, with pages that let you watch it work out an answer.";

export const metadata: Metadata = {
  metadataBase: new URL("https://abdalla-eldoumani.github.io"),
  title: { default: "credence", template: "%s | credence" },
  description,
  authors: [{ name: "Abdalla Eldoumani", url: "https://abdallaeldoumani.com" }],
  openGraph: { title: "credence", description, type: "website", siteName: "credence" },
  twitter: { card: "summary_large_image" },
};

export const viewport: Viewport = { themeColor: "#f1f5e9" };

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" className={`${besley.variable} ${schibsted.variable} ${plexMono.variable}`}>
      <body>
        <header className={styles.header}>
          <Link href="/" className={styles.name}>
            credence
          </Link>
          <a href={source}>Source</a>
        </header>
        {children}
        <footer className={styles.footer}>
          <p>
            Made by <a href="https://abdallaeldoumani.com">Abdalla Eldoumani</a>
          </p>
          <a href={source}>Source</a>
        </footer>
      </body>
    </html>
  );
}
