import { copyFileSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";
import { join } from "node:path";

const source = import.meta.dirname;
const target = process.argv[2];

mkdirSync(join(target, "dist"), { recursive: true });
for (const file of ["manifest.json", "options.html", "options.js"]) copyFileSync(join(source, file), join(target, file));
for (const file of readdirSync(join(source, "src"))) {
  const script = stripTypeScriptTypes(readFileSync(join(source, "src", file), "utf8"));
  writeFileSync(join(target, "dist", file.replace(/\.ts$/, ".js")), script);
}
