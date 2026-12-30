# Contribuindo com o Brasil Pixel Map

Qualquer pessoa pode abrir **Pull Requests** para contribuir com código, novas cidades, sprites em pixel art ou personalização de personagem!

## Regras da Branch `main`

- **Pull Requests liberados**: faça um fork do repositório, crie uma branch e abra um PR para `main`.
- **Merge restrito**: somente o mantenedor (`@carlospess0a`, definido em `.github/CODEOWNERS`) pode aprovar e realizar o merge na `main`.
- **CI obrigatório**: todo PR precisa passar nos testes (`npm test`) e build (`npm run build`).

## Como funciona seu personagem no mapa

1. Quando seu commit entra na `main`, a GitHub Action **Sync Contributors** lê o histórico do Git e cria automaticamente seu personagem em `public/data/contributors.json` (com `cityId: null` até que sua cidade seja definida).
2. Você também pode editar sua entrada em `public/data/contributors.json` no próprio PR para personalizar:
   - `cityId`: escolha um `id` listado em `public/data/cities.json` (ou adicione sua cidade lá com `lat` e `lon` reais!).
   - `bio`: sua frase no inspetor do mapa.
   - `appearance`: cores (`skin`, `hair`, `shirt`, `pants`, `accent`) e chapéu (`none`, `cap`, `beanie`, `headband`, `straw`, `crown`).

## Rodando localmente

```bash
npm install
npm run dev
```

Para rodar os testes e validar o build:

```bash
npm test
npm run build
```
