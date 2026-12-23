// Monta o jogo em public/: junta src/index.part* e tira as imagens de dentro do HTML.
// Uso: node build.mjs   (o Vercel roda isto sozinho a cada publicacao)
import { createHash } from "node:crypto";
import { cpSync, mkdirSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";

const partes = readdirSync("src").filter((f) => /^index\.part\d+$/.test(f)).sort((a, b) => a.slice(10) - b.slice(10));
const html = Buffer.concat(partes.map((f) => readFileSync("src/" + f))).toString("utf8");
const EXT = { "image/webp": "webp", "image/jpeg": "jpg", "image/png": "png" };

rmSync("public/assets/img", { recursive: true, force: true });
mkdirSync("public/assets/img", { recursive: true });
cpSync("src/assets", "public/assets", { recursive: true }); // imagem usada ao compartilhar o link
const feitas = new Set();
const leve = html.replace(/data:(image\/(?:webp|jpeg|png));base64,([A-Za-z0-9+/]+=*)/g, (_, tipo, b64) => {
  const dados = Buffer.from(b64, "base64");
  // o nome vem do conteudo: imagem nova = nome novo, entao pode ficar em cache para sempre
  const nome = createHash("sha256").update(dados).digest("hex").slice(0, 16) + "." + EXT[tipo];
  if (!feitas.has(nome)) { writeFileSync("public/assets/img/" + nome, dados); feitas.add(nome); }
  return "/assets/img/" + nome;
});
if (!feitas.size || !leve.includes("</html>")) throw new Error("jogo incompleto: confira src/index.part*");
writeFileSync("public/index.html", leve);
console.log(`${feitas.size} imagens separadas; index.html: ${(html.length / 1e6).toFixed(1)} MB -> ${(leve.length / 1e6).toFixed(1)} MB`);
