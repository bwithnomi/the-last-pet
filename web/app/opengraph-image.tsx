import { ImageResponse } from "next/og";

export const alt = "The Last Pet: one creature on-chain, shared by the whole internet";
export const size = { width: 1200, height: 630 };
export const contentType = "image/png";

export default function OpenGraphImage() {
  return new ImageResponse(
    (
      <div
        style={{
          width: "100%", height: "100%", display: "flex", alignItems: "center", gap: 64, padding: 80,
          background: "radial-gradient(circle at 30% 0%, #2b2460, #0d0c1d 70%)", color: "#ecebff", fontFamily: "monospace",
        }}
      >
        <svg width="360" height="360" viewBox="0 0 64 64">
          <path d="M26 16 q-4 -8 0 -12 q4 6 0 12z M32 15 q-4 -9 0 -13 q4 7 0 13z M38 16 q-4 -8 0 -12 q4 6 0 12z" fill="#7fd67a" />
          <ellipse cx="32" cy="38" rx="22" ry="20" fill="#7ee08a" />
          <circle cx="25" cy="35" r="3.5" fill="#111" />
          <circle cx="39" cy="35" r="3.5" fill="#111" />
          <path d="M26 44 q6 6 12 0" stroke="#111" strokeWidth="2.5" fill="none" strokeLinecap="round" />
        </svg>
        <div style={{ display: "flex", flexDirection: "column", gap: 24 }}>
          <div style={{ fontSize: 76, fontWeight: 700 }}>The Last Pet</div>
          <div style={{ fontSize: 34, color: "#9a97c4", lineHeight: 1.4 }}>
            One creature. The whole internet. Feed it or poison it. If nobody feeds it for 24 hours, it dies forever.
          </div>
        </div>
      </div>
    ),
    size,
  );
}
