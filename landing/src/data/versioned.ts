import { createHash } from "node:crypto";
import fs from "node:fs";
import path from "node:path";

const seen = new Map<string, string>();

/**
 * The address of a file in public/ with the hash of its content, so a changed
 * picture is a new address and no cache answers with the old one. Build time
 * only: never import it from a client script.
 */
export function versioned(file: string): string {
  let address = seen.get(file);
  if (!address) {
    const content = fs.readFileSync(path.join(process.cwd(), "public", file));
    address = `${file}?v=${createHash("sha256").update(content).digest("hex").slice(0, 8)}`;
    if (import.meta.env.PROD) seen.set(file, address);
  }
  return address;
}
