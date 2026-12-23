import { Cpu, Download, Gauge, Github } from "lucide-react";
import LiveTelemetry from "./LiveTelemetry";
import ThemeToggle from "./ThemeToggle";

const downloadUrl =
  "https://github.com/adhishthite/menustat/releases/latest/download/MenuStat.dmg";
const repoUrl = "https://github.com/adhishthite/menustat";
const cliDownloadUrl = `${repoUrl}/releases/latest/download/MenuStatCLI.zip`;
const version = "0.5.0";
const darkPanelImage = "/menustat-panel.png";
const lightPanelImage = "/menustat-panel-light.png";
const panelAlt = "MenuStat menu-bar panel showing CPU, memory, GPU, pressure, and fan metrics with sample data";

// Spread onto any anchor pointing off-site so it opens in a new tab safely.
const ext = { target: "_blank", rel: "noopener noreferrer" } as const;

const signals = [
  {
    tag: "CPU",
    tone: "cpu",
    title: "Performance and efficiency cores",
    body: "See your actual Apple chip model, user and system CPU load, and per-core activity. The core chart adapts to 16, 32, and more cores."
  },
  {
    tag: "MEM",
    tone: "mem",
    title: "Unified memory like Activity Monitor",
    body: "Memory Used is App Memory plus Wired Memory and Compressed Memory. See Cached Files and the apps using the most RAM."
  },
  {
    tag: "GPU",
    tone: "gpu",
    title: "Apple GPU utilization",
    body: "Live device activity read from the AGX accelerator so you can see the graphics cost of what you are running."
  },
  {
    tag: "PRES",
    tone: "pres",
    title: "Kernel memory pressure",
    body: "Get the current Normal, Warning, or Critical level from the macOS kernel. View the memory breakdown and top apps in the same panel."
  },
  {
    tag: "FAN",
    tone: "fan",
    title: "Fan RPM, off the SMC",
    body: "Read each fan’s RPM from AppleSMC. On supported Macs, see when a fan is stopped, at its minimum, or spinning above it."
  }
];

const specs = [
  ["Chip", "Apple Silicon · M1 and later"],
  ["Operating system", "macOS 26 or later"],
  ["Footprint", "Menu-bar resident · no dock icon"],
  ["Cadence", "Selectable · 1s / 5s / 30s"],
  ["Signing", "Developer ID · notarized"],
  ["License", "Open source · MIT"]
];

export default function Home() {
  return (
    <main>
      <div className="grid-overlay" aria-hidden="true" />

      <header className="header shell">
        <a className="brand" href="#top" aria-label="MenuStat home">
          <span className="brandMark">MS</span>
          <span className="brandName">MENUSTAT</span>
        </a>
        <nav aria-label="Primary">
          <a href="#metrics">Metrics</a>
          <a href="#how">How it works</a>
          <a href={repoUrl} {...ext}>
            <Github size={16} />
            <span>Source</span>
          </a>
          <a className="navCta" href={downloadUrl} {...ext}>
            Apple Silicon
          </a>
          <ThemeToggle />
        </nav>
      </header>

      <section className="hero shell" id="top">
        <div className="heroCopy">
          <span className="eyebrow">
            <span className="pulse" aria-hidden="true" />
            Apple Silicon telemetry for developers
          </span>
          <h1>
            MenuStat
          </h1>
          <p>
            Monitor CPU, unified memory, GPU, memory pressure, and fans from
            the macOS 26 menu bar. The panel adapts to Light and Dark
            appearances, with a settings popover for display and refresh options.
          </p>

          <LiveTelemetry />

          <div className="actions">
            <a className="button primary" href={downloadUrl} {...ext}>
              <Download size={18} />
              Download for Apple Silicon
            </a>
            <a className="button ghost" href={repoUrl} {...ext}>
              <Github size={18} />
              View source
            </a>
          </div>
          <p className="microline">
            Apple Silicon · macOS 26 or later · v{version} · Signed &amp; notarized
          </p>
        </div>

        <div className="product" aria-label="MenuStat panel preview">
          <div className="productGlow" aria-hidden="true" />
          <div className="panelFrame">
            <img className="panelImageDark" src={darkPanelImage} alt={panelAlt} />
            <img className="panelImageLight" src={lightPanelImage} alt={panelAlt} />
          </div>
        </div>
      </section>

      <section className="metrics shell" id="metrics" aria-label="What MenuStat reads">
        <div className="sectionHead">
          <h2>System metrics</h2>
          <p>
            Choose which metrics appear in the panel and select one to see its details.
          </p>
        </div>
        <div className="metricGrid">
          {signals.map((s) => (
            <article className="metricCard" data-tone={s.tone} key={s.tag}>
              <div className="metricTop">
                <span className="metricTag">{s.tag}</span>
                <div className="metricTrack" aria-hidden="true">
                  {Array.from({ length: 8 }).map((_, i) => (
                    <span key={i} />
                  ))}
                </div>
              </div>
              <h3>{s.title}</h3>
              <p>{s.body}</p>
            </article>
          ))}
        </div>
      </section>

      <section className="how shell" id="how" aria-label="How it works">
        <div className="howCard">
          <Cpu size={22} aria-hidden="true" />
          <h3>Native macOS telemetry</h3>
          <p>
            MenuStat reads Mach, <code>libproc</code>, IOKit, and kernel
            system controls. The app and CLI share the same collectors.
          </p>
        </div>
        <div className="howCard">
          <Gauge size={22} aria-hidden="true" />
          <h3>Selective background sampling</h3>
          <p>
            With the panel closed, MenuStat normally samples only the metric
            in the menu bar. Open the panel to refresh visible metrics and app
            rankings. Choose a 1, 5, or 30 second refresh interval.
          </p>
        </div>
        <div className="howCard">
          <span className="howPulse" aria-hidden="true" />
          <h3>Terminal dashboard and JSON</h3>
          <p>
            Run <code>menustat</code> for live terminal gauges or{" "}
            <code>menustat top --by impact --json</code> for machine-readable app
            rankings. JSON output includes <code>schema_version: 2</code>.
          </p>
        </div>
      </section>

      <section className="specs shell" aria-label="Specifications">
        {specs.map(([k, v]) => (
          <div className="specRow" key={k}>
            <span className="specKey">{k}</span>
            <span className="specVal">{v}</span>
          </div>
        ))}
      </section>

      <section className="closing shell" id="download">
        <div className="closingInner">
          <h2>Download MenuStat</h2>
          <div className="actions center">
            <a className="button primary" href={downloadUrl} {...ext}>
              <Download size={18} />
              Download for Apple Silicon
            </a>
            <a className="button ghost" href={cliDownloadUrl} {...ext}>
              Download the CLI
            </a>
          </div>
          <p className="microline">
            Apple Silicon · macOS 26 or later · v{version} · Signed &amp; notarized
          </p>
        </div>
      </section>

      <footer className="footer shell">
        <div className="brand">
          <span className="brandMark small">MS</span>
          <span className="brandName">MENUSTAT</span>
        </div>
        <div className="footerLinks">
          <a href={repoUrl} {...ext}>
            GitHub
          </a>
          <a href={`${repoUrl}/releases`} {...ext}>
            Releases
          </a>
          <a href={`${repoUrl}/blob/main/LICENSE`} {...ext}>
            MIT License
          </a>
        </div>
        <span className="footerNote">
          © {new Date().getFullYear()} Adhish Thite
        </span>
      </footer>
    </main>
  );
}
