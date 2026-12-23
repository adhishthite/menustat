import { ArrowDownToLine } from "lucide-react";
import { AppIcon } from "./AppIcon";
import { CopyButton } from "./bits";
import { AUTHOR_URL, CLI_URL, DMG_URL, RELEASES_URL, REPO_URL } from "./links";

const CLI_STEPS = `unzip MenuStatCLI.zip
mkdir -p ~/.local/bin
install -m 755 menustat ~/.local/bin/menustat`;

const SOURCE_STEPS = `git clone ${REPO_URL}.git
cd menustat
make install-tools
make verify`;

export function Install() {
  return (
    <section className="install" id="install">
      <div className="install-main">
        <AppIcon />
        <h2 data-track data-layer>Put it in your menu bar</h2>
        <a className="button button-large" href={DMG_URL}>
          <ArrowDownToLine size={22} aria-hidden />
          Download MenuStat
        </a>
        <p>For Apple Silicon Macs on macOS 26 or later.</p>
      </div>
      <div className="install-more" data-track>
        <div data-layer>
          <h3>Only want the command?</h3>
          <p>
            <a href={CLI_URL}>Download MenuStatCLI.zip</a> and put it on your <code>PATH</code>.
          </p>
          <div className="snippet">
            <pre tabIndex={0} role="region" aria-label="CLI install commands">{CLI_STEPS}</pre>
            <CopyButton text={CLI_STEPS} label="Copy the CLI install commands" />
          </div>
        </div>
        <div data-layer>
          <h3>Rather build it yourself?</h3>
          <p>
            You need Swift 6.2 or later. The code is on <a href={REPO_URL}>GitHub</a> under the MIT license.
          </p>
          <div className="snippet">
            <pre tabIndex={0} role="region" aria-label="Build commands">{SOURCE_STEPS}</pre>
            <CopyButton text={SOURCE_STEPS} label="Copy the build commands" />
          </div>
        </div>
      </div>
    </section>
  );
}

export function Footer() {
  return (
    <footer>
      <p>
        MenuStat is made by <a href={AUTHOR_URL}>Adhish Thite</a>.
      </p>
      <nav aria-label="Project">
        <a href={REPO_URL}>GitHub</a>
        <a href={RELEASES_URL}>All releases</a>
        <a href={`${REPO_URL}/issues`}>Report a problem</a>
        <a href={`${REPO_URL}/blob/main/LICENSE`}>MIT license</a>
      </nav>
    </footer>
  );
}
