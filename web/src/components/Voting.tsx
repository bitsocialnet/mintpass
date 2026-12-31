import { useState } from "react";
import { Arrow } from "./Arrow";

const BOARDS = [
  { name: "first-board.bso", votes: 4 },
  { name: "other-board.bso", votes: 4 },
  { name: "your-board.bso", votes: 4 },
];

function Ticket({ yours = false }: { yours?: boolean }) {
  return (
    <svg className={yours ? "ticket yours" : "ticket"} viewBox="0 0 28 20" aria-hidden="true">
      <path d="M3 1H25A2 2 0 0 1 27 3V7A3 3 0 0 0 27 13V17A2 2 0 0 1 25 19H3A2 2 0 0 1 1 17V13A3 3 0 0 0 1 7V3A2 2 0 0 1 3 1Z" />
    </svg>
  );
}

export function Voting() {
  const [choice, setChoice] = useState<string>();
  const tally = BOARDS.map(({ name, votes }) => ({
    name,
    votes: votes + Number(name === choice),
  }));
  // The first board keeps the link in a tie.
  const winner = tally.reduce((best, board) => (board.votes > best.votes ? board : best));

  return (
    <section id="voting" className="block" aria-labelledby="voting-title">
      <h2 id="voting-title">Users choose the communities, not the developer</h2>
      <p className="intro">
        The developers of 5chan and Seedit used to pick every community in their directories by
        hand. Now pass holders vote, and the winner gets the short link. Try it:
      </p>

      <div className="ballot">
        <div className="stage">
          <h3>1. You hold a pass</h3>
          <div className="stage-body your-ticket">
            <Ticket yours />
            <p>{choice ? "Your vote is in" : "One vote to cast"}</p>
          </div>
          <p className="caption">
            One pass is one vote in each directory. You can move it anytime.
          </p>
        </div>

        <Arrow />

        <div className="stage">
          <h3>2. Vote for a board</h3>
          <ul className="stage-body boards">
            {tally.map(({ name, votes }) => (
              <li key={name} className={name === winner.name ? "leading" : undefined}>
                <span className="board-name">{name}</span>
                <span className="tickets">
                  {Array.from({ length: votes }, (_, index) => (
                    <Ticket key={index} yours={name === choice && index === votes - 1} />
                  ))}
                  <span className="visually-hidden">{votes} votes</span>
                </span>
                <button
                  type="button"
                  aria-pressed={name === choice}
                  aria-label={`Vote for ${name}`}
                  onClick={() => setChoice(name === choice ? undefined : name)}
                >
                  {name === choice ? "Voted" : "Vote"}
                </button>
              </li>
            ))}
          </ul>
          <p className="caption">Not listed yet? Submit a community by voting for it.</p>
        </div>

        <Arrow />

        <div className="stage">
          <h3>3. Winner gets the link</h3>
          <div className="stage-body short-link" aria-live="polite">
            <p className="address">/g/</p>
            <p>
              opens <strong>{winner.name}</strong>
            </p>
          </div>
          <p className="caption">Every app counts the votes itself. No server decides.</p>
        </div>
      </div>

      <p className="aside">
        These boards are made up. See the real votes for{" "}
        <a className="nowrap" href="https://5chan.app/#/g/directory">
          /g/ on 5chan
        </a>{" "}
        and{" "}
        <a className="nowrap" href="https://seedit.app/#/communities/directories/news">
          s/news on Seedit
        </a>
        .
      </p>
    </section>
  );
}
