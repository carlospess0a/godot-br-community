# Contribuindo com o Godot BR Community

Qualquer pessoa pode abrir **Pull Requests** para contribuir com código GDScript, novas cidades, sprites em pixel art ou melhorias na interface!

## Regras da Branch `main`

- **Pull Requests liberados**: faça um fork do repositório, crie uma branch e abra um PR para `main` com o título que preferir.
- **Merge restrito**: somente o mantenedor (`@carlospess0a`, definido em `.github/CODEOWNERS`) pode aprovar e realizar o merge na `main`.
- **CI obrigatório**: todo PR precisa passar na validação dos JSONs e no smoke test headless no Godot 4.6 (`godot --headless --script res://tests/godot_smoke_test.gd`).

## Como funciona seu personagem e sua cidade

1. O jogo busca automaticamente os contribuidores e a contagem de commits direto pela **API pública do GitHub** + **Supabase** (sem precisar de robô abrindo PRs no repositório).
2. Para escolher ou trocar a cidade onde você mora, basta abrir o jogo, clicar em **ENTRAR GITHUB** e selecionar qualquer cidade no mapa — todos veem a mudança em tempo real via Supabase Realtime!

## Rodando localmente

1. Abra o projeto no **Godot 4.6+** (`project.godot`) e clique em **Play (`F5`)**.
2. Para rodar o smoke test headless via terminal:

```bash
godot --headless --script res://tests/godot_smoke_test.gd
```
