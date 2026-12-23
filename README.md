# 100pracada F1

Jogo de draft e leilão de F1: monte sua equipe com R$ 100, dispute pilotos no leilão contra bots ou amigos, e corra uma temporada simulada.

**Jogar:** https://100pracadaf1.com.br

## Estrutura

- `src/index.part0` … `src/index.part5` — o jogo inteiro (HTML, CSS e JS em um arquivo só, com as imagens embutidas), dividido em partes por limite de upload
- `build.mjs` — monta o jogo em `public/`, com as imagens em arquivos separados
- `vercel.json` — configuração do Vercel (roda o `build.mjs` a cada publicação)
- `build.sh` e `firebase.json` — hospedagem antiga (Firebase), não são mais necessários
- `supabase-100pracadaf1.sql` — schema do banco (Supabase) das salas online

## Rodar local

```sh
node build.mjs
npx serve -s public
```

Projeto de fã, sem afiliação com a Formula 1.
