import { Arrow } from "./Arrow";

export function HowItWorks() {
  return (
    <section id="how" className="block" aria-labelledby="how-title">
      <h2 id="how-title">How it works</h2>
      <div className="money">
        <div className="node">
          <h3>Buyer</h3>
          <p>Pays in ETH from any wallet, for any account.</p>
        </div>
        <Arrow label="ETH" />
        <div className="node contract">
          <h3>MintPass contract</h3>
          <p>
            Turns the dollar price into ETH with the Chainlink feed and refunds any excess. It holds
            no money.
          </p>
        </div>
        <div className="outputs">
          <div className="lane">
            <Arrow label="payment" />
            <div className="node">
              <h3>Your payout address</h3>
              <p>Gets the full price right away.</p>
            </div>
          </div>
          <div className="lane">
            <Arrow label="pass" />
            <div className="node">
              <h3>Holder’s account</h3>
              <p>
                Your app checks it with <code>balanceOf</code>. No server in between.
              </p>
            </div>
          </div>
        </div>
      </div>

      <div
        className="timeline"
        role="img"
        aria-label="Timeline: balanceOf is 1 from purchase until expiry, 0 after expiry, and 1 again after renewal"
      >
        <p className="timeline-title">
          <code>balanceOf(holder)</code> over time
        </p>
        <div className="track" aria-hidden="true">
          <span className="seg on">1</span>
          <span className="seg off">0</span>
          <span className="seg on">1</span>
        </div>
        <div className="marks" aria-hidden="true">
          <span>purchase</span>
          <span>expires</span>
          <span>renewed</span>
        </div>
      </div>
      <div className="timeline">
        <p className="timeline-note">
          The token still exists after expiry and <code>ownerOf</code> still returns the holder.
          This departs from ERC-721 on purpose, so existing balance checks respect expiry without
          new code.
        </p>
        <p className="timeline-note">
          A contract wallet that cannot receive ETH must send the exact <code>quote</code>, because
          it cannot take a refund.
        </p>
      </div>
    </section>
  );
}
