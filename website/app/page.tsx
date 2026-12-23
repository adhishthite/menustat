import { Hero } from "../components/Hero";
import { Footer, Install } from "../components/Install";
import { MenuBar } from "../components/MenuBar";
import { ScrollEngine } from "../components/motion";
import { Sampling } from "../components/Sampling";
import { SimProvider } from "../components/sim";
import { Sources } from "../components/Sources";
import { Split } from "../components/Split";
import { Terminal } from "../components/Terminal";

export default function Page() {
  return (
    <SimProvider>
      <a className="skip" href="#main">
        Skip to content
      </a>
      <MenuBar />
      <main id="main">
        <Hero />
        <Sources />
        <Sampling />
        <Terminal />
        <Split />
        <Install />
      </main>
      <Footer />
      <ScrollEngine />
    </SimProvider>
  );
}
