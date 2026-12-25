import styles from "./Code.module.css";

export function Code({ children }: { children: string }) {
  return (
    // biome-ignore lint/a11y/noNoninteractiveTabindex: it scrolls sideways on a phone, so the keyboard has to reach it
    <pre className={styles.code} tabIndex={0}>
      <code>{children}</code>
    </pre>
  );
}
