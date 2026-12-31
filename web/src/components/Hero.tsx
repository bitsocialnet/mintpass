import { ExampleExpiry } from "./ExampleExpiry";

export function Hero({ renderedAt }: { renderedAt: string }) {
  return (
    <section className="hero" aria-labelledby="hero-title">
      <div className="hero-copy">
        <h1 id="hero-title">Give your app’s users a vote.</h1>
        <p className="lede">
          MintPass is a paid pass that any Bitsocial app can deploy under its own name. Holders vote
          on which communities the app features. A pass expires and can’t be sold or transferred, so
          buying votes in bulk gets expensive.
        </p>
        <p className="cta">
          {" "}
          <a className="button primary" href="#deploy">
            Deploy your own
          </a>{" "}
          <a className="button" href="https://github.com/bitsocialnet/mintpass">
            Read the source
          </a>
        </p>
      </div>

      <div
        className="hero-passes"
        role="img"
        aria-label="Four passes: Seedit Gold, People’s Archive Curator Pass, 5chan Pass, and an empty outline labelled Your pass"
      >
        <div className="pass pass-yours" aria-hidden="true">
          <p className="pass-name">Your pass</p>
          <p className="pass-issuer">named after your app</p>
        </div>
        <div className="pass pass-seedit" aria-hidden="true">
          <p className="micro">
            NONTRANSFERABLE NONTRANSFERABLE NONTRANSFERABLE NONTRANSFERABLE NONTRANSFERABLE
          </p>
          <span className="punch"></span>
          <p className="pass-name">Seedit Gold</p>
          <p className="pass-issuer">SGOLD</p>
          <dl className="pass-fields">
            <div>
              <dt>Holder</dt>
              <dd className="mono">0x9c1e…7a40</dd>
            </div>
            <div>
              <dt>Valid until</dt>
              <ExampleExpiry years={3} renderedAt={renderedAt} />
            </div>
          </dl>
        </div>
        <div className="pass pass-archive" aria-hidden="true">
          <span className="punch"></span>
          <p className="pass-name">Curator Pass</p>
          <p className="pass-issuer">People’s Archive</p>
        </div>
        <div className="pass pass-5chan" aria-hidden="true">
          <p className="micro">
            NONTRANSFERABLE NONTRANSFERABLE NONTRANSFERABLE NONTRANSFERABLE NONTRANSFERABLE
          </p>
          <span className="punch"></span>
          <img className="seal" src="/mintpass.svg" alt="" width="40" height="29" />
          <p className="pass-name">5chan Pass</p>
          <p className="pass-issuer">5PASS</p>
          <dl className="pass-fields">
            <div>
              <dt>Holder</dt>
              <dd className="mono">0x4d7f…1b97</dd>
            </div>
            <div>
              <dt>Valid until</dt>
              <ExampleExpiry years={1} renderedAt={renderedAt} />
            </div>
          </dl>
          <p className="stamp">Non&#8209;transferable</p>
        </div>
      </div>
    </section>
  );
}
