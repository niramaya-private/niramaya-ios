#!/usr/bin/env python3
"""Product tooling: renders the bundled onboarding illustrations (54 SVGs) into the asset catalog.
Style: DiceBear Lorelei by Lisa Wischofsky, CC0 1.0 (https://www.dicebear.com/styles/lorelei). Drawn offline with the
@dicebear packages already installed in niramaya-web/node_modules, so nothing is fetched.
Names: av-<sex f|m|x><band y|a|s>-<1..6>. The API picks the group (sex and age band), the app only shows the picture."""
import json, os, subprocess, sys, tempfile

root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
web = os.path.join(root, "..", "niramaya-web", "node_modules", "@dicebear")
out_dir = os.path.join(root, "Niramaya", "Resources", "Assets.xcassets", "Avatars")

JS = r'''
const W = process.argv[2], OUT = process.argv[3];
const { createAvatar } = require(W + "/core"); const lorelei = require(W + "/lorelei");
const fs = require("fs"), path = require("path");
const hairs = { f: [13, 15, 19, 21, 35, 41], m: [1, 2, 3, 4, 12, 20], x: [6, 7, 10, 11, 18, 42] };
const skin = ["f2c9a5", "ecad80", "d99a6c", "c68642", "a8683a", "8d5524"];
const hairColor = { y: ["1c1410", "3a2a20", "5a3a28"], a: ["1c1410", "3a2a20", "2b1d16"], s: ["b8b8b8", "cfcfcf", "9a9a9a"] };
const v = (n) => "variant" + String(n).padStart(2, "0");
for (const g of ["f", "m", "x"]) for (const b of ["y", "a", "s"]) for (let n = 1; n <= 6; n++) {
  const o = {
    seed: `${g}${b}${n}`, size: 512, hair: [v(hairs[g][n - 1])], skinColor: [skin[(n + (b === "s" ? 2 : 0)) % 6]],
    hairColor: [hairColor[b][n % 3]], eyebrowsColor: [hairColor[b][n % 3]],
    mouth: ["happy01", "happy02", "happy03", "happy04", "happy05", "happy06", "happy07", "happy08"],
    glassesProbability: b === "s" ? 100 : 0, glasses: ["variant01", "variant03", "variant04", "variant05"],
    beardProbability: g === "m" && b !== "y" && n % 2 === 0 ? 100 : 0,
    earringsProbability: g === "f" && n % 2 === 1 ? 100 : 0,
    frecklesProbability: 0, hairAccessoriesProbability: 0,
  };
  const name = `av-${g}${b}-${n}`, dir = path.join(OUT, name + ".imageset");
  fs.mkdirSync(dir, { recursive: true });
  fs.writeFileSync(path.join(dir, name + ".svg"), createAvatar(lorelei, o).toString());
  fs.writeFileSync(path.join(dir, "Contents.json"), JSON.stringify({ images: [{ filename: name + ".svg", idiom: "universal" }], info: { author: "xcode", version: 1 }, properties: { "preserves-vector-representation": true } }, null, 2));
}
'''
with tempfile.NamedTemporaryFile("w", suffix=".cjs", delete=False) as f:
    f.write(JS)
os.makedirs(out_dir, exist_ok=True)
json.dump({"info": {"author": "xcode", "version": 1}}, open(os.path.join(out_dir, "Contents.json"), "w"))
subprocess.run(["node", f.name, os.path.abspath(web), out_dir], check=True)
os.unlink(f.name)
print("wrote 54 avatars to", out_dir)
