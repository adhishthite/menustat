import type { Metadata } from "next";
import { Bricolage_Grotesque, JetBrains_Mono } from "next/font/google";
import Script from "next/script";
import { Analytics } from "@vercel/analytics/next";
import "./globals.css";

const display = Bricolage_Grotesque({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700", "800"],
  variable: "--font-display",
  display: "swap"
});

const mono = JetBrains_Mono({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700"],
  variable: "--font-mono",
  display: "swap"
});

const siteUrl = "https://menustat.adhishthite.vercel.app";
const title = "MenuStat | Apple Silicon menu-bar monitor";

export const metadata: Metadata = {
  title,
  description:
    "Monitor CPU, unified memory, GPU, kernel memory pressure, and fan RPM from the menu bar or terminal. Requires Apple Silicon and macOS 26 or later.",
  metadataBase: new URL(siteUrl),
  alternates: { canonical: "/" },
  openGraph: {
    title,
    url: "/",
    description:
      "CPU, memory, GPU, pressure, and fans in a fast native macOS menu-bar panel. Built for Apple Silicon.",
    images: ["/menustat-panel.png"]
  }
};

export default function RootLayout({
  children
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html
      lang="en"
      className={`${display.variable} ${mono.variable}`}
      suppressHydrationWarning
    >
      <body>
        {/* Set theme before first paint to avoid a flash of the wrong theme. */}
        <Script src="/theme-init.js" strategy="beforeInteractive" />
        {children}
        <Analytics />
      </body>
    </html>
  );
}
