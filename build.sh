#!/bin/sh
# Junta as partes do jogo em public/index.html (arquivo unico, como esta no ar)
set -e
mkdir -p public
cat src/index.part0 src/index.part1 src/index.part2 src/index.part3 src/index.part4 src/index.part5 > public/index.html
echo "public/index.html gerado: $(wc -c < public/index.html) bytes"
