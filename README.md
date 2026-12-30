# Godot BR Community — Brasil Pixel Map

Um jogo/diorama interativo open source totalmente em **pixel art**, começando pelo **mapa do Brasil** com seus 6 biomas (Amazônia, Caatinga, Cerrado, Mata Atlântica, Pantanal e Pampa), principais rios, capitais e cidades.

Cada membro que possui commit na `main` ganha um **personagem em pixel art** posicionado em uma cidade brasileira específica!

## Funcionalidades

- **Mapa do Brasil em Pixel Art**: geração determinística com silhueta geográfica, biomas, rios e costa animada.
- **Câmera estilo Diorama**: arraste para navegar, use o scroll/botões para dar zoom e clique em cidades ou personagens.
- **Inspetor Retrô**: veja o avatar em pixel art, cidade, quantidade de commits, último commit e bio de cada contribuidor.
- **Dock "Aguardando Cidade"**: membros que ainda não tiveram sua cidade definida aparecem no painel inferior até receberem um `cityId`.
- **Sincronização Automática**: script `scripts/sync-contributors.mjs` + GitHub Action para gerar/atualizar personagens a partir dos commits.

## Governança Open Source

- **Pull Requests abertos** para toda a comunidade.
- **Merge na `main` exclusivo** do mantenedor (`@carlospess0a`), garantido por `.github/CODEOWNERS` + proteção de branch no GitHub.

## Desenvolvimento Local

```bash
npm install
npm run dev
```

### Scripts disponíveis

- `npm run dev` — inicia o servidor de desenvolvimento Vite
- `npm test` — executa os testes unitários com Vitest
- `npm run build` — verifica tipos TypeScript e gera o bundle em `dist/`
- `npm run sync:contributors` — sincroniza `public/data/contributors.json` com o `git log`
