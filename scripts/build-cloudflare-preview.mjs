import { cp, mkdir, readdir, rm, stat, copyFile } from "node:fs/promises";
import path from "node:path";

const root = process.cwd();
const out = path.join(root, ".cloudflare-preview");

const publicHtml = [
  "index.html",
  "panduan-rental-mobil-dengan-driver.html",
  "panduan-rental-mobil-jabodetabek.html",
  "panduan-rental-mobil-jakarta.html",
  "panduan-rental-mobil-lepas-kunci.html",
  "rental-mobil-bandara-soekarno-hatta.html",
  "rental-mobil-bekasi.html",
  "rental-mobil-bogor.html",
  "rental-mobil-corporate-jabodetabek.html",
  "rental-mobil-dengan-driver-jabodetabek.html",
  "rental-mobil-depok.html",
  "rental-mobil-jabodetabek.html",
  "rental-mobil-jakarta-bandung.html",
  "rental-mobil-jakarta.html",
  "rental-mobil-lepas-kunci-jabodetabek.html",
  "rental-mobil-pariwisata-jabodetabek.html",
  "rental-mobil-tangerang.html",
  "rental-mobil-untuk-kantor.html",
  "rental-mobil-wedding-jabodetabek.html"
];

const publicScripts = [
  "config.js",
  "growth-live.js",
  "seo-analytics.js",
  "seo-schema.js",
  "conversion-bridge.js",
  "booking-conversion-tracker.js",
  "whatsapp-identity-bridge.js",
  "ai-companion-customer-care.js",
  "public-copy-guard.js",
  "fleet-hard-fix.js",
  "website-live.js",
  "app.js",
  "ai-live-travel.js",
  "booking-lead-capture.js",
  "ai-booking-rescue.js",
  "booking-conversion-rescue-v3.js",
  "seo-funnel.js"
];

async function copyRequired(relativePath) {
  const source = path.join(root, relativePath);
  const destination = path.join(out, relativePath);
  const info = await stat(source).catch(() => null);
  if (!info?.isFile()) throw new Error(`Required public file missing: ${relativePath}`);
  await mkdir(path.dirname(destination), { recursive: true });
  await copyFile(source, destination);
}

async function copyPublicDirectory(relativePath, allowedExtensions) {
  const source = path.join(root, relativePath);
  const destination = path.join(out, relativePath);
  const info = await stat(source).catch(() => null);
  if (!info?.isDirectory()) throw new Error(`Required public directory missing: ${relativePath}`);
  await mkdir(destination, { recursive: true });

  async function walk(from, to) {
    for (const entry of await readdir(from, { withFileTypes: true })) {
      const src = path.join(from, entry.name);
      const dest = path.join(to, entry.name);
      if (entry.isDirectory()) {
        await mkdir(dest, { recursive: true });
        await walk(src, dest);
      } else if (entry.isFile() && allowedExtensions.has(path.extname(entry.name).toLowerCase())) {
        if (entry.name === "config.example.js" || entry.name.endsWith(".map")) continue;
        await copyFile(src, dest);
      }
    }
  }
  await walk(source, destination);
}

await rm(out, { recursive: true, force: true });
await mkdir(out, { recursive: true });

for (const file of [...publicHtml, ...publicScripts, "robots.txt", "sitemap.xml", "llms.txt", "52fdd0dc084fc01a8ffd003a51cf7848.txt"]) {
  await copyRequired(file);
}

await copyPublicDirectory("css", new Set([".css"]));
await rm(path.join(out, "css", "admin.css"), { force: true });
await rm(path.join(out, "css", "nexus-app.css"), { force: true });
await copyPublicDirectory("logo", new Set([".png", ".jpg", ".jpeg", ".webp", ".svg"]));
await copyPublicDirectory("assets", new Set([".mp4", ".webm", ".png", ".jpg", ".jpeg", ".webp", ".svg"]));
await copyPublicDirectory("demand", new Set([".html", ".css", ".js", ".png", ".jpg", ".jpeg", ".webp", ".svg"]));
await copyPublicDirectory("nexus", new Set([".html", ".css", ".js", ".svg", ".png", ".jpg", ".jpeg", ".webp"]));

const forbidden = new Set([".github", "android", "android-partner", "admin", "docs", "supabase", "tests", "ui-next", "seo"]);
async function audit(directory, relative = "") {
  for (const entry of await readdir(directory, { withFileTypes: true })) {
    const rel = path.posix.join(relative, entry.name);
    if (forbidden.has(entry.name) || entry.name.endsWith(".md") || entry.name.endsWith(".map")) {
      throw new Error(`Blocked path found in preview bundle: ${rel}`);
    }
    if (entry.isDirectory()) await audit(path.join(directory, entry.name), rel);
  }
}
await audit(out);

for (const required of ["index.html", "nexus/index.html", "nexus/config.js", "css/style.css", "logo/transmind.png"]) {
  if (!(await stat(path.join(out, required)).catch(() => null))?.isFile()) {
    throw new Error(`Preview bundle incomplete: ${required}`);
  }
}

console.log("Cloudflare Preview bundle created.");
console.log(`Output: ${path.relative(root, out)}`);
console.log(`Public marketing pages: ${publicHtml.length}`);
console.log("NEXUS: included under /nexus/; backend keys/secrets are not added by this build.");
