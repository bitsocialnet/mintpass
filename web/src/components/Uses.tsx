const ROWS = [
  { action: "Browse, post and create communities", without: true, with: true },
  { action: "Vote on which community gets a short link", without: false, with: true },
  { action: "Submit a community to a directory", without: false, with: true },
  { action: "Skip captchas where a community accepts the pass", without: false, with: true },
  { action: "Get around bans or a community’s rules", without: false, with: false },
];

function Mark({ yes }: { yes: boolean }) {
  return (
    <td className={yes ? "mark yes" : "mark"}>
      <svg viewBox="0 0 20 20" width="20" height="20" aria-hidden="true">
        <path d={yes ? "M3.5 10.5L8 15L16.5 5.5" : "M5 10H15"} />
      </svg>
      <span className="visually-hidden">{yes ? "Yes" : "No"}</span>
    </td>
  );
}

export function Uses() {
  return (
    <section id="uses" className="block" aria-labelledby="uses-title">
      <h2 id="uses-title">What a pass changes</h2>
      <p className="intro">On 5chan and Seedit:</p>
      <table className="compare">
        <thead>
          <tr>
            <td></td>
            <th scope="col">No pass</th>
            <th scope="col">With a pass</th>
          </tr>
        </thead>
        <tbody>
          {ROWS.map((row) => (
            <tr key={row.action}>
              <th scope="row">{row.action}</th>
              <Mark yes={row.without} />
              <Mark yes={row.with} />
            </tr>
          ))}
        </tbody>
      </table>
      <p className="aside">
        Your app decides what its own pass does: members-only boards, supporter flair, higher rate
        limits. Voting uses{" "}
        <a className="nowrap" href="https://github.com/bitsocialnet/pubsub-voting">
          pubsub-voting
        </a>{" "}
        (<a href="https://github.com/bitsocialnet/BSIPs/blob/master/BSIPS/bsip-18.md">BSIP-18</a>)
        and captcha skipping uses{" "}
        <a href="https://github.com/bitsocialnet/evm-contract-challenge">evm-contract-challenge</a>.
        Both are open source.
      </p>
    </section>
  );
}
