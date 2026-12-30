# Contribuindo com o Godot BR Community

Qualquer pessoa pode abrir **Pull Requests** para contribuir com código, novas cidades, sprites em pixel art ou personalização de personagem!

## Regra obrigatória do título do Pull Request

**Todo Pull Request precisa incluir o nome (ou `id`) de uma cidade brasileira de `public/data/cities.json` no título.**

Exemplos válidos:
- `[Recife] feat: adiciona novo efeito de água`
- `feat(São Paulo): melhora painel do inspetor`
- `fix(florianopolis): corrige label no zoom`

O CI valida automaticamente o título do PR via `scripts/validate-pr-title.mjs`.

## Regras da Branch `main`

- **Pull Requests liberados**: faça um fork do repositório, crie uma branch e abra um PR para `main`.
- **Merge restrito**: somente o mantenedor (`@carlospess0a`, definido em `.github/CODEOWNERS`) pode aprovar e realizar o merge na `main`.
- **CI obrigatório**: todo PR precisa passar na validação do título, nos testes (`npm test`) e no build (`npm run build`).

## Como funciona seu personagem no mapa

1. Quando seu PR entra na `main`, a GitHub Action **Sync Contributors** lê o commit / título do PR, cria seu personagem em `public/data/contributors.json` e **preenche automaticamente seu `cityId`** com a cidade informada!
2. Se quiser, você também pode editar sua entrada em `public/data/contributors.json` no PR para personalizar `bio` e `appearance` (`skin`, `hair`, `shirt`, `pants`, `accent`, `hat`).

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
