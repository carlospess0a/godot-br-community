# Godot BR Community — Brasil Pixel Map

Um jogo open source feito inteiramente em **Godot 4.6 (GDScript)** e **pixel art**, onde o mapa do Brasil começa 100% coberto por mata verde e cada membro com commit na `main` ganha um personagem em pixel art que abre uma clareira ("desmatamento") na sua cidade!

## Funcionalidades

- **100% Godot 4.6 (GL Compatibility)**: exporta nativamente para **Web (GitHub Pages)**, **Desktop** e **Mobile**.
- **Brasil todo verde + Clareiras por jogador**: o mapa inicia 100% verde (`BrazilMap.generate_grid`) e cada jogador abre uma clareira orgânica com tocos na borda ao redor da sua cidade (`BrazilMap.apply_player_clearings`).
- **Câmera Diorama + Suporte Mobile**: arraste com mouse/toque, zoom com scroll ou pinça de 2 dedos (`DioramaCamera`) e voo suave até a cidade ao clicar em qualquer jogador.
- **Jogadores & Ranking**: painel na esquerda com total de jogadores e ranking ordenado por commits.
- **Login com GitHub via Supabase (PKCE)**: botão **ENTRAR GITHUB** conectado ao projeto Supabase (`player_profiles` com RLS), vinculando automaticamente o `@username` autenticado ao personagem da `main`.

## Governança Open Source

- **Pull Requests liberados** para a comunidade, exigindo o nome de uma cidade brasileira de `data/cities.json` no título do PR.
- **Merge na `main` exclusivo** do mantenedor (`@carlospess0a`), garantido por `.github/CODEOWNERS` + proteção de branch no GitHub.
- **Sincronização automática**: `scripts/sync-contributors.mjs` + GitHub Action atualizam `data/contributors.json` a partir dos commits na `main`.

## Executando e Testando

Abra `project.godot` no **Godot 4.6+** ou execute em linha de comando:

```bash
node --test tests/scripts.test.mjs
godot --headless --import
godot --headless --script res://tests/godot_smoke_test.gd
```

*(Para testar o login GitHub no Desktop nativo, adicione `http://127.0.0.1:*/**` nas **Redirect URLs** do Supabase Auth.)*
