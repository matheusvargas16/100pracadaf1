# 100pracada F1

Jogo de draft e leilão de F1: monte sua equipe com R$ 100, dispute pilotos no leilão contra bots ou amigos, e corra uma temporada simulada.

**Jogar:** https://100pracadaf1.com.br

## Estrutura

- `src/index.part0` … `src/index.part5` — o jogo inteiro (HTML, CSS e JS em um arquivo só, com as imagens embutidas), dividido em partes por limite de upload
- `build.sh` — junta as partes em `public/index.html`
- `firebase.json` — configuração do Firebase Hosting
- `supabase-100pracadaf1.sql` — schema do banco (Supabase) das salas online

## Rodar local

```sh
./build.sh
# abra public/index.html no navegador
```

Projeto de fã, sem afiliação com a Formula 1.
