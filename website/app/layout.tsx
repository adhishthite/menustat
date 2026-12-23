import { Analytics } from "@vercel/analytics/next";
import type { Metadata, Viewport } from "next";
import { Archivo } from "next/font/google";
import "./globals.css";

const archivo = Archivo({ subsets: ["latin"], axes: ["wdth"], variable: "--font-archivo", display: "swap" });

const title = "MenuStat: know why the fans came on";
const description =
  "A native macOS menu bar monitor for CPU, memory, GPU, memory pressure and fans, with a companion CLI. Free, open source, and made for Apple Silicon.";

export const metadata: Metadata = {
  metadataBase: new URL("https://menustat.adhishthite.vercel.app"),
  title,
  description,
  icons: {
    icon: [
      { url: "/favicon.svg", type: "image/svg+xml" },
      { url: "/favicon-32x32.png", type: "image/png", sizes: "32x32" },
      { url: "/app-icon.png", type: "image/png", sizes: "512x512" }
    ],
    shortcut: "/favicon.svg",
    apple: [{ url: "/apple-touch-icon.png", sizes: "180x180", type: "image/png" }]
  },
  openGraph: { title, description, type: "website", images: [{ url: "/menustat-panel.png", width: 1280, height: 1440, alt: "MenuStat panel" }] },
  twitter: { card: "summary", title, description, images: ["/app-icon.png"] }
};

export const viewport: Viewport = {
  colorScheme: "light dark",
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#ffffff" },
    { media: "(prefers-color-scheme: dark)", color: "#000000" }
  ]
};

// Runs before first paint, so a saved appearance never flashes.
const applyTheme = `try{var t=localStorage.getItem("theme");if(t==="light"||t==="dark")document.documentElement.dataset.theme=t}catch(e){}`;

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={archivo.variable} suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: applyTheme }} />
      </head>
      <body>
        {children}
        <Analytics />
      </body>
    </html>
  );
}
