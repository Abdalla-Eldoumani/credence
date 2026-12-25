import Link from "next/link";
import styles from "./not-found.module.css";

export default function NotFound() {
  return (
    <main className={styles.missing}>
      <h1>This outcome had probability zero.</h1>
      <p>
        There's no page at this address. <Link href="/">The front page</Link> links to all the ones
        there are.
      </p>
    </main>
  );
}
