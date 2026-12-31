const FIVECHAN_PASS_ADDRESS = "0x4BA3284235410C21cb61132f60d3c1d617355eeF";
const SEEDIT_GOLD_ADDRESS = "0x87e63A5115cC95c8cd9b94819140c58F5469FF35";

export function Implementations() {
  return (
    <section id="implementations" className="block" aria-labelledby="impl-title">
      <h2 id="impl-title">Passes built with MintPass</h2>
      <p className="intro">
        Every pass below is its own deployment of the same contract. Looking for a pass you hold?
        Open its page in the app.
      </p>
      <div className="impl-grid">
        <article className="impl impl-5chan">
          <header>
            <h3>5chan Pass</h3>
            <span className="symbol">5PASS</span>
          </header>
          <p>
            For 5chan, the imageboard with no admins. Holders vote on which boards fill the
            directory and skip captchas on boards that accept the pass.
          </p>
          <dl>
            <div>
              <dt>Plans</dt>
              <dd>$30 for 1 year · $60 for 3 years</dd>
            </div>
            <div>
              <dt>Network</dt>
              <dd>Ethereum mainnet</dd>
            </div>
            <div>
              <dt>Contract</dt>
              <dd className="mono">
                <a href={`https://etherscan.io/address/${FIVECHAN_PASS_ADDRESS}`}>
                  {FIVECHAN_PASS_ADDRESS}
                </a>
              </dd>
            </div>
          </dl>{" "}
          <a className="button" href="https://5chan.app/#/pass">
            Open in 5chan
          </a>
        </article>
        <article className="impl impl-seedit">
          <header>
            <h3>Seedit Gold</h3>
            <span className="symbol">SGOLD</span>
          </header>
          <p>
            For Seedit, the community forum with no admins. Holders vote on which community each
            short s/ link opens and skip captchas where Gold is accepted.
          </p>
          <dl>
            <div>
              <dt>Plans</dt>
              <dd>$30 for 1 year · $60 for 3 years</dd>
            </div>
            <div>
              <dt>Network</dt>
              <dd>Ethereum mainnet</dd>
            </div>
            <div>
              <dt>Contract</dt>
              <dd className="mono">
                <a href={`https://etherscan.io/address/${SEEDIT_GOLD_ADDRESS}`}>
                  {SEEDIT_GOLD_ADDRESS}
                </a>
              </dd>
            </div>
          </dl>{" "}
          <a className="button" href="https://seedit.app/#/gold">
            Open in Seedit
          </a>
        </article>
        <article className="impl impl-archive">
          <header>
            <h3>Curator Pass</h3>
            <span className="soon">Not on sale yet</span>
          </header>
          <p>
            For People’s Archive, a library anyone can add to. The pass is a donation to the app’s
            developers, and holders vote on which community leads each section of its Forum. Votes
            cost money so that casting thousands gets expensive. Anyone can fork the app and remove
            the pass.
          </p>{" "}
          <a className="button" href="https://github.com/bitsocialnet/peoples-archive">
            See People’s Archive
          </a>
        </article>
        <article className="impl impl-yours">
          <header>
            <h3>Your pass</h3>
          </header>
          <p>
            Deployed a MintPass for your own app or community? Open a pull request and it gets
            listed here with a link to your page.
          </p>{" "}
          <a className="button" href="#deploy">
            Deploy your own
          </a>
        </article>
      </div>
    </section>
  );
}
