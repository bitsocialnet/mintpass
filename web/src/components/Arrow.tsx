/** Points right, or down where the diagram stacks on narrow screens. */
export function Arrow({ label }: { label?: string }) {
  return (
    <span className="arrow">
      {label && <span className="arrow-label">{label}</span>}
      <svg viewBox="0 0 48 16" width="48" height="16" aria-hidden="true">
        <path d="M1 8H45M38 1.5L45 8L38 14.5" />
      </svg>
    </span>
  );
}
