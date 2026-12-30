# Godot BR Community — Brasil Pixel Map

Um jogo open source feito inteiramente em **Godot 4.6 (GDScript)** e **pixel art**, onde o mapa do Brasil começa 100% coberto por mata verde e cada membro ganha um personagem em pixel art que abre uma clareira ("desmatamento") na sua cidade!

## Funcionalidades

- **100% Godot 4.6 (GL Compatibility)**: exporta nativamente para **Web (GitHub Pages)**, **Desktop** e **Mobile** com suporte multi-touch (pinça e arraste) e barra inferior para polegares no celular.
- **Brasil todo verde + Clareiras por jogador**: o mapa inicia 100% verde (`BrazilMap.generate_grid`) e cada jogador abre uma clareira orgânica com tocos na borda ao redor da sua cidade (`BrazilMap.apply_player_clearings`).
- **Câmera Diorama**: arraste com mouse/toque, zoom com scroll ou pinça de 2 dedos (`DioramaCamera`) e voo suave até a cidade ao clicar em qualquer jogador.
- **Jogadores & Ranking automático**: lê commits direto da API do GitHub combinando com o **Supabase Realtime** (`player_profiles`).
- **Escolha sua cidade ao vivo**: entre com **GitHub OAuth (PKCE)** via Supabase e clique em qualquer cidade para morar nela — todos os jogadores online veem em tempo real!

## Governança Open Source

- **Pull Requests liberados** para a comunidade, sem restrição de título.
- **Merge na `main` exclusivo** do mantenedor (`@carlospess0a`), garantido por `.github/CODEOWNERS` + proteção de branch no GitHub.

## Executando e Testando

Abra `project.godot` no **Godot 4.6+** ou execute em linha de comando:

```bash
godot --headless --import
godot --headless --script res://tests/godot_smoke_test.gd
```

*(Para testar o login GitHub no Desktop nativo, adicione `http://127.0.0.1:*/**` nas **Redirect URLs** do Supabase Auth.)*
