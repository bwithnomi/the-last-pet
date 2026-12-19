import type { Metadata } from "next";
import { Atkinson_Hyperlegible_Next, Unbounded } from "next/font/google";
import { Providers } from "./providers";
import "./globals.css";

const display = Unbounded({ subsets: ["latin"], weight: ["500", "700"], variable: "--font-display" });
const text = Atkinson_Hyperlegible_Next({ subsets: ["latin"], weight: ["400", "700"], variable: "--font-text", adjustFontFallback: false, fallback: ["system-ui", "sans-serif"] });

const description = "One creature on-chain. The whole internet shares it. Feed it or poison it. If it starves, it's gone forever.";

export const metadata: Metadata = {
  metadataBase: new URL(
    process.env.NEXT_PUBLIC_SITE_URL ??
      (process.env.VERCEL_PROJECT_PRODUCTION_URL ? `https://${process.env.VERCEL_PROJECT_PRODUCTION_URL}` : "http://localhost:3000"),
  ),
  title: "The Last Pet",
  description,
  openGraph: { title: "The Last Pet 🐣", description, type: "website" },
  twitter: { card: "summary_large_image", title: "The Last Pet 🐣", description },
};

export const viewport = { themeColor: "#14132b" };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en" className={`${display.variable} ${text.variable}`}>
      <body>
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
